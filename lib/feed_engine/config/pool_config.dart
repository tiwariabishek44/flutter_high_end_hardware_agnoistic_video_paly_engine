/// Player pool configuration — governs how many [media_kit] players are
/// allocated and how assignment/release is debounced.
///
/// The pool is uniformly sized at 2 players across all device tiers.
/// Testing showed that 2 players delivers the buttery hand-off feel while
/// keeping native memory at 150–200 MB — a 30–60 MB saving vs. pool-of-3.
/// To restore tiered sizing, update [DeviceRamTier.resolvePoolSize]. The
/// constants below tune the responsiveness vs. churn trade-off.
///
/// Tuning guide:
/// - [assignDebounceMs]: Prevents the pool from thrashing during rapid flings.
///   Increase if you see excessive player teardowns on mid-range hardware.
/// - [hardwareBreathMs]: Android ImageReader needs a short pause after a
///   [VideoController] is released before a new one can target the same
///   surface. Reducing this below ~60 ms may cause black frames.
/// - [browsingDistanceWeight] / [settledDistanceWeight]: Used by the greedy
///   distance scorer in [VideoPoolManager]. A higher settled weight biases
///   the pool toward keeping the frontmost visible player alive.
class PoolConfig {
  /// Debounce duration (ms) for player assignment requests while scrolling.
  static const int assignDebounceMs = 120;

  /// Minimum pause (ms) between releasing a [VideoController] and reusing the
  /// same [Player] for a new surface — mitigates Android ImageReader teardown.
  static const int hardwareBreathMs = 80;

  /// Distance cost multiplier applied when the user is actively browsing/flinging.
  static const double browsingDistanceWeight = 5.0;

  /// Distance cost multiplier applied when the feed has settled (no fling).
  static const double settledDistanceWeight = 10.0;
}
