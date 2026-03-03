/// Local disk-cache budget shared by [DiskJanitor] and the proxy isolate's
/// runtime cap enforcement.
///
/// The proxy accumulates HLS segments on disk as it pre-warms clips.
/// [maxCacheBytes] is the hard ceiling; both the isolate (runtime) and the
/// [DiskJanitor] (startup sweep) enforce this limit independently so that
/// stale segments from a previous session are not counted against the next.
///
/// Tuning guide:
/// - 150 MB is conservative for mid-range devices with ≥8 GB storage.
///   Raise to 256 MB on flagship devices or lower to 80 MB on budget hardware.
/// - The isolate enforces the cap after every segment write (runtime path).
///   [DiskJanitor] purges the oldest files on cold start (cold path).
class CacheConfig {
  /// Maximum total bytes that HLS segment files may occupy on disk.
  ///
  /// Expressed as a literal arithmetic expression for clarity:
  /// `150 * 1024 * 1024` = 157,286,400 bytes (150 MiB).
  static const int maxCacheBytes = 150 * 1024 * 1024;
}
