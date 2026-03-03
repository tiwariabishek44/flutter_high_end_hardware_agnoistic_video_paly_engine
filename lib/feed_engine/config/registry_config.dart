/// Registry bounds that govern how many [VideoPayload] entries the
/// [BackgroundEngine] keeps in memory and how long stale entries survive
/// before the cleanup sweep removes them.
///
/// The registry maps `postId → VideoPayload` and is the single source of
/// truth for which URLs and metadata the UI may use. Each registered entry
/// references an on-disk HLS directory; cleanup removes both the map entry
/// and the corresponding files on disk.
///
/// Tuning guide:
/// - [registryMaxSize]: Should be comfortably larger than [FeedConfig.windowSize]
///   so that entries scrolled just outside the window are not evicted before
///   the user scrolls back. Typical safety margin: 2× window size.
/// - [cleanupGraceSeconds]: Entries accessed within this window are NOT evicted
///   even when the registry exceeds [registryMaxSize]. Prevents evicting posts
///   the user just paused on.
class RegistryConfig {
  /// Maximum number of entries the [BackgroundEngine] registry may hold before
  /// the LRU sweep starts evicting the least-recently-used entries.
  static const int registryMaxSize = 500;

  /// Seconds since last access before an entry is considered stale and eligible
  /// for eviction during a registry cleanup sweep.
  static const int cleanupGraceSeconds = 30;
}
