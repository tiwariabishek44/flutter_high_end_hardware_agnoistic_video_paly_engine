/// A resolved video payload returned by [BackgroundEngine] after the proxy
/// isolate has downloaded and registered an HLS manifest.
///
/// Every field is required — a [VideoPayload] is only constructed once the
/// proxy is ready and the manifest bytes are in hand. The UI layer holds a
/// nullable [VideoPayload?] until that moment and renders a placeholder.
///
/// Field semantics:
/// - [tweetId]: Opaque identifier that correlates this payload back to the
///   originating [FeedPost.postId]. Also used as the registry key inside
///   [BackgroundEngine].
/// - [targetChunklistUrl]: The local proxy URL (`http://127.0.0.1:<port>/…`)
///   pointing to the rewritten `.m3u8` chunklist file.
/// - [firstSegmentUrl]: Pre-warmed first `.ts` segment URL — passed to the
///   player so the initial seek is instant.
/// - [manifestContentBase64]: Base64-encoded raw HLS manifest. Stored so the
///   proxy can re-serve it without a second network round-trip.
/// - [thumbnailUrl]: Remote thumbnail URL shown while the player is buffering.
class VideoPayload {
  /// The tweet / post identifier that owns this payload.
  final String tweetId;

  /// Local proxy chunklist URL, e.g. `http://127.0.0.1:4040/hls/<id>/index.m3u8`.
  final String targetChunklistUrl;

  /// URL of the first `.ts` segment — pre-downloaded to make the first frame
  /// appear without stalling.
  final String firstSegmentUrl;

  /// Base64-encoded raw manifest content so the proxy can re-serve it in-process.
  final String manifestContentBase64;

  /// Remote thumbnail URL displayed while the player initialises or buffers.
  final String thumbnailUrl;

  /// Intrinsic width-to-height ratio of the video (e.g. 16 / 9 = 1.778).
  ///
  /// Locks the card container to the video's natural dimensions so the
  /// thumbnail and video frame occupy identical pixel space — preventing the
  /// layout jump that occurs when aspect ratios differ. Defaults to 16:9 when
  /// the source does not specify dimensions.
  final double aspectRatio;

  const VideoPayload({
    required this.tweetId,
    required this.targetChunklistUrl,
    required this.firstSegmentUrl,
    required this.manifestContentBase64,
    required this.thumbnailUrl,
    this.aspectRatio = 16 / 9,
  });
}
