/// Lifecycle and watchdog constants used by [AppLifecycleManager] and the
/// [BackgroundEngine] heartbeat monitor.
///
/// The heartbeat loop fires every [heartbeatIntervalSeconds] and increments a
/// counter in [BackgroundEngine]. If the engine misses more than
/// [maxMissedPings] consecutive heartbeats the watchdog restarts it. This
/// guards against the isolate silently dying after background termination by
/// the OS.
///
/// [tokenRotationHours] controls how often [AppLifecycleManager] cycles the
/// auth token used for manifest URLs. This should be shorter than the server's
/// token TTL to avoid expired-URL errors mid-play.
///
/// Tuning guide:
/// - Lower [heartbeatIntervalSeconds] for faster crash detection at the cost
///   of slightly more IPC activity.
/// - [maxRestarts] is a circuit-breaker for the watchdog itself: if the engine
///   crashes repeatedly the watchdog backs off rather than looping forever.
class LifecycleConfig {
  /// How often (seconds) [AppLifecycleManager] sends a heartbeat ping to
  /// [BackgroundEngine].
  static const int heartbeatIntervalSeconds = 5;

  /// Number of consecutive missed heartbeats before the watchdog restarts the
  /// [BackgroundEngine] isolate.
  static const int maxMissedPings = 2;

  /// Maximum automatic restart attempts before the watchdog gives up and
  /// surfaces an error to the UI.
  static const int maxRestarts = 5;

  /// How often (hours) the auth token is rotated by [AppLifecycleManager].
  static const int tokenRotationHours = 24;
}
