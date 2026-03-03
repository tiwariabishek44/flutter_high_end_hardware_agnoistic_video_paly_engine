/// Full-screen playback controls overlay shown inside [VideoDetailScreen].
///
/// Features:
/// - Auto-hides controls after 3 s of playback.
/// - Tap anywhere to toggle control visibility.
/// - Centre play/pause circle.
/// - Bottom bar: draggable seek slider, play/pause button, volume toggle,
///   CC and fullscreen icons, formatted time readout.
library feed_engine.ui.video_detail_overlay;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

/// Twitter-style playback overlay for the full-screen detail view.
class VideoDetailOverlay extends StatefulWidget {
  final Player player;
  const VideoDetailOverlay({super.key, required this.player});

  @override
  State<VideoDetailOverlay> createState() => _VideoDetailOverlayState();
}

class _VideoDetailOverlayState extends State<VideoDetailOverlay> {
  bool _isDragging = false;
  Duration _dragPosition = Duration.zero;
  bool _showControls = true;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _startHideTimer();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  // ── Auto-hide timer ───────────────────────────────────────────────────────

  void _startHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && widget.player.state.playing) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _startHideTimer();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  String _formatDuration(Duration d) {
    final min = d.inMinutes.remainder(60).toString();
    final sec = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$min:$sec';
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleControls,
      child: AnimatedOpacity(
        opacity: _showControls ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 250),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // ── Centre play/pause button ────────────────────────────────────
            Center(
              child: GestureDetector(
                onTap: () {
                  widget.player.playOrPause();
                  _startHideTimer();
                },
                child: StreamBuilder<bool>(
                  stream: widget.player.stream.playing,
                  builder: (context, snapshot) {
                    final isPlaying =
                        snapshot.data ?? widget.player.state.playing;
                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: const BoxDecoration(
                        color: Colors.black45,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isPlaying ? Icons.pause : Icons.play_arrow,
                        color: Colors.white,
                        size: 48,
                      ),
                    );
                  },
                ),
              ),
            ),

            // ── Bottom control bar ──────────────────────────────────────────
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.transparent, Colors.black87],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                child: StreamBuilder<Duration>(
                  stream: widget.player.stream.position,
                  builder: (context, snapshot) {
                    final position =
                        snapshot.data ?? widget.player.state.position;
                    final duration = widget.player.state.duration;
                    final currentPos = _isDragging ? _dragPosition : position;

                    double maxVal = duration.inMilliseconds.toDouble();
                    if (maxVal <= 0) maxVal = 1.0;
                    final double val =
                        currentPos.inMilliseconds.toDouble().clamp(0.0, maxVal);

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // Floating icon row (CC, volume, fullscreen)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            const Icon(
                              Icons.closed_caption,
                              color: Colors.white,
                              size: 20,
                            ),
                            const SizedBox(width: 16),
                            StreamBuilder<double>(
                              stream: widget.player.stream.volume,
                              builder: (ctx, snap) {
                                final isMuted = (snap.data ?? 100) == 0;
                                return GestureDetector(
                                  onTap: () => widget.player
                                      .setVolume(isMuted ? 100 : 0),
                                  child: Icon(
                                    isMuted
                                        ? Icons.volume_off
                                        : Icons.volume_up,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 16),
                            const Icon(
                              Icons.fullscreen,
                              color: Colors.white,
                              size: 20,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),

                        // Play/pause + seek slider row
                        Row(
                          children: [
                            GestureDetector(
                              onTap: () {
                                widget.player.playOrPause();
                                _startHideTimer();
                              },
                              child: StreamBuilder<bool>(
                                stream: widget.player.stream.playing,
                                builder: (ctx, snap) {
                                  final isPlaying =
                                      snap.data ?? widget.player.state.playing;
                                  return Icon(
                                    isPlaying ? Icons.pause : Icons.play_arrow,
                                    color: Colors.white,
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: SliderTheme(
                                data: SliderThemeData(
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 14,
                                  ),
                                  activeTrackColor: Colors.white,
                                  inactiveTrackColor: Colors.white38,
                                  thumbColor: Colors.white,
                                ),
                                child: Slider(
                                  value: val,
                                  max: maxVal,
                                  onChanged: (v) {
                                    setState(() {
                                      _isDragging = true;
                                      _dragPosition = Duration(
                                        milliseconds: v.toInt(),
                                      );
                                    });
                                    _startHideTimer();
                                  },
                                  onChangeEnd: (v) {
                                    widget.player.seek(
                                      Duration(milliseconds: v.toInt()),
                                    );
                                    setState(() => _isDragging = false);
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),

                        // Time readout
                        Text(
                          '${_formatDuration(currentPos)} / ${_formatDuration(duration)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
