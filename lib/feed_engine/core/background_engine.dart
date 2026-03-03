import 'dart:async';
import 'dart:io' as io;
import 'dart:isolate';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

import 'proxy_isolate.dart';
import 'proxy_readiness_gate.dart';
import 'telemetry.dart';
import '../config/telemetry_keys.dart';
import '../config/registry_config.dart';
import '../config/lifecycle_config.dart';
import '../models/video_payload.dart';

/// Manages the lifecycle of the background proxy isolate and maintains the
/// video registry on the UI-thread side.
///
/// ## Responsibilities
///
/// - **Isolate spawn / restart**: [start] spawns [proxyIsolateEntryPoint] in a
///   dedicated [Isolate]. A watchdog timer detects heartbeat failures and
///   automatically restarts the isolate with exponential back-off.
/// - **Registry**: [registerVideo] keeps a [_registryBackup] of every
///   [VideoPayload] so that a post-restart [_reRegisterAllVideos] call can
///   replay registrations without hitting the network again.
/// - **Token rotation**: [rotateSessionToken] mints a new session token and
///   forwards it to the isolate. All URL tokens are invalidated immediately.
/// - **Pipeline control**: [suspendPrewarming] / [resumePrewarming] gate
///   speculative pre-warms during background / low-bandwidth conditions.
///
/// ## Watchdog
///
/// The heartbeat fires every [LifecycleConfig.heartbeatIntervalSeconds].
/// If [LifecycleConfig.maxMissedPings] consecutive PONGs are not received the
/// watchdog kills and respawns the isolate. After [LifecycleConfig.maxRestarts]
/// failures the watchdog gives up and updates the telemetry dashboard.
class BackgroundEngine {
  static final BackgroundEngine instance = BackgroundEngine._();
  BackgroundEngine._();

  SendPort? _isolateSendPort;
  ReceivePort? _uiReceivePort;
  Isolate? _activeIsolate;

  bool _prewarmingSuspended = false;
  bool _isRestarting = false;
  int _restartCount = 0;

  Timer? _heartbeatTimer;
  int _missedPings = 0;

  Completer<void> _proxyReadyCompleter = Completer<void>();

  /// Completes when the proxy HTTP server is listening for the first time.
  Future<void> get ready => _proxyReadyCompleter.future;

  String? _secureSessionToken;
  int? _activeProxyPort;

  /// In-memory copy of every registered [VideoPayload], keyed by tweet ID.
  /// Used to replay registrations after a watchdog restart.
  final Map<String, Map<String, String>> _registryBackup = {};

  final Map<String, DateTime> _registryAccessTime = {};
  final Map<String, Timer> _cleanupTimers = {};

  int get restartCount => _restartCount;
  int get missedPings => _missedPings;

  // ── Public API ────────────────────────────────────────────────────────────

  /// Returns the local proxy playlist URL for [tweetId].
  ///
  /// The caller must have [ProxyReadinessGate.isReady] == `true` before
  /// passing this URL to a media player.
  String getProxyUrl(String tweetId) {
    return 'http://localhost:$_activeProxyPort/$_secureSessionToken/$tweetId/playlist.m3u8';
  }

  /// Spawns the proxy isolate and starts the heartbeat watchdog.
  Future<void> start() async {
    Telemetry.instance.set(TelemetryKeys.proxyStatus, 'SPAWNING CORE...');
    await _spawnIsolate();
  }

  /// Registers [payload] so the proxy can serve its manifest and segments.
  ///
  /// The registration is backed up locally so it can be replayed after a
  /// watchdog restart. The registry cap ([RegistryConfig.registryMaxSize]) is
  /// enforced after every new entry.
  void registerVideo(VideoPayload payload) {
    _registryBackup[payload.tweetId] = {
      'url': payload.targetChunklistUrl,
      'firstUrl': payload.firstSegmentUrl,
      'base64': payload.manifestContentBase64,
    };
    _registryAccessTime[payload.tweetId] = DateTime.now();

    _isolateSendPort?.send({
      'cmd': 'REGISTER',
      'id': payload.tweetId,
      'url': payload.targetChunklistUrl,
      'firstUrl': payload.firstSegmentUrl,
      'base64': payload.manifestContentBase64,
    });

    _enforceRegistryCap();
    _reportRegistrySize();
  }

  /// Triggers speculative pre-warming of the first segment for [tweetId].
  ///
  /// Silently ignored if prewarming is suspended or bandwidth is insufficient.
  void prewarmVideo(String tweetId) {
    if (_prewarmingSuspended) return;
    _isolateSendPort?.send({'cmd': 'PREWARM', 'id': tweetId});
  }

  /// Informs the isolate which IDs are in the active feed window so that
  /// out-of-window segments can be purged from disk.
  ///
  /// Also refreshes access timestamps for all [activeIds] to prevent them
  /// from being evicted by the registry cap.
  void updateWindow(List<String> activeIds) {
    for (final id in activeIds) {
      if (_registryAccessTime.containsKey(id)) {
        _registryAccessTime[id] = DateTime.now();
      }
    }
    _isolateSendPort?.send({'cmd': 'UPDATE_WINDOW', 'activeIds': activeIds});
  }

  /// Tells the isolate which video is currently playing so manifest requests
  /// for that ID are dequeued first.
  void notifyPlayingId(String? tweetId) {
    _isolateSendPort?.send({'cmd': 'SET_PLAYING_ID', 'id': tweetId});
  }

  /// Resets the isolate's circuit breaker immediately.
  ///
  /// Called by [NetworkMonitor] when connectivity is restored. The isolate
  /// will attempt network requests again on the very next segment fetch.
  void resetCircuit() {
    _isolateSendPort?.send({'cmd': 'CIRCUIT_RESET'});
  }

  /// Rotates the HLS session token without killing the isolate.
  ///
  /// All existing proxy URLs become stale after this call. The UI layer must
  /// rebuild player URLs by calling [getProxyUrl] again.
  void rotateSessionToken() {
    final random = Random.secure();
    _secureSessionToken = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    _isolateSendPort?.send({
      'cmd': 'ROTATE_TOKEN',
      'token': _secureSessionToken,
    });
    Telemetry.instance.log('ENGINE', '🔑 Token rotated');
  }

  /// Halts speculative pre-warms (e.g. while the app is backgrounded or
  /// the connection is too slow).
  void suspendPrewarming() {
    _prewarmingSuspended = true;
    Telemetry.instance.log('ENGINE', '⏸ Prewarming suspended');
  }

  /// Resumes speculative pre-warms after a [suspendPrewarming] call.
  void resumePrewarming() {
    _prewarmingSuspended = false;
    Telemetry.instance.log('ENGINE', '▶️ Prewarming resumed');
  }

  /// Schedules a delayed registry cleanup for [tweetId].
  ///
  /// The cleanup fires after [RegistryConfig.cleanupGraceSeconds]. If the ID
  /// has been re-accessed within the grace window the cleanup is skipped,
  /// preventing the eviction of posts the user has just paused on.
  void scheduleRegistryCleanup(String tweetId) {
    _cleanupTimers[tweetId]?.cancel();
    _cleanupTimers[tweetId] = Timer(
      Duration(seconds: RegistryConfig.cleanupGraceSeconds),
      () {
        final lastAccess = _registryAccessTime[tweetId];
        final recentlyAccessed = lastAccess != null &&
            DateTime.now().difference(lastAccess).inSeconds <
                RegistryConfig.cleanupGraceSeconds;

        if (!recentlyAccessed) {
          _registryBackup.remove(tweetId);
          _registryAccessTime.remove(tweetId);
          _cleanupTimers.remove(tweetId);
          _isolateSendPort?.send({'cmd': 'UNREGISTER', 'id': tweetId});
          Telemetry.instance.log('REGISTRY', '🗑️ Purged: $tweetId');
          _reportRegistrySize();
        } else {
          _cleanupTimers.remove(tweetId);
          Telemetry.instance.log('REGISTRY', '♻️ Grace skipped: $tweetId');
        }
      },
    );
  }

  // ── Private ───────────────────────────────────────────────────────────────

  Future<void> _spawnIsolate() async {
    if (_proxyReadyCompleter.isCompleted) {
      _proxyReadyCompleter = Completer<void>();
    }

    final random = Random.secure();
    _secureSessionToken = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();

    _uiReceivePort?.close();
    _uiReceivePort = ReceivePort();
    _uiReceivePort!.listen(_handleIsolateMessage);

    _activeIsolate = await Isolate.spawn(
      proxyIsolateEntryPoint,
      _uiReceivePort!.sendPort,
      debugName: 'VideoProxyIsolate_$_restartCount',
    );

    Telemetry.instance.log(
      'ENGINE',
      '🚀 Isolate spawned (restart #$_restartCount)',
    );
  }

  void _handleIsolateMessage(dynamic message) {
    if (message is! Map) return;
    final event = message['event'] as String;

    switch (event) {
      case 'HANDSHAKE':
        _isolateSendPort = message['sendPort'] as SendPort;
        _bootIsolateProxy();
        _startHeartbeat();
        break;

      case 'PONG':
        _missedPings = 0;
        Telemetry.instance.set(TelemetryKeys.isolateHealth, '✅ ALIVE');
        break;

      case 'PROXY_DEAD':
        Telemetry.instance
            .log('WATCHDOG', '💀 Proxy dead: ${message['reason']}');
        _triggerWatchdogRestart('PROXY_DEAD: ${message['reason']}');
        break;

      case 'PROXY_STARTED':
        _activeProxyPort = message['port'] as int;
        _isRestarting = false;
        Telemetry.instance.set(
          TelemetryKeys.proxyStatus,
          'ALIVE (Port: $_activeProxyPort)',
        );
        if (!_proxyReadyCompleter.isCompleted) {
          _proxyReadyCompleter.complete();
        }
        ProxyReadinessGate.instance.markReady();
        if (_restartCount > 0) _reRegisterAllVideos();
        break;

      case 'TELEMETRY_MANIFEST':
        Telemetry.instance
            .set(TelemetryKeys.lastManifestMs, '${message['ms']}ms');
        break;

      case 'TELEMETRY_MANIFEST_DROPPED':
        Telemetry.instance.log('QUEUE', '🗑️ Dropped: ${message['id']}');
        break;

      case 'TELEMETRY_SEGMENT':
        final hit = message['hit'] as String;
        final ms = message['ms'] as int;
        if (hit == 'DISK') Telemetry.instance.incrementDiskHit();
        if (hit == 'NET') {
          Telemetry.instance.incrementNetworkHit();
          if (message['bytes'] != null) {
            Telemetry.instance.recordBandwidth(message['bytes'] as int, ms);
          }
        }
        Telemetry.instance.set(TelemetryKeys.lastSegmentMs, '${ms}ms($hit)');
        break;

      case 'TELEMETRY_DL_COUNT':
        Telemetry.instance
            .set(TelemetryKeys.activeDownloads, '${message['count']}');
        break;

      case 'TELEMETRY_DL_BW':
        Telemetry.instance
            .recordBandwidth(message['bytes'] as int, message['ms'] as int);
        break;

      case 'TELEMETRY_DISK_STATS':
        Telemetry.instance.set(TelemetryKeys.diskFiles, '${message['count']}');
        Telemetry.instance
            .set(TelemetryKeys.diskSizeMb, message['mb'] as String);
        break;

      case 'TELEMETRY_NETWORK_ERROR':
        Telemetry.instance.incrementNetworkError();
        Telemetry.instance.log('NET_ERR', message['msg'] as String);
        break;

      case 'TELEMETRY_ERROR':
        Telemetry.instance.incrementEngineError();
        Telemetry.instance.log('ENG_ERR', message['msg'] as String);
        break;

      case 'TELEMETRY_PIPELINE_PROGRESS':
        Telemetry.instance.updatePipeline(
          message['id'] as String,
          message['status'] as String,
          message['progress'] as int,
        );
        break;

      case 'TELEMETRY_REGISTRY_REMOVED':
        Telemetry.instance.log('REGISTRY', '✅ Dropped: ${message['id']}');
        break;

      case 'TELEMETRY_JANITOR':
        final mb = (message['freed'] as int) / 1024 / 1024;
        Telemetry.instance.log(
          'JANITOR',
          '✂️ Runtime cap: freed ${mb.toStringAsFixed(1)}MB (${message['count']} files)',
        );
        break;
    }
  }

  void _startHeartbeat() {
    _stopHeartbeat();
    _missedPings = 0;
    _heartbeatTimer = Timer.periodic(
      Duration(seconds: LifecycleConfig.heartbeatIntervalSeconds),
      (_) {
        if (_isRestarting) return;
        _isolateSendPort?.send({
          'cmd': 'PING',
          'ts': DateTime.now().millisecondsSinceEpoch,
        });
        _missedPings++;
        if (_missedPings >= LifecycleConfig.maxMissedPings) {
          Telemetry.instance.log(
            'WATCHDOG',
            '💔 Heartbeat failed — $_missedPings missed pings',
          );
          Telemetry.instance.set(
            TelemetryKeys.isolateHealth,
            '❌ DEAD ($_missedPings missed)',
          );
          _triggerWatchdogRestart('HEARTBEAT_TIMEOUT');
        }
      },
    );
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  Future<void> _triggerWatchdogRestart(String reason) async {
    if (_isRestarting) return;
    if (_restartCount >= LifecycleConfig.maxRestarts) {
      Telemetry.instance.set(TelemetryKeys.proxyStatus, '❌ MAX RESTARTS HIT');
      return;
    }
    _isRestarting = true;
    _stopHeartbeat();
    _restartCount++;
    Telemetry.instance.set(
      TelemetryKeys.proxyStatus,
      'RESTARTING... (#$_restartCount)',
    );
    Telemetry.instance.set(
      TelemetryKeys.isolateRestarts,
      '$_restartCount',
    );
    try {
      _activeIsolate?.kill(priority: Isolate.immediate);
    } catch (_) {}
    _activeIsolate = null;
    _isolateSendPort = null;

    final backoffMs = 500 * pow(2, _restartCount - 1).toInt();
    await Future.delayed(Duration(milliseconds: backoffMs));
    await _spawnIsolate();
  }

  void _reRegisterAllVideos() {
    Telemetry.instance.log(
      'ENGINE',
      '♻️ Re-registering ${_registryBackup.length} videos',
    );
    for (final entry in _registryBackup.entries) {
      _isolateSendPort?.send({
        'cmd': 'REGISTER',
        'id': entry.key,
        'url': entry.value['url']!,
        'firstUrl': entry.value['firstUrl']!,
        'base64': entry.value['base64']!,
      });
    }
  }

  Future<void> _bootIsolateProxy() async {
    final dir = await getTemporaryDirectory();
    final cacheDir = '${dir.path}/hls_v6_isolate';
    await io.Directory(cacheDir).create(recursive: true);
    _isolateSendPort?.send({
      'cmd': 'BOOT',
      'cacheDir': cacheDir,
      'token': _secureSessionToken,
    });
  }

  void _enforceRegistryCap() {
    if (_registryBackup.length <= RegistryConfig.registryMaxSize) return;

    final sorted = _registryAccessTime.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));

    final excess = _registryBackup.length - RegistryConfig.registryMaxSize;
    final toRemove = sorted.take(excess).map((e) => e.key).toList();

    for (final id in toRemove) {
      _cleanupTimers[id]?.cancel();
      _registryBackup.remove(id);
      _registryAccessTime.remove(id);
      _cleanupTimers.remove(id);
      _isolateSendPort?.send({'cmd': 'UNREGISTER', 'id': id});
    }

    Telemetry.instance.log(
      'REGISTRY',
      '✂️ Cap enforced — removed $excess entries',
    );
  }

  void _reportRegistrySize() {
    Telemetry.instance.set(
      TelemetryKeys.registrySize,
      '${_registryBackup.length}/${RegistryConfig.registryMaxSize}',
    );
  }
}
