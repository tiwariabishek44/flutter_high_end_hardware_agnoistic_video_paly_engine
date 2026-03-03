import 'dart:developer' as dev;

import 'package:flutter/widgets.dart';

import '../config/telemetry_keys.dart';

/// Live telemetry sink for the feed engine.
///
/// All engine components write metrics through this singleton. The UI reads
/// from [stats] via a [ValueListenableBuilder] — no direct coupling to any
/// specific widget is required.
///
/// ## Deferred-flush pattern
///
/// Flutter forbids calling `setState()` (and by extension
/// [ValueNotifier.value]=) while a build is in progress. To avoid this,
/// [Telemetry] never writes to [stats] synchronously. Instead every [set]
/// call accumulates the key-value pair in [_pendingUpdates] and schedules a
/// single [addPostFrameCallback]. When the callback fires all pending updates
/// are merged into one new map and assigned to [stats] in one atomic notify.
///
/// This means the dashboard receives at most one update per frame regardless
/// of how many individual [set] / [_increment] calls happen during a frame —
/// dramatically reducing unnecessary rebuilds.
///
/// ## Burst-safe increment
///
/// [_increment] reads from [_pendingUpdates] first so that multiple increments
/// within the same frame accumulate correctly. Without this, the second call
/// in a burst would overwrite the first because [stats.value] had not yet been
/// updated (the flush hadn't fired yet).
class Telemetry {
  static final Telemetry instance = Telemetry._();
  Telemetry._();

  /// Live key→value map. Listen to this in the UI via [ValueListenableBuilder].
  final ValueNotifier<Map<String, String>> stats = ValueNotifier({});

  // Deferred-flush state — see class doc.
  bool _pendingFlush = false;
  final Map<String, String> _pendingUpdates = {};

  /// Initialises all keys to safe default values.
  ///
  /// Must be called from `main()` **before** [runApp] so the telemetry
  /// dashboard never displays raw `null` strings on first render.
  void init() {
    stats.value = {
      TelemetryKeys.proxyStatus: 'STARTING',
      TelemetryKeys.proxyReadyMs: '-',
      TelemetryKeys.ramMb: '0',
      TelemetryKeys.poolSlots: '[]',
      TelemetryKeys.poolSize: '? players',
      TelemetryKeys.diskFiles: '0',
      TelemetryKeys.diskSizeMb: '0.00',
      TelemetryKeys.activeDownloads: '0',
      TelemetryKeys.bandwidthKbps: '0',
      TelemetryKeys.lastTtff: '-',
      TelemetryKeys.lastManifestMs: '-',
      TelemetryKeys.lastSegmentMs: '-',
      TelemetryKeys.diskHits: '0',
      TelemetryKeys.networkHits: '0',
      TelemetryKeys.bufferingEvents: '0',
      TelemetryKeys.errorEvents: '0',
      TelemetryKeys.scrollVelocity: '0',
      TelemetryKeys.scrollState: 'SETTLED',
      TelemetryKeys.scrollDeferred: '0',
      TelemetryKeys.crossfadeMs: '-',
      TelemetryKeys.pipelineProgress: '0%',
      TelemetryKeys.pipelineStatus: 'IDLE',
      TelemetryKeys.currentDiskId: '-',
      TelemetryKeys.isolateHealth: '✅ ALIVE',
      TelemetryKeys.isolateRestarts: '0',
      TelemetryKeys.manifestQueueDepth: '0',
      TelemetryKeys.registrySize: '0/500',
      TelemetryKeys.feedWindowSize: '0–0 (0 live)',
      TelemetryKeys.networkState: '✅ ONLINE',
      TelemetryKeys.appState: '▶️ FOREGROUND',
      TelemetryKeys.networkErrors: '0',
      TelemetryKeys.engineErrors: '0',
    };
  }

  /// Queues [key]=[value] to be flushed on the next post-frame callback.
  ///
  /// Multiple [set] calls within the same frame are batched and broadcast as
  /// a single [stats] notification.
  void set(String key, String value) {
    _pendingUpdates[key] = value;
    if (_pendingFlush)
      return; // Already scheduled — this update will be batched.
    _pendingFlush = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pendingUpdates.isEmpty) {
        _pendingFlush = false;
        return;
      }
      // Merge all pending updates into one map → single ValueNotifier notify.
      final newStats = Map<String, String>.from(stats.value)
        ..addAll(_pendingUpdates);
      _pendingUpdates.clear();
      _pendingFlush = false;
      stats.value = newStats;
    });
  }

  /// Logs [message] with [tag] to the Dart developer console.
  ///
  /// Visible in `flutter logs` and the VS Code / Android Studio debug console.
  /// Does not go to [stats] — use [set] for dashboard-visible metrics.
  void log(String tag, String message) => dev.log('[$tag] $message');

  /// Updates the named pipeline progress indicator.
  ///
  /// Writes [status] and [progress]% to the dashboard and records [id] as the
  /// currently active pipeline subject.
  void updatePipeline(String id, String status, int progress) {
    set(TelemetryKeys.pipelineStatus, status);
    set(TelemetryKeys.pipelineProgress, '$progress%');
    set(TelemetryKeys.currentDiskId, id.length > 8 ? id.substring(0, 8) : id);
  }

  // ── Burst-safe counter increment ─────────────────────────────────────────
  //
  // Reads the in-flight pending value first so that multiple increments within
  // the same frame accumulate rather than overwriting each other.

  void _increment(String key) {
    final current = int.tryParse(
          _pendingUpdates[key] ?? stats.value[key] ?? '0',
        ) ??
        0;
    set(key, (current + 1).toString());
  }

  /// Records a segment cache hit from local disk storage.
  void incrementDiskHit() => _increment(TelemetryKeys.diskHits);

  /// Records a segment fetched from the remote CDN.
  void incrementNetworkHit() => _increment(TelemetryKeys.networkHits);

  /// Records a player-buffering event (stall visible to the user).
  void incrementBuffering() => _increment(TelemetryKeys.bufferingEvents);

  /// Records a generic engine error (non-network).
  void incrementError() => _increment(TelemetryKeys.errorEvents);

  /// Records a network-layer error (segment / manifest fetch failure).
  void incrementNetworkError() => _increment(TelemetryKeys.networkErrors);

  /// Records an engine-layer error (isolate crash, pool fault, etc.).
  void incrementEngineError() => _increment(TelemetryKeys.engineErrors);

  /// Records a deferred scroll assignment (pool blocked during fling).
  void incrementScrollDeferred() => _increment(TelemetryKeys.scrollDeferred);

  /// Computes and records bandwidth in kbps from raw byte / duration data.
  ///
  /// [bytes] — number of bytes transferred.
  /// [durationMs] — elapsed time in milliseconds for that transfer.
  void recordBandwidth(int bytes, int durationMs) {
    if (durationMs <= 0) return;
    final kbps = (bytes * 8 / 1024) / (durationMs / 1000);
    set(TelemetryKeys.bandwidthKbps, kbps.toStringAsFixed(0));
  }
}
