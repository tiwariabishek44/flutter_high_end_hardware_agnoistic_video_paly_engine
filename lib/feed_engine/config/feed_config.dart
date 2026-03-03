/// Feed window constants controlling how many posts are kept in memory and
/// how far ahead the engine pages new content.
///
/// The sliding window prevents the feed from allocating all 400 post widgets
/// at once. Instead it maintains at most [windowSize] live posts, loading and
/// releasing pages as the user scrolls forward or backward.
///
/// Tuning guide:
/// - [windowSize]: Larger = less jank on rapid flings but higher RAM usage.
///   Recommended range: 40–80 on mid-range devices.
/// - [loadAheadThreshold]: How many posts from the window edge before the
///   engine starts loading the next page. Lower = less stalling but more
///   frequent micro-loads.
/// - [totalPostCount]: Total virtual feed length. Increase for infinite-scroll
///   once backed by a real API.
class FeedConfig {
  /// Maximum number of [FeedPost] objects kept in the live window at one time.
  static const int windowSize = 50;

  /// Distance from the window edge (in post count) that triggers a page load.
  static const int loadAheadThreshold = 15;

  /// Total logical post count of the feed (real API would make this dynamic).
  static const int totalPostCount = 400;
}
