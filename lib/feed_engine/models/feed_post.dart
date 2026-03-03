import 'video_payload.dart';

/// Discriminates the content composition of a [FeedPost].
///
/// The feed renderer uses this value to decide which sub-widget hierarchy to
/// build without requiring null-checks on multiple optional fields.
enum PostType {
  /// Post contains only text — no media.
  textOnly,

  /// Post contains only a static image.
  imageOnly,

  /// Post contains both text and an image.
  textWithImage,

  /// Post contains only a video (no caption text).
  videoOnly,

  /// Post contains a video and a caption.
  textWithVideo,
}

/// A single item in the sliding feed window.
///
/// [FeedPost] is a pure data class; it carries no widget state. The feed engine
/// constructs instances when building a window slice, and the UI layer maps
/// each instance to a [PostWidget].
///
/// Video-typed posts ([PostType.videoOnly], [PostType.textWithVideo]) may have
/// [videoPayload] and [engineVideoIndex] populated:
/// - [videoPayload] arrives asynchronously after the proxy isolate registers
///   the manifest. Until then it is `null` and the card renders a thumbnail.
/// - [engineVideoIndex] is the 0-based index into [VideoPoolManager]'s logical
///   assignment table. It identifies which player slot "owns" this post.
class FeedPost {
  /// Unique identifier for this post — matches the registry key in
  /// [BackgroundEngine] and the key in [VideoPayload.tweetId].
  final String postId;

  /// Content composition type — determines which sub-widgets are rendered.
  final PostType type;

  /// Display name of the post author.
  final String userName;

  /// @-handle of the post author (without the `@` prefix).
  final String userHandle;

  /// Remote URL of the author's avatar image.
  final String avatarUrl;

  /// Optional caption text. `null` for image-only and video-only posts.
  final String? textContent;

  /// Optional static image URL. `null` for text-only and video posts.
  final String? imageUrl;

  /// Optional resolved video payload. `null` until the proxy isolate is ready.
  final VideoPayload? videoPayload;

  /// 0-based logical video index used by [VideoPoolManager] to assign a player.
  ///
  /// `null` for posts that contain no video.
  final int? engineVideoIndex;

  const FeedPost({
    required this.postId,
    required this.type,
    required this.userName,
    required this.userHandle,
    required this.avatarUrl,
    this.textContent,
    this.imageUrl,
    this.videoPayload,
    this.engineVideoIndex,
  });
}
