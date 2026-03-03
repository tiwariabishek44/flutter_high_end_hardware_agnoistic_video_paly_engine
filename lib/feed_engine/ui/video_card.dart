/// The core video card widget — the primary building block of the feed.
///
/// Each [VideoCard] manages its own slice of the engine lifecycle:
/// - Listens to [AssignmentBus] to detect when the pool assigns or evicts a
///   [VideoController] for this card's [VideoPayload.tweetId].
/// - Listens to [CardVisibilityBus] for partial-visibility (≥40 %) and
///   full-visibility (≥60 %) events to drive prewarming and playback.
/// - Listens to [ScrollBus] to defer assign calls during fast scrolls.
/// - Uses a generation counter ([_hookGeneration]) to atomically invalidate
///   all stream subscriptions when a new player is hooked in — prevents
///   "callback from previous player" races.
/// - Renders thumbnail under a crossfading [Video] widget so the first frame
///   appears without a black flash.
library feed_engine.ui.video_card;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../core/background_engine.dart';
import '../core/video_pool_manager.dart';
import '../core/telemetry.dart';
import '../config/telemetry_keys.dart';
import '../scroll/scroll_bus.dart';
import '../scroll/card_visibility_bus.dart';
import '../feed/assignment_bus.dart';
import '../feed/video_scout.dart';
import '../models/video_payload.dart';
import 'video_overlay.dart';

/// A single-video feed card backed by the pool engine.
///
/// [listIndex] is this card's position in the scroll list and is used by
/// [CardVisibilityBus] to track fractional visibility.
/// [videoIndex] is the index into the circular video payload array, used by
/// [VideoScout] to maintain the preload window.
class VideoCard extends StatefulWidget {
  final VideoPayload payload;

  /// Shared [ValueNotifier] owned by [FeedScreen]; set to the currently
  /// playing [VideoPayload.tweetId] so cards can highlight themselves.
  final ValueNotifier<String?> activeId;

  final int listIndex;
  final int videoIndex;

  /// Optional callback invoked on single tap → detail navigation.
  final VoidCallback? onVideoTap;

  const VideoCard({
    super.key,
    required this.payload,
    required this.activeId,
    required this.listIndex,
    required this.videoIndex,
    this.onVideoTap,
  });

  @override
  State<VideoCard> createState() => _VideoCardState();
}

class _VideoCardState extends State<VideoCard> {
  // Thumbnail curtain — starts fully opaque, animated to 0.0 when the first
  // video frame is confirmed rendered so the still image "comes alive" with
  // zero black flash. Reset to 1.0 whenever a new controller is hooked in.
  double _thumbnailOpacity = 1.0;
  bool _playerReady = false;
  Player? _hookedPlayer;

  StreamSubscription<bool>? _playSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<bool>? _bufSub;
  StreamSubscription<String>? _errSub;

  DateTime? _playCalledAt;
  bool _wasPartiallyVisible = false;
  bool _wasFocused = false;

  // Generation counter — incremented every time subscriptions are torn down.
  // Callbacks capture the generation at hook-time and bail out if it differs,
  // preventing stale events from a previously-bound player.
  int _hookGeneration = 0;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    AssignmentBus.instance.addListener(_onAssignment);
    CardVisibilityBus.instance.partiallyVisible
        .addListener(_onPartialVisibility);
    CardVisibilityBus.instance.fullyVisible.addListener(_onFullVisibility);
    ScrollBus.instance.isScrolling.addListener(_onScrollStateChange);
    _onAssignment();
  }

  @override
  void didUpdateWidget(VideoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // When the pool recycles this widget slot to show a different video,
    // tear down old subscriptions and re-hook for the new payload.
    if (oldWidget.payload.tweetId != widget.payload.tweetId) {
      _cancelSubscriptions();
      setState(() {
        _playerReady = false;
        _thumbnailOpacity = 1.0;
      });
      _onAssignment();
    }
  }

  @override
  void dispose() {
    AssignmentBus.instance.removeListener(_onAssignment);
    CardVisibilityBus.instance.partiallyVisible
        .removeListener(_onPartialVisibility);
    CardVisibilityBus.instance.fullyVisible.removeListener(_onFullVisibility);
    ScrollBus.instance.isScrolling.removeListener(_onScrollStateChange);
    _cancelSubscriptions();
    super.dispose();
  }

  // ── Bus listeners ─────────────────────────────────────────────────────────

  /// Called when scroll settles: triggers assign if this card is partially
  /// visible so the pool can attach a player that was deferred during scrolling.
  void _onScrollStateChange() {
    if (ScrollBus.instance.isScrolling.value) return;
    if (!CardVisibilityBus.instance.partiallyVisible.value
        .contains(widget.listIndex)) return;

    Telemetry.instance
        .updatePipeline(widget.payload.tweetId, 'SCROLL_SETTLE', 10);
    BackgroundEngine.instance.prewarmVideo(widget.payload.tweetId);
    VideoPoolManager.instance.assign(
      widget.payload.tweetId,
      BackgroundEngine.instance.getProxyUrl(widget.payload.tweetId),
      widget.videoIndex,
    );
  }

  /// Called when the partial-visibility set changes.
  /// Triggers preload/assign when this card first enters the ≥40 % zone.
  void _onPartialVisibility() {
    final isVisible = CardVisibilityBus.instance.partiallyVisible.value
        .contains(widget.listIndex);
    if (!isVisible) {
      _wasPartiallyVisible = false;
      return;
    }
    if (_wasPartiallyVisible) return;
    _wasPartiallyVisible = true;

    VideoScout.instance.updateWindow(widget.videoIndex);

    if (ScrollBus.instance.isScrolling.value) {
      Telemetry.instance.incrementScrollDeferred();
      return;
    }

    Telemetry.instance
        .updatePipeline(widget.payload.tweetId, 'VISIBILITY_GAINED', 10);
    VideoPoolManager.instance.assign(
      widget.payload.tweetId,
      BackgroundEngine.instance.getProxyUrl(widget.payload.tweetId),
      widget.videoIndex,
    );
  }

  /// Called when the fully-visible (≥60 %) crown changes.
  /// The card that holds the crown auto-plays; the previous crown yields.
  void _onFullVisibility() {
    final isFocused =
        CardVisibilityBus.instance.fullyVisible.value == widget.listIndex;
    if (!isFocused) {
      _wasFocused = false;
      return;
    }
    if (_wasFocused) return;
    _wasFocused = true;

    if (ScrollBus.instance.isScrolling.value) return;

    Telemetry.instance
        .updatePipeline(widget.payload.tweetId, 'FOCUSED_READY', 20);
    widget.activeId.value = widget.payload.tweetId;
    _playCalledAt = DateTime.now();
    VideoPoolManager.instance.play(widget.payload.tweetId);
  }

  /// Called whenever [AssignmentBus] fires.
  /// Checks if a [VideoController] is now available for this card's tweetId
  /// and hooks into it, or clears state if the slot was evicted.
  void _onAssignment() {
    if (!mounted) return;
    final controller =
        VideoPoolManager.instance.getController(widget.payload.tweetId);

    if (controller == null) {
      if (_playerReady || _hookedPlayer != null) {
        setState(() {
          _thumbnailOpacity = 1.0;
          _playerReady = false;
        });
        _cancelSubscriptions();
      }
      return;
    }

    // Already hooked to this exact player instance — nothing to do.
    if (_hookedPlayer == controller.player) return;

    setState(() {
      _thumbnailOpacity = 1.0;
      _playerReady = false;
    });
    Telemetry.instance
        .updatePipeline(widget.payload.tweetId, 'PROXY_BIND_SUCCESS', 70);
    _attachPlayerHooks(controller.player);
  }

  // ── Player hooks ──────────────────────────────────────────────────────────

  /// Subscribes to [Player] streams and captures the current [_hookGeneration]
  /// so that stale callbacks self-cancel if the generation advances before
  /// they fire.
  void _attachPlayerHooks(Player p) {
    if (_hookedPlayer == p) return;
    _cancelSubscriptions();
    _hookedPlayer = p;
    _playCalledAt = null;

    final int currentGen = _hookGeneration;
    Telemetry.instance
        .log('HOOKS', '🔗 ${widget.payload.tweetId} (Gen: $currentGen)');

    // Playing stream: used as a fallback to force-show video when position
    // stream is silent (network error recovery path).
    _playSub = p.stream.playing.listen((playing) {
      if (!mounted || currentGen != _hookGeneration) return;
      if (!playing) return;

      _playCalledAt ??= DateTime.now();
      Telemetry.instance.set(
        TelemetryKeys.lastTtff,
        '${DateTime.now().difference(_playCalledAt!).inMilliseconds}ms',
      );
      Telemetry.instance
          .updatePipeline(widget.payload.tweetId, 'PLAYING_UI', 100);

      if (!_playerReady) {
        // Defer one frame so the GPU has committed the first video frame to
        // the surface before we start dissolving the thumbnail curtain.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || currentGen != _hookGeneration) return;
          setState(() {
            _playerReady = true;
            _thumbnailOpacity = 0.0;
          });
        });
        Telemetry.instance.log(
          'HOOKS',
          '🔧 Force-ready via playing stream: ${widget.payload.tweetId}',
        );
      }
    });

    // Position stream: primary first-frame detector.
    _posSub = p.stream.position.listen((pos) {
      if (!mounted || currentGen != _hookGeneration || _playerReady) return;

      if (pos > Duration.zero && _playCalledAt != null) {
        final crossMs =
            DateTime.now().difference(_playCalledAt!).inMilliseconds;
        Telemetry.instance.set(TelemetryKeys.crossfadeMs, '${crossMs}ms');
        Telemetry.instance
            .updatePipeline(widget.payload.tweetId, 'FIRST_FRAME_RENDER', 95);
        // One-frame defer: ensures the decoder has painted frame 1 to the
        // surface before the thumbnail curtain starts its 250 ms dissolve.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || currentGen != _hookGeneration) return;
          setState(() {
            _playerReady = true;
            _thumbnailOpacity = 0.0;
          });
        });
      }
    });

    // Buffering stream: increments the telemetry stall counter.
    _bufSub = p.stream.buffering.listen((buffering) {
      if (!mounted || currentGen != _hookGeneration) return;
      if (buffering) Telemetry.instance.incrementBuffering();
    });

    // Error stream: increments the telemetry engine-error counter.
    _errSub = p.stream.error.listen((error) {
      if (!mounted || currentGen != _hookGeneration) return;
      if (error.isNotEmpty) Telemetry.instance.incrementError();
    });

    // If this card is already the active card and the player is idle,
    // resume playback immediately.
    if (VideoPoolManager.instance.activeSlotId == widget.payload.tweetId &&
        !p.state.playing) {
      _playCalledAt = DateTime.now();
      VideoPoolManager.instance.play(widget.payload.tweetId);
    }
  }

  /// Cancels all stream subscriptions and advances the generation counter so
  /// in-flight callbacks from the previous generation self-cancel.
  void _cancelSubscriptions() {
    _hookGeneration++; // Invalidate old callbacks instantly
    _playSub?.cancel();
    _posSub?.cancel();
    _bufSub?.cancel();
    _errSub?.cancel();
    _playSub = null;
    _posSub = null;
    _bufSub = null;
    _errSub = null;
    _hookedPlayer = null;
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return VisibilityDetector(
      key: Key(widget.payload.tweetId),
      onVisibilityChanged: (info) {
        CardVisibilityBus.instance
            .reportVisibility(widget.listIndex, info.visibleFraction);
      },
      child: ValueListenableBuilder<String?>(
        valueListenable: widget.activeId,
        builder: (context, activeIdVal, _) {
          final isFocused = activeIdVal == widget.payload.tweetId;
          final controller =
              VideoPoolManager.instance.getController(widget.payload.tweetId);

          return Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isFocused ? Colors.blueAccent : Colors.grey.shade800,
                width: 1.5,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(15),
              // Hero wraps only the video/thumbnail content — not the border/margin —
              // so the shared-element flight is a clean video expansion.
              child: Hero(
                tag: 'hero_video_${widget.payload.tweetId}',
                child: AspectRatio(
                  aspectRatio: widget.payload.aspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // ── Layer 1: Video texture ────────────────────────────────────────
                      // Always in the tree when a controller is assigned so the GPU
                      // starts decoding immediately. The thumbnail curtain (layer 2)
                      // hides it until the first frame lands — zero black flash.
                      if (controller != null)
                        IgnorePointer(
                          child: Video(
                            controller: controller,
                            fill: Colors.black,
                          ),
                        ),

                      // ── Layer 2: Thumbnail curtain ────────────────────────────────────
                      // Starts at opacity 1.0. Fades to 0.0 over 250 ms once the first
                      // video frame is confirmed rendered — the still image "comes alive".
                      AnimatedOpacity(
                        opacity: _thumbnailOpacity,
                        duration: const Duration(milliseconds: 250),
                        child: Image.network(
                          widget.payload.thumbnailUrl,
                          fit: BoxFit.cover,
                          // Phase 4: soft 150 ms fade-in from grey placeholder so
                          // the card is never blank while the network loads the thumb.
                          frameBuilder: (ctx, child, frame, sync) {
                            if (sync) return child;
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                ColoredBox(color: Colors.grey.shade900),
                                AnimatedOpacity(
                                  opacity: frame == null ? 0.0 : 1.0,
                                  duration: const Duration(milliseconds: 150),
                                  child: child,
                                ),
                              ],
                            );
                          },
                          errorBuilder: (_, __, ___) => ColoredBox(
                            color: Colors.grey.shade900,
                            child: const Center(
                              child: Icon(Icons.ondemand_video,
                                  color: Colors.white24, size: 48),
                            ),
                          ),
                        ),
                      ),

                      // ── Layer 3: Interaction overlay ──────────────────────────────────
                      if (controller != null)
                        VideoOverlay(
                          player: controller.player,
                          isFocused: isFocused,
                          onTap: () {
                            if (widget.onVideoTap != null) widget.onVideoTap!();
                          },
                        ),

                      // ── Layer 4: Buffering spinner ────────────────────────────────────
                      // Phase 5: only shown when there is NO thumbnail to act as
                      // placeholder. If thumbnailUrl is present the thumbnail IS the
                      // loading state — showing a spinner on top of it feels like a
                      // regression and is suppressed.
                      if (widget.payload.thumbnailUrl.isEmpty)
                        ValueListenableBuilder<bool>(
                          valueListenable: ScrollBus.instance.isScrolling,
                          builder: (ctx, isScrolling, _) {
                            if (controller == null &&
                                isFocused &&
                                !isScrolling) {
                              return const Center(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.blueAccent,
                                ),
                              );
                            }
                            return const SizedBox.shrink();
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
