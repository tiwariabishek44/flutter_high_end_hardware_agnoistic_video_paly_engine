/// The main feed screen — the first route after the splash completes.
///
/// Architecture overview:
/// - Owns the [WindowedFeedSource] (sliding 50-post window over up to 400
///   total generated posts backed by the [VideoPayload] list from the engine).
/// - Drives [ScrollBus] and [ScrollIntentDetector] from [NotificationListener]
///   so the engine can gate assignment during fast flings.
/// - Delegates actual video lifecycle to [VideoCard] (via [PostWidget]) which
///   listens to [AssignmentBus], [CardVisibilityBus], and [ScrollBus].
/// - Implements [WidgetsBindingObserver] so [AppLifecycleManager] receives
///   foreground/background transitions.
/// - Includes a toggleable [TelemetryDashboard] HUD for development builds.
library feed_engine.ui.feed_screen;

import 'dart:async';
import 'dart:io' show ProcessInfo;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../feed/windowed_feed_source.dart';
import '../core/video_pool_manager.dart';
import '../lifecycle/app_lifecycle_manager.dart';
import '../lifecycle/network_monitor.dart';
import '../scroll/scroll_bus.dart';
import '../scroll/scroll_intent_detector.dart';
import '../scroll/card_visibility_bus.dart';
import '../core/background_engine.dart';
import '../core/telemetry.dart';
import '../config/telemetry_keys.dart';
import '../models/video_payload.dart';
import 'post_widget.dart';
import 'telemetry_dashboard.dart';

/// Main feed list screen.
class FeedScreen extends StatefulWidget {
  /// Pool of [VideoPayload] objects registered with the engine during boot.
  final List<VideoPayload> initialFeed;

  const FeedScreen({super.key, required this.initialFeed});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> with WidgetsBindingObserver {
  /// Sliding-window source: exposes [totalCount] items but only holds 50
  /// generated [FeedPost] objects in memory at once.
  late WindowedFeedSource _feedSource;

  /// Shared notifier: the currently-playing tweetId.  Passed to every
  /// [PostWidget] → [VideoCard] so cards can highlight/dim appropriately.
  final ValueNotifier<String?> activeId = ValueNotifier(null);

  /// Controls the collapsible telemetry HUD at the bottom of the screen.
  final ValueNotifier<bool> showTelemetry = ValueNotifier(false);

  final ScrollController _scrollController = ScrollController();
  Timer? _ramPoller;
  double _lastScrollOffset = 0;
  DateTime _lastScrollTime = DateTime.now();

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();

    // Windowed source: generates posts on demand, not all 400 upfront.
    _feedSource = WindowedFeedSource(widget.initialFeed);
    _feedSource.addListener(_onFeedWindowChanged);

    WidgetsBinding.instance.addObserver(this);

    // Start the 24-hour token-rotation loop (public method).
    AppLifecycleManager.instance.startTokenRotation();

    // Limit Flutter's image cache to prevent OOM on photo-heavy feeds.
    PaintingBinding.instance.imageCache.maximumSize = 100;
    PaintingBinding.instance.imageCache.maximumSizeBytes = 50 * 1024 * 1024;

    // Push current RSS to the telemetry HUD every 2 seconds.
    _ramPoller = Timer.periodic(const Duration(seconds: 2), (_) {
      final rss = ProcessInfo.currentRss;
      Telemetry.instance.set(
        TelemetryKeys.ramMb,
        (rss / 1024 / 1024).toStringAsFixed(1),
      );
    });

    ScrollBus.instance.isScrolling.addListener(_onScrollSettleGlobal);
    CardVisibilityBus.instance.fullyVisible.addListener(_onCrownDropped);

    // Wire up real connectivity probing for circuit-breaker recovery.
    NetworkMonitor.instance.startConnectivityProbe();
  }

  @override
  void dispose() {
    _feedSource.removeListener(_onFeedWindowChanged);
    _feedSource.dispose();
    _ramPoller?.cancel();
    _scrollController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    AppLifecycleManager.instance.dispose();
    ScrollBus.instance.isScrolling.removeListener(_onScrollSettleGlobal);
    CardVisibilityBus.instance.fullyVisible.removeListener(_onCrownDropped);
    ScrollBus.instance.forceSettle();
    NetworkMonitor.instance.stopConnectivityProbe();
    super.dispose();
  }

  // ── Feed window ───────────────────────────────────────────────────────────

  /// Triggers a rebuild when [WindowedFeedSource] shifts its window.
  void _onFeedWindowChanged() {
    if (mounted) setState(() {});
  }

  // ── Scroll / visibility callbacks ─────────────────────────────────────────

  /// Fires when the fully-visible crown is vacated (user scrolled away from
  /// the playing card).  Pauses playback unless it was a tiny micro-scroll.
  void _onCrownDropped() {
    if (CardVisibilityBus.instance.fullyVisible.value != null) return;

    // A low-velocity crown-drop with content still on screen is a
    // micro-scroll — do not pause, let _onScrollSettleGlobal handle it.
    final vel = ScrollIntentDetector.instance.currentVelocity;
    final stillOnScreen =
        CardVisibilityBus.instance.partiallyVisible.value.isNotEmpty;
    if (vel < 80 && stillOnScreen) return;

    VideoPoolManager.instance.pauseCurrentForScroll();
  }

  /// Fires when [ScrollBus.isScrolling] changes.
  /// On settle: finds the winner card and drives assign + play.
  void _onScrollSettleGlobal() {
    if (ScrollBus.instance.isScrolling.value) {
      VideoPoolManager.instance.pauseCurrentForScroll();
      return;
    }

    final winnerIndex = CardVisibilityBus.instance.fullyVisible.value;
    if (winnerIndex == null) {
      VideoPoolManager.instance.pauseCurrentForScroll();
      return;
    }

    final winnerPost = _feedSource.getPost(winnerIndex);
    if (winnerPost == null ||
        winnerPost.videoPayload == null ||
        winnerPost.engineVideoIndex == null) {
      VideoPoolManager.instance.pauseCurrentForScroll();
      return;
    }

    final winnerVideo = winnerPost.videoPayload!;
    final vIndex = winnerPost.engineVideoIndex!;

    BackgroundEngine.instance.prewarmVideo(winnerVideo.tweetId);
    Telemetry.instance.updatePipeline(
      winnerVideo.tweetId,
      'READY_TO_ASSIGN',
      30,
    );

    VideoPoolManager.instance.assign(
      winnerVideo.tweetId,
      BackgroundEngine.instance.getProxyUrl(winnerVideo.tweetId),
      vIndex,
    );

    activeId.value = winnerVideo.tweetId;
    VideoPoolManager.instance.play(winnerVideo.tweetId);
  }

  /// Dispatches scroll metrics to [ScrollBus] and [ScrollIntentDetector].
  /// For slow scrolls that never set [ScrollBus.isScrolling], schedules a
  /// post-frame evaluation so [CardVisibilityBus] has settled first.
  void _onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification) {
      final now = DateTime.now();
      final elapsed = now.difference(_lastScrollTime).inMilliseconds;
      final pixels = notification.metrics.pixels;

      // Guard: skip samples where elapsed < 16 ms (sub-frame interval).
      // At sub-frame intervals the delta/elapsed ratio produces artificially
      // high velocity spikes — even a 1 px micro-movement reads as 1 000+ px/s
      // and falsely triggers the fling gate on the very first touch. Discarding
      // these samples keeps the velocity signal physically meaningful.
      if (elapsed >= 16) {
        final delta = (pixels - _lastScrollOffset).abs();
        final vel = (delta / elapsed) * 1000;
        ScrollBus.instance.onScrollUpdate(vel);
        ScrollIntentDetector.instance.updateVelocity(vel);
        Telemetry.instance.set(
          TelemetryKeys.scrollVelocity,
          vel.toStringAsFixed(0),
        );
        Telemetry.instance.set(
          TelemetryKeys.scrollState,
          vel > 3000
              ? 'FLING'
              : vel > 600
              ? 'BROWSE'
              : 'SETTLED',
        );
      }
      _lastScrollOffset = pixels;
      _lastScrollTime = now;
    } else if (notification is ScrollEndNotification) {
      ScrollBus.instance.onScrollUpdate(0.0);
      ScrollIntentDetector.instance.updateVelocity(0.0);
      Telemetry.instance.set(TelemetryKeys.scrollVelocity, '0');
      Telemetry.instance.set(TelemetryKeys.scrollState, 'SETTLED');
      // For slow scrolls ScrollBus.isScrolling was never true, so the
      // ValueNotifier listener never fires.  Schedule an explicit evaluation
      // after the frame so VisibilityDetector reports the final fractions.
      if (!ScrollBus.instance.isScrolling.value) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onScrollSettleGlobal();
        });
      }
    }
  }

  // ── App lifecycle ─────────────────────────────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AppLifecycleManager.instance.handleLifecycleChange(state);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1,
        shadowColor: Colors.grey.shade200,
        centerTitle: true,
        title: const Text(
          'Social Feed',
          style: TextStyle(
            color: Colors.black87,
            fontWeight: FontWeight.bold,
            letterSpacing: 1,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.bug_report_outlined,
              color: Colors.blueAccent,
            ),
            onPressed: () => showTelemetry.value = !showTelemetry.value,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                _onScrollNotification(n);
                return true;
              },
              child: ListView.builder(
                controller: _scrollController,
                itemCount: _feedSource.totalCount,
                cacheExtent: 2500,
                itemBuilder: (context, index) {
                  _feedSource.onScrollIndex(index);
                  final post = _feedSource.getPost(index);

                  // Show a slim placeholder for posts outside the live window.
                  if (post == null) {
                    return const SizedBox(
                      height: 80,
                      child: Center(
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: Colors.blueAccent,
                        ),
                      ),
                    );
                  }

                  return RepaintBoundary(
                    child: PostWidget(
                      post: post,
                      listIndex: index,
                      activeId: activeId,
                    ),
                  );
                },
              ),
            ),
          ),

          // Collapsible telemetry HUD — toggle with the bug icon in AppBar.
          ValueListenableBuilder<bool>(
            valueListenable: showTelemetry,
            builder: (context, isShowing, child) {
              return AnimatedSize(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeInOut,
                child: isShowing
                    ? const RepaintBoundary(child: TelemetryDashboard())
                    : const SizedBox.shrink(),
              );
            },
          ),
        ],
      ),
    );
  }
}
