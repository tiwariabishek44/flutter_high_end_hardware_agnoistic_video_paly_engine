/// The social-media post chassis rendered for every item in the feed list.
///
/// [PostWidget] knows nothing about the video engine directly — it delegates
/// all video concerns to [VideoCard].  Its own responsibility is:
/// - Rendering the Twitter-style post header (avatar, name, handle, text).
/// - Conditionally embedding a [VideoCard] or network image based on
///   [FeedPost.type].
/// - Orchestrating the [CardVisibilityBus] freeze/unfreeze pattern around
///   detail-screen navigation so visibility events are suppressed while the
///   Hero animation is in flight.
/// - Rendering the static action bar (reply, retweet, like, stats).
library feed_engine.ui.post_widget;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/video_pool_manager.dart';
import '../models/feed_post.dart';
import '../scroll/card_visibility_bus.dart';
import 'video_card.dart';
import 'video_detail_screen.dart';

/// Renders a single social-media post: header, optional media, action bar.
class PostWidget extends StatelessWidget {
  final FeedPost post;

  /// Position of this item in the scrollable list — passed down to [VideoCard]
  /// and ultimately to [CardVisibilityBus] for fraction-based tracking.
  final int listIndex;

  /// Shared [ValueNotifier] owned by [FeedScreen]; holds the tweetId of the
  /// currently-playing video so cards can highlight themselves.
  final ValueNotifier<String?> activeId;

  const PostWidget({
    super.key,
    required this.post,
    required this.listIndex,
    required this.activeId,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.black,
        border: Border(bottom: BorderSide(color: Colors.white10, width: 1)),
      ),
      padding: const EdgeInsets.only(top: 12, left: 16, right: 16, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header: avatar + name + handle + optional text ────────────────
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: Colors.grey.shade800,
                backgroundImage: NetworkImage(post.avatarUrl),
                onBackgroundImageError: (_, __) {},
                child:
                    const Icon(Icons.person, color: Colors.white38, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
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
                            color: Colors.blue, size: 16),
                        const SizedBox(width: 4),
                        Text(
                          post.userHandle,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    if (post.textContent != null)
                      Text(
                        post.textContent!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          height: 1.3,
                        ),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.more_horiz, color: Colors.white54),
            ],
          ),

          // ── Media content + action bar ────────────────────────────────────
          Padding(
            padding: const EdgeInsets.only(left: 56, top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Static image (imageOnly / textWithImage posts).
                if (post.imageUrl != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.network(
                      post.imageUrl!,
                      height: 200,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        height: 200,
                        width: double.infinity,
                        color: Colors.grey.shade900,
                        child: const Icon(Icons.broken_image,
                            color: Colors.white24, size: 48),
                      ),
                    ),
                  ),

                // Video card (videoOnly / textWithVideo posts).
                // Freezes the visibility bus while navigating to detail so
                // card assignment events don't fire during the Hero animation.
                if (post.videoPayload != null && post.engineVideoIndex != null)
                  VideoCard(
                    payload: post.videoPayload!,
                    activeId: activeId,
                    listIndex: listIndex,
                    videoIndex: post.engineVideoIndex!,
                    onVideoTap: () {
                      CardVisibilityBus.instance.freeze();
                      VideoPoolManager.instance.pauseAll();

                      // ── Twitter-style slide-from-right transition ──────────
                      // CupertinoPageRoute gives a native iOS right-to-left
                      // slide with swipe-back-to-dismiss for free. The Hero
                      // widget animates independently on its own arc.
                      Navigator.push(
                        context,
                        CupertinoPageRoute(
                          builder: (_) => VideoDetailScreen(post: post),
                        ),
                      ).then((_) {
                        // ── Previous approach: crossfade via PageRouteBuilder ──
                        // Kept commented for future reference if we want to
                        // return to a fade-in / fade-out transition instead.
                        //
                        // Navigator.push(
                        //   context,
                        //   PageRouteBuilder(
                        //     transitionDuration: const Duration(milliseconds: 350),
                        //     pageBuilder: (_, __, ___) =>
                        //         VideoDetailScreen(post: post),
                        //   ),
                        // ).then((_) {

                        // Unfreeze first so the bus can re-evaluate crowns.
                        CardVisibilityBus.instance.unfreeze();
                        // Resume the slot that was crowned when we left.
                        if (post.videoPayload != null) {
                          VideoPoolManager.instance.resumeActive(
                            post.videoPayload!.tweetId,
                          );
                        }
                      });
                    },
                  ),

                // Action bar: reply, retweet, like, stats, bookmark, share.
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 8, right: 20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _actionIcon(Icons.chat_bubble_outline, '61'),
                      _actionIcon(Icons.repeat, '84'),
                      _actionIcon(Icons.favorite_border, '1.4K'),
                      _actionIcon(Icons.bar_chart, '56.3K'),
                      const Row(
                        children: [
                          Icon(Icons.bookmark_border,
                              color: Colors.white54, size: 18),
                          SizedBox(width: 16),
                          Icon(Icons.share, color: Colors.white54, size: 18),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionIcon(IconData icon, String count) {
    return Row(
      children: [
        Icon(icon, color: Colors.white54, size: 18),
        const SizedBox(width: 6),
        Text(
          count,
          style: const TextStyle(color: Colors.white54, fontSize: 13),
        ),
      ],
    );
  }
}
