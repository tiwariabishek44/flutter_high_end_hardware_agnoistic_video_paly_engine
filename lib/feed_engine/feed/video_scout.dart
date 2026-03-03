import 'dart:async';

import '../core/background_engine.dart';
import '../core/video_pool_manager.dart';
import '../models/video_payload.dart';

/// Decides which videos the [BackgroundEngine] should pre-warm based on the
/// user's current position in the feed.
///
/// The scout maintains a ±10-post window around [currentIndex] and asks
/// [BackgroundEngine.updateWindow] to download first segments for all posts
/// in that range. Requests are debounced with a 200 ms timer so that rapid
/// flings don't flood the isolate with window update commands.
///
/// ## First-load stagger
///
/// [initialStaggeredLoad] is called once from [SplashScreen] after the engine
/// boots. It triggers an [updateWindow] at index 0 so the first page of
/// segments is pre-warmed before the user sees the feed.
///
/// ## Viewport sync
///
/// Each [_triggerWindowUpdate] also calls [VideoPoolManager.updateViewportCenter]
/// so the pool's LRU eviction scorer always knows which region of the feed
/// the user is currently viewing.
class VideoScout {
  static final VideoScout instance = VideoScout._();
  VideoScout._();

  List<VideoPayload> _allPayloads = [];
  Timer? _windowDebounce;

  /// Provides the scout with the full flat list of [VideoPayload]s loaded at
  /// startup. Call this once from [SplashScreen] before [initialStaggeredLoad].
  void setPayloads(List<VideoPayload> payloads) => _allPayloads = payloads;

  /// Kicks off an initial window update at index 0 to pre-warm the first page.
  Future<void> initialStaggeredLoad() async {
    if (_allPayloads.isEmpty) return;
    _triggerWindowUpdate(0);
  }

  /// Debounced window update called by [FeedScreen] on every scroll position
  /// change. Batches rapid calls into a single [BackgroundEngine.updateWindow]
  /// invocation.
  void updateWindow(int currentIndex) {
    _windowDebounce?.cancel();
    _windowDebounce = Timer(
      const Duration(milliseconds: 200),
      () => _triggerWindowUpdate(currentIndex),
    );
  }

  void _triggerWindowUpdate(int currentIndex) {
    final start = (currentIndex - 10).clamp(0, _allPayloads.length);
    final end = (currentIndex + 10).clamp(0, _allPayloads.length);

    final activeIds = [
      for (int i = start; i < end; i++) _allPayloads[i].tweetId,
    ];

    BackgroundEngine.instance.updateWindow(activeIds);
    VideoPoolManager.instance.updateViewportCenter(currentIndex);
  }
}
