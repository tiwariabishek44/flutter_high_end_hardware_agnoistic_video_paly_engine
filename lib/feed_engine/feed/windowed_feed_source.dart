import 'dart:math';

import 'package:flutter/widgets.dart';

import '../core/telemetry.dart';
import '../config/telemetry_keys.dart';
import '../config/feed_config.dart';
import '../models/video_payload.dart';
import '../models/feed_post.dart';

/// A sliding-window feed source that keeps at most [FeedConfig.windowSize]
/// posts in memory at any time.
///
/// The [ListView.builder] in [FeedScreen] uses [totalCount] as its `itemCount`
/// and calls [getPost] for each visible index. Posts outside the live window
/// return `null`, which the feed renders as a loading placeholder — preserving
/// scroll position without allocating widgets for every post in the feed.
///
/// ## Page lifecycle
///
/// 1. The constructor calls [_loadPage] with index 0 to pre-populate the
///    initial window.
/// 2. [onScrollIndex] is called by the [ListView.builder]'s `itemBuilder`
///    on every visible index. It checks distances from both ends of the window
///    and triggers forward/backward loads or tail releases accordingly.
///
/// ## Deferred notifications
///
/// [ChangeNotifier.notifyListeners] is never called synchronously inside a
/// build frame. Instead [_scheduleNotify] posts a single
/// [addPostFrameCallback] that fires after the frame completes, preventing
/// "setState() called during build" errors.
///
/// ## Video assignment
///
/// When a generated page includes a video post the corresponding
/// [VideoPayload] is taken from [_engineFeed] using a round-robin index.
/// [FeedPost.engineVideoIndex] carries the logical video index so that
/// [VideoPoolManager] can track which player slot owns which post.
class WindowedFeedSource extends ChangeNotifier {
  final List<VideoPayload> _engineFeed;
  final List<FeedPost> _window = [];
  int _windowStart = 0;
  bool _isLoading = false;
  bool _pendingNotify = false;

  WindowedFeedSource(this._engineFeed) {
    _loadPage(0);
  }

  /// Total virtual post count — the [ListView] uses this as its `itemCount`.
  int get totalCount => FeedConfig.totalPostCount;

  /// Absolute index of the first post currently in memory.
  int get windowStart => _windowStart;

  /// Absolute index one past the last post currently in memory.
  int get windowEnd => _windowStart + _window.length;

  /// Returns the [FeedPost] at [absoluteIndex], or `null` if the post is
  /// outside the live window.
  FeedPost? getPost(int absoluteIndex) {
    final local = absoluteIndex - _windowStart;
    if (local < 0 || local >= _window.length) return null;
    return _window[local];
  }

  /// Must be called from the [ListView.builder]'s `itemBuilder` so the source
  /// can detect when the user is approaching a window edge and page accordingly.
  void onScrollIndex(int visibleIndex) {
    if (_isLoading) return;

    // Forward load — approaching the end of the window.
    final distanceFromEnd = windowEnd - visibleIndex;
    if (distanceFromEnd <= FeedConfig.loadAheadThreshold &&
        windowEnd < FeedConfig.totalPostCount) {
      _loadPage(windowEnd);
    }

    // Backward load — approaching the start of the window while scrolling up.
    final distanceFromStart = visibleIndex - _windowStart;
    if (distanceFromStart < FeedConfig.loadAheadThreshold && _windowStart > 0) {
      _loadPageBackward();
    }

    // Release posts that are now far behind the viewport (scroll forward).
    if (distanceFromStart > FeedConfig.windowSize * 2) {
      _releaseBehind(visibleIndex);
    }

    // Release posts that are now far ahead of the viewport (scroll backward).
    if (distanceFromEnd > FeedConfig.windowSize * 2 &&
        _window.length > FeedConfig.windowSize * 2) {
      _releaseTail(visibleIndex);
    }
  }

  // ── Private ───────────────────────────────────────────────────────────────

  void _loadPage(int absoluteStart) {
    if (_isLoading) return;
    _isLoading = true;
    final end = (absoluteStart + FeedConfig.windowSize)
        .clamp(0, FeedConfig.totalPostCount);
    _window.addAll(_generatePage(absoluteStart, end));
    _isLoading = false;
    Telemetry.instance.log(
      'FEED_WINDOW',
      '📥 Loaded posts $absoluteStart–$end (window: $_windowStart–$windowEnd)',
    );
    _reportWindowSize();
    _scheduleNotify();
  }

  void _releaseBehind(int visibleIndex) {
    final releaseUpTo = visibleIndex - FeedConfig.windowSize;
    final releaseCount = (releaseUpTo - _windowStart)
        .clamp(0, _window.length - FeedConfig.windowSize);
    if (releaseCount <= 0) return;
    _window.removeRange(0, releaseCount);
    _windowStart += releaseCount;
    Telemetry.instance.log(
      'FEED_WINDOW',
      '🗑️ Released $releaseCount posts — window: $_windowStart–$windowEnd',
    );
    _reportWindowSize();
    _scheduleNotify();
  }

  void _releaseTail(int visibleIndex) {
    final keepFrom = visibleIndex + FeedConfig.windowSize;
    if (keepFrom >= windowEnd) return;
    final releaseCount =
        (windowEnd - keepFrom).clamp(0, _window.length - FeedConfig.windowSize);
    if (releaseCount <= 0) return;
    _window.removeRange(_window.length - releaseCount, _window.length);
    Telemetry.instance.log(
      'FEED_WINDOW',
      '🗑️ Released $releaseCount tail posts — window: $_windowStart–$windowEnd',
    );
    _reportWindowSize();
    _scheduleNotify();
  }

  void _loadPageBackward() {
    if (_isLoading || _windowStart <= 0) return;
    _isLoading = true;
    final newStart = max(0, _windowStart - FeedConfig.windowSize);
    final newPosts = _generatePage(newStart, _windowStart);
    _window.insertAll(0, newPosts);
    _windowStart = newStart;
    _isLoading = false;
    Telemetry.instance.log(
      'FEED_WINDOW',
      '📥 Loaded backward $newStart–${newStart + newPosts.length} (window: $_windowStart–$windowEnd)',
    );
    _reportWindowSize();
    _scheduleNotify();
  }

  void _scheduleNotify() {
    if (_pendingNotify) return;
    _pendingNotify = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingNotify = false;
      notifyListeners();
    });
  }

  /// Procedurally generates [FeedPost] instances for the range [from, to).
  ///
  /// Posts cycle through [PostType] in a fixed pattern (text → image →
  /// text+image → video → text+video). This deterministic pattern means the
  /// same index always produces the same [PostType], avoiding jitter when
  /// pages are released and re-generated on scroll-back.
  List<FeedPost> _generatePage(int from, int to) {
    final posts = <FeedPost>[];
    int videoCounter = from ~/ 5;

    for (int i = from; i < to; i++) {
      final postType = PostType.values[i % 5];

      String? text;
      String? image;
      VideoPayload? video;
      int? vIndex;

      if (postType != PostType.imageOnly && postType != PostType.videoOnly) {
        text = 'God-level F1 feed engine 🚀 Post #$i #FlutterDev';
      }
      if (postType == PostType.imageOnly ||
          postType == PostType.textWithImage) {
        image = 'https://picsum.photos/seed/$i/600/400';
      }
      if (postType == PostType.videoOnly ||
          postType == PostType.textWithVideo) {
        if (_engineFeed.isNotEmpty) {
          vIndex = videoCounter % _engineFeed.length;
          video = _engineFeed[vIndex];
        }
        videoCounter++;
      }

      posts.add(FeedPost(
        postId: 'post_$i',
        type: postType,
        userName: 'Developer $i',
        userHandle: '@dev_$i',
        avatarUrl: 'https://i.pravatar.cc/150?u=$i',
        textContent: text,
        imageUrl: image,
        videoPayload: video,
        engineVideoIndex: vIndex,
      ));
    }
    return posts;
  }

  void _reportWindowSize() {
    Telemetry.instance.set(
      TelemetryKeys.feedWindowSize,
      '$_windowStart–$windowEnd (${_window.length} live)',
    );
  }
}
