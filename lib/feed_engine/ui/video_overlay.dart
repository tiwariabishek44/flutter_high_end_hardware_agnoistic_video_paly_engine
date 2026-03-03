/// Transparent overlay rendered on top of every feed video card.
///
/// Responsibilities:
/// - Forwards single-tap to the parent [VideoCard] callback so navigation
///   can be handled one level up (keeping this widget interaction-agnostic).
/// - Handles double-tap to toggle mute/unmute on the underlying [Player].
/// - Shows a brief icon flash when the user double-taps.
/// - Renders a persistent volume-state indicator in the bottom-right corner.
/// - Renders a thin linear progress bar anchored to the bottom edge.
library feed_engine.ui.video_overlay;

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

/// Feed-card overlay: tap → navigate, double-tap → mute toggle, progress bar.
class VideoOverlay extends StatefulWidget {
  final Player player;

  /// Whether this card is the actively-playing focal card.
  final bool isFocused;

  /// Called when the user taps once — typically navigates to detail screen.
  final VoidCallback onTap;

  const VideoOverlay({
    super.key,
    required this.player,
    required this.isFocused,
    required this.onTap,
  });

  @override
  State<VideoOverlay> createState() => _VideoOverlayState();
}

class _VideoOverlayState extends State<VideoOverlay> {
  bool _showFeedback = false;
  IconData _feedbackIcon = Icons.volume_up;

  /// Flashes [icon] in the centre for 600 ms then hides it.
  void _triggerFeedback(IconData icon) {
    setState(() {
      _feedbackIcon = icon;
      _showFeedback = true;
    });
    Future.delayed(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _showFeedback = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // ── Gesture layer ──────────────────────────────────────────────────
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          // Single tap bubbles up to the card — triggers detail navigation.
          onTap: widget.onTap,
          onDoubleTap: () {
            final muting = widget.player.state.volume > 0;
            widget.player.setVolume(muting ? 0 : 100);
            _triggerFeedback(muting ? Icons.volume_off : Icons.volume_up);
          },
        ),

        // ── Centre action flash (mute / unmute feedback) ───────────────────
        if (_showFeedback)
          Center(
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: const BoxDecoration(
                color: Colors.black45,
                shape: BoxShape.circle,
              ),
              child: Icon(_feedbackIcon, color: Colors.white, size: 42),
            ),
          ),

        // ── Controls: volume badge + progress bar ──────────────────────────
        // Phase 6: staged reveal — fade in 200 ms after playback begins so the
        // thumbnail dissolve finishes before UI chrome appears over the video.
        StreamBuilder<bool>(
          stream: widget.player.stream.playing,
          builder: (context, snap) {
            final playing = snap.data ?? false;
            return AnimatedOpacity(
              opacity: playing ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 200),
              child: Stack(
                children: [
                  // ── Volume-state badge (bottom-right) ──────────────────
                  Positioned(
                    bottom: 25,
                    right: 20,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(
                        color: Colors.black38,
                        shape: BoxShape.circle,
                      ),
                      child: StreamBuilder<double>(
                        stream: widget.player.stream.volume,
                        builder: (context, snapshot) {
                          final isMuted = (snapshot.data ?? 100) == 0;
                          return Icon(
                            isMuted ? Icons.volume_off : Icons.volume_up,
                            color: Colors.white,
                            size: 18,
                          );
                        },
                      ),
                    ),
                  ),

                  // ── Linear progress bar (bottom edge) ──────────────────
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: StreamBuilder<Duration>(
                      stream: widget.player.stream.position,
                      builder: (context, snapshot) {
                        final pos = snapshot.data ?? Duration.zero;
                        final dur = widget.player.state.duration;
                        return LinearProgressIndicator(
                          value: dur.inMilliseconds > 0
                              ? (pos.inMilliseconds / dur.inMilliseconds)
                              : 0.0,
                          backgroundColor: Colors.white10,
                          color: Colors.blueAccent.withValues(alpha: 0.8),
                          minHeight: 3,
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
