/// Network health constants used by [NetworkMonitor] and the proxy isolate's
/// circuit-breaker.
///
/// The circuit-breaker pattern prevents the engine from hammering a remote
/// that is down: after [circuitOpenThreshold] consecutive errors the isolate
/// stops attempting fetches for [circuitCooldownSeconds], then half-opens to
/// probe recovery.
///
/// Tuning guide:
/// - [minPrewarmKbps]: Below this bandwidth the scout skips speculative
///   pre-warms to avoid starving the active player.
/// - [connectivityProbeIntervalSeconds]: How often [NetworkMonitor] pings to
///   detect recovery. Lower = faster recovery detection, higher = less wakeup.
/// - [probeTimeoutSeconds]: Socket connect timeout used for the probe.
///   Keep well below [connectivityProbeIntervalSeconds].
class NetworkConfig {
  /// Minimum bandwidth (kbps) required before the scout issues pre-warm URLs.
  static const double minPrewarmKbps = 500.0;

  /// Interval (seconds) between connectivity probe attempts.
  static const int connectivityProbeIntervalSeconds = 5;

  /// Socket connect timeout (seconds) for each connectivity probe.
  static const int probeTimeoutSeconds = 3;

  /// Number of consecutive segment-fetch errors that trip the circuit breaker.
  static const int circuitOpenThreshold = 3;

  /// Time (seconds) the circuit stays open before the isolate attempts an HLS
  /// request again (half-open probe).
  static const int circuitCooldownSeconds = 10;
}
