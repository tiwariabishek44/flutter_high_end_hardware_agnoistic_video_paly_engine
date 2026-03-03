import 'dart:async';

/// A one-shot readiness gate that signals when the proxy isolate's HTTP server
/// has successfully bound to a port and is ready to serve HLS requests.
///
/// Any code that needs a valid proxy URL (e.g. [VideoPoolManager.assign])
/// must await [ready] before opening a [Media] URL. Once [markReady] is
/// called the future resolves immediately for all current and future callers.
///
/// Usage:
/// ```dart
/// await ProxyReadinessGate.instance.ready;
/// player.open(Media(proxyUrl));
/// ```
///
/// The gate is never reset after it fires — proxy restarts complete the same
/// underlying [Completer] so callers that already awaited it are not blocked
/// again. [BackgroundEngine] creates a fresh gate instance on each restart.
class ProxyReadinessGate {
  static final ProxyReadinessGate instance = ProxyReadinessGate._();
  ProxyReadinessGate._();

  final Completer<void> _completer = Completer<void>();

  /// Completes when the proxy HTTP server is listening and ready.
  Future<void> get ready => _completer.future;

  /// `true` once [markReady] has been called.
  bool get isReady => _completer.isCompleted;

  /// Marks the gate as open. Calling this more than once is a no-op.
  void markReady() {
    if (!_completer.isCompleted) _completer.complete();
  }
}
