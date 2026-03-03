/// Full-screen video detail view — the "theater" destination.
///
/// Arrived at via a shared-element Hero transition initiated by [PostWidget]
/// when the user taps a [VideoCard].
///
/// Design principles:
/// - Reuses the **already-running** [VideoController] from [VideoPoolManager]
///   instead of creating a new one, so playback is seamless (zero rebuffer).
/// - Falls back to a thumbnail + loading icon when the pool has no controller
///   for this post (should not occur in normal flow).
/// - Displays a scrollable social metadata section below the video player.
library feed_engine.ui.video_detail_screen;

import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models/feed_post.dart';
import '../core/video_pool_manager.dart';
import 'video_detail_overlay.dart';

/// Theater screen: Hero video player + social post metadata.
class VideoDetailScreen extends StatefulWidget {
  /// The full [FeedPost] received from the feed — provides both video payload
  /// and social metadata (avatar, name, handle, text content).
  final FeedPost post;

  const VideoDetailScreen({super.key, required this.post});

  @override
  State<VideoDetailScreen> createState() => _VideoDetailScreenState();
}

class _VideoDetailScreenState extends State<VideoDetailScreen> {
  VideoController? _controller;

  @override
  void initState() {
    super.initState();
    final tweetId = widget.post.videoPayload?.tweetId;
    if (tweetId != null) {
      _controller = VideoPoolManager.instance.getController(tweetId);
      // Claim exclusive audio focus: un-mute & play this slot, silence others.
      if (_controller != null) {
        VideoPoolManager.instance.play(tweetId);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final controller = _controller;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Hero video player (aspect-ratio locked, matches feed card) ──
            if (post.videoPayload != null)
              Hero(
                tag: 'hero_video_${post.videoPayload!.tweetId}',
                child: Material(
                  type: MaterialType.transparency,
                  // Phase 7: AspectRatio instead of fixed SizedBox height so the
                  // Hero content is geometrically identical to the feed card.
                  // Flutter's Hero flight then animates a clean expansion with no
                  // layout jump at either end of the transition.
                  child: AspectRatio(
                    aspectRatio: post.videoPayload!.aspectRatio,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        controller != null
                            ? Video(
                                controller: controller,
                                fill: Colors.black,
                              )
                            : Image.network(
                                post.videoPayload!.thumbnailUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => ColoredBox(
                                  color: Colors.grey.shade900,
                                  child: const Center(
                                    child: Icon(Icons.ondemand_video,
                                        color: Colors.white24, size: 48),
                                  ),
                                ),
                              ),
                        if (controller != null)
                          VideoDetailOverlay(player: controller.player),
                      ],
                    ),
                  ),
                ),
              ),

            // ── Scrollable social metadata ──────────────────────────────────
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Avatar + name + handle
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: Colors.grey.shade800,
                          backgroundImage: NetworkImage(post.avatarUrl),
                          onBackgroundImageError: (_, __) {},
                          child: const Icon(Icons.person,
                              color: Colors.white38, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  post.userName,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.verified,
                                    color: Colors.amber, size: 16),
                              ],
                            ),
                            Text(
                              post.userHandle,
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        const Icon(Icons.more_vert, color: Colors.white54),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Post text
                    if (post.textContent != null)
                      Text(
                        post.textContent!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          height: 1.4,
                        ),
                      ),

                    const SizedBox(height: 24),
                    const Divider(color: Colors.white10),
                    const SizedBox(height: 12),

                    // Action bar
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _detailAction(Icons.chat_bubble_outline, '61'),
                        _detailAction(Icons.repeat, '84'),
                        _detailAction(Icons.favorite_border, '1.4K'),
                        _detailAction(Icons.bar_chart, '56.3K'),
                        const Icon(Icons.bookmark_border,
                            color: Colors.white54, size: 22),
                        const Icon(Icons.share,
                            color: Colors.white54, size: 22),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Divider(color: Colors.white10),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailAction(IconData icon, String count) {
    return Row(
      children: [
        Icon(icon, color: Colors.white54, size: 22),
        const SizedBox(width: 6),
        Text(
          count,
          style: const TextStyle(color: Colors.white54, fontSize: 14),
        ),
      ],
    );
  }
}
