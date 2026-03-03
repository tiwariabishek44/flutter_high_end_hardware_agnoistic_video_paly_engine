import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dio/dio.dart' hide Response;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../models/manifest_request.dart';
import '../config/cache_config.dart';
import '../config/network_config.dart';

/// The proxy isolate entry point — must be a **top-level function**.
///
/// Dart's [Isolate.spawn] requires the entry point to be a top-level or static
/// function so the Dart VM can safely pass a code reference across the isolate
/// boundary. Classes, closures, and instance methods are not allowed here.
///
/// ## Lifecycle
///
/// 1. The isolate sends a `HANDSHAKE` message back to the UI thread
///    immediately, carrying its own [SendPort].
/// 2. The UI thread responds with a `BOOT` command containing the cache
///    directory path and the initial session token.
/// 3. A [shelf] HTTP server is spun up on `localhost:0` (OS-assigned port).
/// 4. The isolate sends `PROXY_STARTED` with the actual port number.
/// 5. From here the isolate processes HLS manifest / segment requests and
///    heartbeat pings in a single-threaded async loop.
///
/// ## Command protocol (UI → Isolate)
///
/// | cmd            | required fields              | description                            |
/// |----------------|------------------------------|----------------------------------------|
/// | `BOOT`         | cacheDir, token              | Start the shelf server                 |
/// | `PING`         | ts                           | Heartbeat — isolate replies with PONG  |
/// | `REGISTER`     | id, url, firstUrl, base64    | Register a video for serving           |
/// | `PREWARM`      | id                           | Download first segment to disk cache   |
/// | `UPDATE_WINDOW`| activeIds                    | Purge segments not in the active window|
/// | `UNREGISTER`   | id                           | Remove a single entry from localRegistry|
/// | `CIRCUIT_RESET`| —                            | Close the circuit breaker immediately  |
/// | `SET_PLAYING_ID`| id                          | Prioritise this ID's manifest requests |
/// | `ROTATE_TOKEN` | token                        | Swap session token, invalidate caches  |
///
/// ## Event protocol (Isolate → UI)
///
/// | event                     | description                                        |
/// |---------------------------|----------------------------------------------------|
/// | `HANDSHAKE`               | Carries the isolate's SendPort                     |
/// | `PROXY_STARTED`           | Server bound — carries the port number             |
/// | `PROXY_DEAD`              | Shelf server failed to bind — watchdog should restart |
/// | `PONG`                    | Heartbeat reply                                    |
/// | `TELEMETRY_*`             | Various metric events forwarded to [Telemetry]     |
/// | `TELEMETRY_REGISTRY_REMOVED` | Confirmed UNREGISTER                            |
/// | `TOKEN_ROTATED`           | Confirmed token swap                               |
Future<void> proxyIsolateEntryPoint(SendPort uiSendPort) async {
  final isolateReceivePort = ReceivePort();
  uiSendPort.send({
    'event': 'HANDSHAKE',
    'sendPort': isolateReceivePort.sendPort,
  });

  // ── Isolate-local state (no Isolate.current.kill risk from UI here) ──────
  final Map<String, dynamic> localRegistry = {};
  String? cacheDir;
  String? sessionToken;
  int? proxyPort;
  final Set<String> currentlyDownloading = {};

  // Priority request queue — playing manifests go ahead of pre-warms.
  final List<ManifestRequest> _manifestQueue = [];
  bool _isProcessingQueue = false;
  String? _currentlyPlayingId;

  // ── Circuit breaker — stops hammering a dead remote ──────────────────────
  bool _circuitOpen = false;
  int _consecutiveErrors = 0;
  DateTime? _circuitOpenedAt;

  final Dio dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );

  // ── Helpers ───────────────────────────────────────────────────────────────

  /// Decodes the base64-encoded HLS manifest to a UTF-8 string.
  ///
  /// Padding characters are normalised before decoding to handle manifests
  /// that were encoded with non-standard base64 variants.
  String hydrate(String base64) {
    try {
      String clean = base64.replaceAll(RegExp(r'[^A-Za-z0-9+/=]'), '');
      while (clean.length % 4 != 0) clean += '=';
      return utf8.decode(base64Decode(clean));
    } catch (_) {
      return '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:4\n#EXT-X-ENDLIST';
    }
  }

  /// Sends current disk-cache file count and total size to the UI thread.
  void sendDiskStats() {
    if (cacheDir == null) return;
    final dir = Directory(cacheDir!);
    if (!dir.existsSync()) return;
    int totalBytes = 0;
    int count = 0;
    for (final f in dir.listSync()) {
      if (f is File && !f.path.endsWith('.tmp')) {
        totalBytes += f.lengthSync();
        count++;
      }
    }
    uiSendPort.send({
      'event': 'TELEMETRY_DISK_STATS',
      'count': count,
      'mb': (totalBytes / 1024 / 1024).toStringAsFixed(2),
    });
  }

  /// Deletes oldest `.ts` files when total cache size exceeds [CacheConfig.maxCacheBytes].
  ///
  /// Yields to the event loop every 5 deletions so long purges do not block
  /// segment serving.
  Future<void> _enforceRuntimeCap() async {
    if (cacheDir == null) return;
    final dir = Directory(cacheDir!);
    if (!dir.existsSync()) return;

    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.ts'))
        .toList();

    int total = 0;
    for (final f in files) {
      try {
        total += f.lengthSync();
      } catch (_) {}
    }

    if (total <= CacheConfig.maxCacheBytes) return;

    // Sort oldest-modified first — these are least likely to be needed.
    files.sort((a, b) {
      try {
        return a.lastModifiedSync().compareTo(b.lastModifiedSync());
      } catch (_) {
        return 0;
      }
    });

    int freed = 0;
    int count = 0;
    for (final f in files) {
      if (total - freed <= CacheConfig.maxCacheBytes) break;
      try {
        freed += f.lengthSync();
        f.deleteSync();
        count++;
        if (count % 5 == 0) await Future.delayed(Duration.zero);
      } catch (_) {}
    }

    uiSendPort.send({
      'event': 'TELEMETRY_DISK_STATS',
      'count': files.length - count,
      'mb': ((total - freed) / 1024 / 1024).toStringAsFixed(2),
    });
    uiSendPort.send({
      'event': 'TELEMETRY_JANITOR',
      'freed': freed,
      'count': count,
    });
  }

  /// Pre-downloads the first `.ts` segment for [id] to disk so the player
  /// can seek to frame 0 without stalling on a cold start.
  Future<void> downloadFirstSegment(String id) async {
    if (currentlyDownloading.contains(id) || cacheDir == null) return;
    final file = File('$cacheDir/${id}_video0.ts');
    if (file.existsSync()) return;
    final p = localRegistry[id];
    if (p == null) return;

    currentlyDownloading.add(id);
    uiSendPort.send({
      'event': 'TELEMETRY_DL_COUNT',
      'count': currentlyDownloading.length,
    });

    final tmp = File('$cacheDir/${id}_video0.ts.tmp');
    try {
      final sw = Stopwatch()..start();
      final res = await dio.get<List<int>>(
        p['firstSegmentUrl'] as String,
        options: Options(responseType: ResponseType.bytes),
      );
      sw.stop();
      if (res.data != null) {
        tmp.writeAsBytesSync(res.data!);
        tmp.renameSync(file.path);
        uiSendPort.send({
          'event': 'TELEMETRY_DL_BW',
          'bytes': res.data!.length,
          'ms': sw.elapsedMilliseconds,
        });
      }
    } catch (_) {
      if (tmp.existsSync()) tmp.deleteSync();
    } finally {
      currentlyDownloading.remove(id);
      uiSendPort.send({
        'event': 'TELEMETRY_DL_COUNT',
        'count': currentlyDownloading.length,
      });
      sendDiskStats();
      unawaited(_enforceRuntimeCap());
    }
  }

  // ── Manifest priority queue ───────────────────────────────────────────────

  /// Builds the rewritten HLS manifest [Response] for [id].
  ///
  /// Relative segment URLs are rewritten to absolute local proxy URLs so
  /// media_kit can fetch each segment through the proxy's segment endpoint.
  Future<Response> _buildManifestResponse(String id) async {
    final sw = Stopwatch()..start();
    final p = localRegistry[id];
    if (p == null) return Response.notFound('Not registered');

    p['decoded'] ??= hydrate(p['base64'] as String);

    final rewritten = (p['decoded'] as String).split('\n').map((line) {
      if (line.isEmpty || line.startsWith('#') || line.startsWith('http')) {
        return line;
      }
      return 'http://localhost:$proxyPort/$sessionToken/$id/$line';
    }).join('\n');

    sw.stop();
    uiSendPort.send({
      'event': 'TELEMETRY_MANIFEST',
      'ms': sw.elapsedMilliseconds,
    });

    return Response.ok(
      rewritten,
      headers: {
        'Content-Type': 'application/vnd.apple.mpegurl',
        'Access-Control-Allow-Origin': '*',
        'Cache-Control': 'no-cache',
      },
    );
  }

  /// Drains the manifest queue, processing playing-priority requests first.
  ///
  /// Stale requests (older than 3 s) are dropped and the completer is resolved
  /// with a 408 so that media_kit retries with a fresh request rather than
  /// timing out silently.
  Future<void> _processManifestQueue() async {
    if (_isProcessingQueue) return;
    _isProcessingQueue = true;
    try {
      while (_manifestQueue.isNotEmpty) {
        _manifestQueue.sort((a, b) {
          if (a.priority == b.priority) {
            return a.createdAt.compareTo(b.createdAt);
          }
          return a.priority == ManifestPriority.playing ? -1 : 1;
        });

        final req = _manifestQueue.removeAt(0);

        if (req.isExpired) {
          req.completer
              .complete(Response(408, body: 'Request timeout — retry'));
          uiSendPort.send({
            'event': 'TELEMETRY_MANIFEST_DROPPED',
            'id': req.id,
          });
          continue;
        }

        try {
          req.completer.complete(await _buildManifestResponse(req.id));
        } catch (_) {
          req.completer.complete(Response.internalServerError());
        }
      }
    } finally {
      _isProcessingQueue = false;
    }
  }

  /// Enqueues a manifest request and returns a [Future] that resolves when
  /// it is processed.
  Future<Response> enqueueManifest(String id) async {
    final priority = (id == _currentlyPlayingId)
        ? ManifestPriority.playing
        : ManifestPriority.prewarming;

    final completer = Completer<Response>();
    _manifestQueue.add(ManifestRequest(
      id: id,
      priority: priority,
      completer: completer,
    ));

    if (!_isProcessingQueue) unawaited(_processManifestQueue());
    return completer.future;
  }

  // ── Segment handler ───────────────────────────────────────────────────────

  /// Serves a single HLS `.ts` segment, preferring the local disk cache.
  ///
  /// Retry policy: up to 3 attempts with exponential backoff (300 ms, 600 ms).
  /// If all attempts fail the circuit-breaker counter is incremented; when
  /// [NetworkConfig.circuitOpenThreshold] consecutive failures are recorded
  /// the circuit opens and subsequent requests fast-fail with HTTP 503 until
  /// the [NetworkConfig.circuitCooldownSeconds] cooldown expires.
  Future<Response> handleSegment(Request req, String id, String seg) async {
    final sw = Stopwatch()..start();

    void reportProgress(int sent, int total) {
      if (total <= 0) return;
      final percent = ((sent / total) * 50 + 40).toInt();
      uiSendPort.send({
        'event': 'TELEMETRY_PIPELINE_PROGRESS',
        'id': id,
        'progress': percent,
        'status': 'STREAMING_DATA',
      });
    }

    // Serve from disk cache if available (first segment).
    if (seg == 'video0.ts' && cacheDir != null) {
      final cacheFile = File('$cacheDir/${id}_video0.ts');
      if (cacheFile.existsSync()) {
        final total = cacheFile.lengthSync();
        int sent = 0;
        final stream = cacheFile.openRead().map((chunk) {
          sent += chunk.length;
          reportProgress(sent, total);
          return chunk;
        });
        sw.stop();
        uiSendPort.send({
          'event': 'TELEMETRY_SEGMENT',
          'hit': 'DISK',
          'ms': sw.elapsedMilliseconds,
        });
        return Response.ok(stream, headers: {
          'Content-Type': 'video/mp2t',
          'Access-Control-Allow-Origin': '*',
        });
      }
    }

    final p = localRegistry[id];
    if (p == null) return Response.notFound('Unknown id');
    final url = (p['url'] as String).replaceAll('video.m3u8', seg);

    // Circuit breaker check.
    if (_circuitOpen) {
      final openedAt = _circuitOpenedAt;
      final cooldown = Duration(seconds: NetworkConfig.circuitCooldownSeconds);
      if (openedAt != null && DateTime.now().difference(openedAt) >= cooldown) {
        // Half-open: allow one probe through.
        _circuitOpen = false;
        _consecutiveErrors = 0;
      } else {
        return Response(503, body: 'Circuit open — device offline');
      }
    }

    // Retry loop with exponential back-off.
    for (int attempt = 1; attempt <= 3; attempt++) {
      try {
        final res = await dio.get<ResponseBody>(
          url,
          options: Options(responseType: ResponseType.stream),
        );
        final total =
            int.tryParse(res.headers.value('content-length') ?? '0') ?? 0;
        int sent = 0;
        final stream = res.data!.stream.map((chunk) {
          sent += chunk.length;
          reportProgress(sent, total);
          return chunk;
        });
        sw.stop();
        _consecutiveErrors = 0;
        uiSendPort.send({
          'event': 'TELEMETRY_SEGMENT',
          'hit': 'NET',
          'ms': sw.elapsedMilliseconds,
          'bytes': total,
        });
        return Response.ok(stream, headers: {
          'Content-Type': 'video/mp2t',
          'Access-Control-Allow-Origin': '*',
        });
      } catch (_) {
        if (attempt < 3) {
          await Future.delayed(Duration(milliseconds: 300 * attempt));
        }
      }
    }

    // All retries exhausted.
    _consecutiveErrors++;
    if (_consecutiveErrors >= NetworkConfig.circuitOpenThreshold) {
      _circuitOpen = true;
      _circuitOpenedAt = DateTime.now();
    }
    uiSendPort.send({
      'event': 'TELEMETRY_NETWORK_ERROR',
      'msg': 'Segment $seg failed after retries',
    });
    return Response.internalServerError();
  }

  // ── Message loop ──────────────────────────────────────────────────────────

  isolateReceivePort.listen((message) async {
    if (message is! Map) return;
    final cmd = message['cmd'];

    if (cmd == 'PING') {
      uiSendPort.send({'event': 'PONG', 'ts': message['ts']});
      return;
    }

    if (cmd == 'CIRCUIT_RESET') {
      _circuitOpen = false;
      _consecutiveErrors = 0;
      _circuitOpenedAt = null;
      return;
    }

    if (cmd == 'SET_PLAYING_ID') {
      _currentlyPlayingId = message['id'] as String?;
      return;
    }

    if (cmd == 'BOOT') {
      cacheDir = message['cacheDir'] as String;
      sessionToken = message['token'] as String;

      final router = Router()
        ..get('/_health', (_) => Response.ok('OK'))
        ..get(
          '/<reqToken>/<id>/playlist.m3u8',
          (Request req, String reqToken, String id) async {
            if (reqToken != sessionToken)
              return Response.forbidden('Unauthorized');
            if (!req.headers.containsKey('user-agent')) {
              return Response.forbidden('Invalid Agent');
            }
            return enqueueManifest(id);
          },
        )
        ..get(
          '/<reqToken>/<id>/<seg>',
          (Request req, String reqToken, String id, String seg) {
            if (reqToken != sessionToken)
              return Response.forbidden('Unauthorized');
            return handleSegment(req, id, seg);
          },
        );

      try {
        final server = await shelf_io.serve(
          router.call,
          InternetAddress.loopbackIPv4,
          0,
        );
        proxyPort = server.port;
        uiSendPort.send({'event': 'PROXY_STARTED', 'port': proxyPort});
      } catch (e) {
        uiSendPort.send({'event': 'PROXY_DEAD', 'reason': e.toString()});
      }
      return;
    }

    if (cmd == 'REGISTER') {
      localRegistry[message['id'] as String] = {
        'url': message['url'] as String,
        'firstSegmentUrl': message['firstUrl'] as String,
        'base64': message['base64'] as String,
        'decoded': null,
      };
      return;
    }

    if (cmd == 'PREWARM') {
      unawaited(downloadFirstSegment(message['id'] as String));
      return;
    }

    if (cmd == 'UPDATE_WINDOW') {
      final activeIds = (message['activeIds'] as List).cast<String>();
      final activeSet = activeIds.toSet();

      for (final id in activeIds) {
        unawaited(downloadFirstSegment(id));
      }

      if (cacheDir != null) {
        final dir = Directory(cacheDir!);
        if (dir.existsSync()) {
          final files = dir.listSync().whereType<File>().toList();
          int deleteCount = 0;
          for (final file in files) {
            final name = file.path.split(Platform.pathSeparator).last;
            if (name.endsWith('.tmp')) continue;
            if (name.contains('_video0.ts')) {
              final id = name.split('_video0.ts').first;
              if (!activeSet.contains(id)) {
                try {
                  file.deleteSync();
                  deleteCount++;
                  if (deleteCount % 5 == 0) await Future.delayed(Duration.zero);
                } catch (_) {}
              }
            }
          }
        }
        sendDiskStats();
      }
      return;
    }

    if (cmd == 'UNREGISTER') {
      final id = message['id'] as String;
      localRegistry.remove(id);
      uiSendPort.send({'event': 'TELEMETRY_REGISTRY_REMOVED', 'id': id});
      return;
    }

    if (cmd == 'ROTATE_TOKEN') {
      sessionToken = message['token'] as String;
      // Invalidate decoded manifest cache so URLs are rewritten with new token.
      for (final entry in localRegistry.values) {
        (entry as Map)['decoded'] = null;
      }
      uiSendPort.send({'event': 'TOKEN_ROTATED'});
    }
  });
}
