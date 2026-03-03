import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/telemetry.dart';
import '../core/background_engine.dart';
import '../core/video_pool_manager.dart';
import '../config/telemetry_keys.dart';
import '../config/network_config.dart';
import 'app_lifecycle_manager.dart';
import '../scroll/card_visibility_bus.dart';

/// Monitors network connectivity and bandwidth, and propagates state changes
/// to all engine components that depend on them.
///
/// ## Connectivity probe
///
/// [startConnectivityProbe] starts a [Timer.periodic] that performs a DNS
/// lookup on `example.com` every [NetworkConfig.connectivityProbeIntervalSeconds]
/// seconds. A successful lookup calls [setOnline(true)]; a [SocketException]
/// or timeout calls [setOnline(false)].
///
/// ## Online / offline events
///
/// On **going offline** [setOnline(false)]:
/// - [VideoPoolManager.pauseCurrentForScroll] — stop active playback immediately.
///
/// On **coming back online** [setOnline(true)]:
/// - [AppLifecycleManager.onNetworkResumed] — flush stale queue, re-evaluate
///   visibility, resume pre-warming.
/// - [BackgroundEngine.resetCircuit] — tells the proxy isolate to close its
///   circuit breaker so segment fetches are attempted immediately.
///
/// ## Bandwidth gate
///
/// [updateBandwidth] is called by [BackgroundEngine] whenever the isolate
/// reports a [TELEMETRY_DL_BW] event. If the measured bandwidth is below
/// [NetworkConfig.minPrewarmKbps] the telemetry dashboard is updated to warn
/// that pre-warming is suspended. [isBandwidthSufficient] is checked by
/// [BackgroundEngine.prewarmVideo] before issuing any pre-warm commands.
class NetworkMonitor {
  static final NetworkMonitor instance = NetworkMonitor._();
  NetworkMonitor._();

  bool _isOnline = true;

  /// `true` when the last connectivity probe succeeded.
  bool get isOnline => _isOnline;

  double _lastKbps = 0.0;

  /// `true` when the measured bandwidth meets the minimum pre-warm threshold,
  /// or when no bandwidth measurement has been taken yet (default-open).
  bool get isBandwidthSufficient =>
      _lastKbps >= NetworkConfig.minPrewarmKbps || _lastKbps == 0.0;

  Timer? _connectivityTimer;

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Records the latest measured bandwidth and warns the dashboard if it falls
  /// below [NetworkConfig.minPrewarmKbps].
  void updateBandwidth(double kbps) {
    _lastKbps = kbps;
    if (!isBandwidthSufficient) {
      Telemetry.instance.log(
        'NETWORK',
        '⚠️ Low bandwidth ${kbps.toStringAsFixed(0)} kbps — prewarming suspended',
      );
      Telemetry.instance.set(TelemetryKeys.networkState, '🐢 LOW BW');
    }
  }

  /// Applies an online/offline state change and drives engine reactions.
  ///
  /// Calling [setOnline] with the current state is a no-op.
  void setOnline(bool online) {
    if (_isOnline == online) return;
    _isOnline = online;

    Telemetry.instance.set(
      TelemetryKeys.networkState,
      online ? '✅ ONLINE' : '❌ OFFLINE',
    );
    Telemetry.instance
        .log('NETWORK', online ? '✅ Back online' : '❌ Went offline');

    if (online) {
      AppLifecycleManager.instance.onNetworkResumed();
      // Close the isolate circuit breaker immediately — no need to wait for
      // the next cooldown period to expire.
      BackgroundEngine.instance.resetCircuit();
    } else {
      VideoPoolManager.instance.pauseCurrentForScroll();
    }
  }

  /// Starts the periodic DNS probe. Call this from [FeedScreen.initState].
  void startConnectivityProbe() {
    _connectivityTimer?.cancel();
    _connectivityTimer = Timer.periodic(
      Duration(seconds: NetworkConfig.connectivityProbeIntervalSeconds),
      (_) async {
        try {
          final results = await InternetAddress.lookup('example.com').timeout(
            Duration(seconds: NetworkConfig.probeTimeoutSeconds),
          );
          if (results.isNotEmpty && results.first.rawAddress.isNotEmpty) {
            setOnline(true);
          }
        } on SocketException {
          setOnline(false);
        } catch (_) {
          // Timeout or other error — treat as offline.
          setOnline(false);
        }
      },
    );
  }

  /// Stops the probe timer. Call this from [FeedScreen.dispose].
  void stopConnectivityProbe() {
    _connectivityTimer?.cancel();
    _connectivityTimer = null;
  }
}
