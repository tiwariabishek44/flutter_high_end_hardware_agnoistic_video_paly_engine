import 'dart:async';
import 'dart:collection';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'background_engine.dart';
import 'proxy_readiness_gate.dart';
import 'telemetry.dart';
import 'device_ram_tier.dart';
import '../config/telemetry_keys.dart';
import '../config/pool_config.dart';
import '../scroll/scroll_intent_detector.dart';
import '../feed/assignment_bus.dart';
import '../lifecycle/network_monitor.dart';
import '../models/video_payload.dart';

/// Internal metadata stored per assigned player slot.
class _SlotMetadata {
  final int videoIndex;
  DateTime lastPlayedAt;
  _SlotMetadata(this.videoIndex, this.lastPlayedAt);
}

/// A pending player-assignment request, queued during flings or offline
/// windows.
class _BindRequest {
  final String tweetId;
  final String localUrl;
  final int videoIndex;
  _BindRequest(this.tweetId, this.localUrl, this.videoIndex);
}

/// Manages a fixed-size pool of [media_kit] [Player] instances and maps
/// feed posts to player slots.
///
/// ## Pool sizing
///
/// The pool is sized at startup by [DeviceRamTier.resolvePoolSize]:
/// 2 players on low-end (<2 GB RAM), 3 on mid-range, 4 on flagship.
/// Each [Player] + [VideoController] pair occupies roughly 30–60 MB of native
/// memory; fewer players = less RAM pressure at the cost of occasional
/// play-head hand-off delays.
///
/// ## Assignment lifecycle
///
/// 1. [assign] is called by [VideoCard] when a post becomes partially visible.
///    Duplicate calls are debounced for [PoolConfig.assignDebounceMs] ms.
/// 2. If the pool is full the LRU scorer evicts the slot that has the worst
///    (distance × weight + age) score. Eviction is blocked during a fast fling
///    to prevent thrashing.
/// 3. After eviction, a [PoolConfig.hardwareBreathMs] delay lets Android's
///    ImageReader fully release the previous surface before a new [VideoController]
///    targets the same [Player].
/// 4. [play] makes exclusive — all other slots are paused and muted.
///
/// ## Offline queueing
///
/// If [NetworkMonitor.isOnline] is `false` at the time of assignment, the
/// request is held in [_offlineQueue]. [drainOfflineQueue] replays these
/// once connectivity is restored.
class VideoPoolManager {
  static final VideoPoolManager instance = VideoPoolManager._();
  VideoPoolManager._();

  /// Pool size resolved at [init] time. Safe default is 3 until [init] runs.
  int _maxPlayers = 3;
  int get maxPlayers => _maxPlayers;

  final List<Player> _pool = [];
  final List<VideoController> _controllers = [];

  final Map<String, int> _assignment = {};
  final Map<String, _SlotMetadata> _slotMetadata = {};
  final Map<String, Timer> _assignDebounce = {};

  final Set<String> _pendingPlays = {};
  final Set<String> _pendingBind = {};

  bool _isBinding = false;
  final Queue<_BindRequest> _bindQueue = Queue();

  String? _activeSlotId;
  int _currentViewportCenter = 0;

  /// The tweet ID of the slot that is currently playing (or was last played).
  String? get activeSlotId => _activeSlotId;

  final List<_BindRequest> _offlineQueue = [];

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  /// Creates [Player] and [VideoController] instances.
  ///
  /// Must be called once from `main()` before the feed is shown. Calling it a
  /// second time is a no-op.
  void init() {
    if (_pool.isNotEmpty) return;

    _maxPlayers = DeviceRamTier.resolvePoolSize();

    for (int i = 0; i < _maxPlayers; i++) {
      final p = Player();
      _pool.add(p);
      _controllers.add(VideoController(p));
    }

    Telemetry.instance.log(
      'POOL',
      '✅ Pool initialised ($_maxPlayers players) [${_ramTierLabel()}]',
    );
    Telemetry.instance.set(TelemetryKeys.poolSize, '$_maxPlayers players');
  }

  String _ramTierLabel() {
    if (_maxPlayers == 2) return 'LOW <2GB';
    if (_maxPlayers == 3) return 'MID 2-4GB';
    return 'HIGH >4GB';
  }

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Returns the [VideoController] for the slot assigned to [tweetId], or
  /// `null` if no slot has been assigned yet.
  VideoController? getController(String tweetId) =>
      _assignment.containsKey(tweetId)
          ? _controllers[_assignment[tweetId]!]
          : null;

  /// Informs the pool of the current viewport centre so the eviction scorer
  /// can measure distance from the active area.
  void updateViewportCenter(int videoIndex) {
    _currentViewportCenter = videoIndex;
  }

  /// Requests a player slot for the post identified by [tweetId].
  ///
  /// The request is debounced for [PoolConfig.assignDebounceMs] ms and silently
  /// dropped if the feed is flinging. If the proxy is not yet ready, the call
  /// awaits [ProxyReadinessGate.ready] before proceeding.
  void assign(String tweetId, String localUrl, int videoIndex) {
    if (ScrollIntentDetector.instance.isScrollingFast) return;
    if (_assignment.containsKey(tweetId) || _pendingBind.contains(tweetId)) {
      return;
    }

    _assignDebounce[tweetId]?.cancel();
    _assignDebounce[tweetId] = Timer(
      Duration(milliseconds: PoolConfig.assignDebounceMs),
      () async {
        if (ScrollIntentDetector.instance.isScrollingFast) return;
        if (_assignment.containsKey(tweetId) ||
            _pendingBind.contains(tweetId)) {
          return;
        }

        if (!ProxyReadinessGate.instance.isReady) {
          await ProxyReadinessGate.instance.ready;
        }

        if (!NetworkMonitor.instance.isOnline) {
          _offlineQueue.add(_BindRequest(tweetId, localUrl, videoIndex));
          Telemetry.instance.log('POOL', '📦 Offline — parked: $tweetId');
          return;
        }

        _pendingBind.add(tweetId);
        _bindQueue.add(_BindRequest(tweetId, localUrl, videoIndex));
        if (!_isBinding) unawaited(_processBindQueue());
      },
    );
  }

  /// Plays the slot assigned to [tweetId] exclusively.
  ///
  /// All other assigned slots are paused and muted. If the slot is not yet
  /// bound ([_assignment] doesn't contain [tweetId]) the play is deferred
  /// until binding completes.
  void play(String tweetId) {
    _enforceExclusivePlay(tweetId);
    BackgroundEngine.instance.notifyPlayingId(tweetId);
    Telemetry.instance.updatePipeline(tweetId, 'EXCLUSIVE_GATE', 50);

    if (_slotMetadata.containsKey(tweetId)) {
      _slotMetadata[tweetId]!.lastPlayedAt = DateTime.now();
    }

    final idx = _assignment[tweetId];
    if (idx != null) {
      _pool[idx].setVolume(100);
      _pool[idx].play();
    } else {
      _pendingPlays.add(tweetId);
    }
  }

  /// Pauses the active slot (called on scroll start or going offline).
  void pauseCurrentForScroll() {
    if (_activeSlotId == null) return;
    final idx = _assignment[_activeSlotId!];
    if (idx != null) {
      _pool[idx].setVolume(0);
      _pool[idx].pause();
    }
  }

  /// Pauses and mutes **every** slot in the pool.
  ///
  /// Used when navigating away from the feed (e.g. pushing a detail screen)
  /// so that no audio leaks into the destination route.
  void pauseAll() {
    for (var i = 0; i < _pool.length; i++) {
      _pool[i].pause();
      _pool[i].setVolume(0);
    }
    _activeSlotId = null;
    Telemetry.instance.log('POOL', '⏸️ pauseAll — all slots silenced');
  }

  /// Re-activates the slot that was crowned before the navigation.
  ///
  /// Called when popping back to the feed. The crowned tweet id is passed in
  /// explicitly so the pool manager stays decoupled from [CardVisibilityBus].
  void resumeActive(String? tweetId) {
    if (tweetId == null) return;
    final idx = _assignment[tweetId];
    if (idx == null) return;
    _enforceExclusivePlay(tweetId);
    _pool[idx].setVolume(100);
    _pool[idx].play();
    Telemetry.instance.log('POOL', '▶️ resumeActive — $tweetId');
  }

  /// Pauses all slots except [activeId].
  void pauseOthers(String activeId) => _enforceExclusivePlay(activeId);

  /// Clears all in-flight bind state after an offline window.
  ///
  /// Stale [_BindRequest]s from before the network drop are discarded so that
  /// the queue is clean when [drainOfflineQueue] replays the parked requests.
  void flushStalledQueue() {
    _pendingBind.clear();
    _bindQueue.clear();
    _isBinding = false;
    Telemetry.instance.log('POOL', '🔄 Stalled queue flushed');
  }

  /// Replays all requests that were parked during an offline window.
  void drainOfflineQueue() {
    if (_offlineQueue.isEmpty) return;
    final count = _offlineQueue.length;
    for (final req in _offlineQueue) {
      assign(req.tweetId, req.localUrl, req.videoIndex);
    }
    _offlineQueue.clear();
    Telemetry.instance
        .log('POOL', '📬 Drained offline queue — $count requests');
  }

  // ── Internals ──────────────────────────────────────────────────────────────

  /// Selects the slot to evict using a velocity-aware LRU score.
  ///
  /// Returns `null` to signal that eviction should be deferred (fling in
  /// progress). The caller must pause and retry rather than spin.
  ///
  /// Score formula: `distance × weight + secondsSinceLastPlay`
  /// - During a fling (velocity > [ScrollConfig.flingVelocityThreshold]):
  ///   block eviction entirely.
  /// - During browsing (medium velocity): use [PoolConfig.browsingDistanceWeight].
  /// - Settled: use [PoolConfig.settledDistanceWeight].
  String? _findEvictionCandidate() {
    final velocity = ScrollIntentDetector.instance.currentVelocity;

    if (velocity >
        ScrollIntentDetector.instance.config.flingVelocityThreshold) {
      Telemetry.instance.log(
        'POOL',
        '⏸️ Eviction blocked — fling (${velocity.toStringAsFixed(0)} px/s)',
      );
      return null;
    }

    String? worstId;
    double worstScore = -double.maxFinite;

    final isBrowsing = velocity > 100;
    final distanceWeight = isBrowsing
        ? PoolConfig.browsingDistanceWeight
        : PoolConfig.settledDistanceWeight;

    for (final id in _assignment.keys) {
      if (id == _activeSlotId) continue;

      final meta = _slotMetadata[id];
      if (meta == null) return id;

      final distance = (meta.videoIndex - _currentViewportCenter).abs();
      final age = DateTime.now().difference(meta.lastPlayedAt).inSeconds;
      final score = (distance * distanceWeight) + age;

      if (score > worstScore) {
        worstScore = score;
        worstId = id;
      }
    }

    return worstId ?? _assignment.keys.first;
  }

  Future<void> _processBindQueue() async {
    if (_isBinding) return;
    _isBinding = true;

    try {
      while (_bindQueue.isNotEmpty) {
        final req = _bindQueue.first;

        if (_assignment.containsKey(req.tweetId)) {
          _bindQueue.removeFirst();
          _pendingBind.remove(req.tweetId);
          continue;
        }

        int index;
        if (_assignment.length >= _maxPlayers) {
          final evictId = _findEvictionCandidate();

          if (evictId == null) {
            // Fling in progress — back off and re-check.
            await Future.delayed(const Duration(milliseconds: 150));
            continue;
          }

          _bindQueue.removeFirst();

          index = _assignment.remove(evictId)!;
          _slotMetadata.remove(evictId);
          _assignDebounce.remove(evictId);
          if (_activeSlotId == evictId) _activeSlotId = null;

          try {
            await _pool[index].stop();
            // Android ImageReader release delay — prevents black frames.
            await Future.delayed(
              Duration(milliseconds: PoolConfig.hardwareBreathMs),
            );
            Telemetry.instance
                .log('POOL', '🗑️ Evicted slot $index ($evictId)');
            BackgroundEngine.instance.scheduleRegistryCleanup(evictId);
          } catch (_) {}
        } else {
          _bindQueue.removeFirst();
          index = _assignment.length;
        }

        _assignment[req.tweetId] = index;
        _slotMetadata[req.tweetId] =
            _SlotMetadata(req.videoIndex, DateTime.now());
        _pendingBind.remove(req.tweetId);

        _pool[index].setVolume(0);
        // Fire-and-forget — do not await open() to avoid blocking the queue.
        unawaited(_pool[index].open(Media(req.localUrl), play: false));

        Telemetry.instance.log('POOL', '▶️ Slot $index → ${req.tweetId}');
        AssignmentBus.instance.notifyAssignment(req.tweetId);
        _updatePoolTelemetry();
        _flushPendingPlay(req.tweetId);
      }
    } finally {
      _isBinding = false;
      _pendingBind.clear();
    }
  }

  void _enforceExclusivePlay(String tweetId) {
    _activeSlotId = tweetId;
    _assignment.forEach((id, index) {
      if (id != tweetId) {
        _pool[index].pause();
        _pool[index].setVolume(0);
      }
    });
  }

  void _flushPendingPlay(String tweetId) {
    if (!_pendingPlays.remove(tweetId)) return;
    Future.delayed(
      Duration(milliseconds: PoolConfig.hardwareBreathMs),
      () {
        if (_activeSlotId == tweetId) {
          final idx = _assignment[tweetId];
          if (idx != null) {
            _enforceExclusivePlay(tweetId);
            _pool[idx].setVolume(100);
            _pool[idx].play();
          }
        }
      },
    );
  }

  void _updatePoolTelemetry() {
    final slots = _assignment.entries
        .map((e) {
          final shortId = e.key.length > 5 ? e.key.substring(0, 5) : e.key;
          return '${e.value}→$shortId';
        })
        .toList()
        .toString();
    Telemetry.instance.set(TelemetryKeys.poolSlots, slots);
  }
}
