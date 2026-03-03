/// Scroll-velocity thresholds that govern when the engine pauses playback,
/// defers player assignment, and blocks LRU eviction.
///
/// These two values are the primary tuning knobs for the play-on-scroll UX:
/// - Raising [flingVelocityThreshold] makes the engine more tolerant of fast
///   scrolls before pausing — useful on devices with snappy touch hardware.
/// - Lowering [settleCooldownMs] makes the engine resume playback sooner after
///   the finger lifts — good for feeds where posts are taller than the screen.
class ScrollConfig {
  /// Velocity in px/s above which a scroll is classified as a fling.
  ///
  /// When velocity exceeds this value:
  ///   - [ScrollBus.isScrolling] → true  (pipeline pauses)
  ///   - [VideoPoolManager.assign] is deferred
  ///   - LRU eviction is blocked entirely
  final double flingVelocityThreshold;

  /// Minimum time in ms that must pass between consecutive settle events.
  ///
  /// Prevents rapid settle/unsettle oscillation when velocity hovers near
  /// the fling threshold.
  final int settleCooldownMs;

  const ScrollConfig({
    // 600 px/s is a deliberate, tested threshold: slow drags and micro-adjusts
    // (< 600 px/s) no longer interrupt playback, while true flings (600+ px/s)
    // are still caught and deferred. Matches typical "browse while watching"
    // gestures observed during low-end device testing.
    this.flingVelocityThreshold = 600.0,
    this.settleCooldownMs = 200,
  });
}
