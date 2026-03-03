/// String keys used throughout the engine to write into [Telemetry.stats].
///
/// Keeping all keys in one place prevents typos and makes it trivial to find
/// every location that reads or writes a given stat.
class TelemetryKeys {
  // ── Network & Errors ───────────────────────────────────────────────────────

  /// Count of segment or manifest fetch failures (recoverable, orange in HUD).
  static const networkErrors = 'network_errors';

  /// Count of unexpected engine-level failures (red in HUD).
  static const engineErrors = 'engine_errors';

  /// Current online/offline/low-bandwidth state label.
  static const networkState = 'network_state';

  // ── Feed Window ────────────────────────────────────────────────────────────

  /// Active slice of the feed window, e.g. "0–50 (50 live)".
  static const feedWindowSize = 'feed_window';

  // ── Registry ──────────────────────────────────────────────────────────────

  /// Live count vs. max capacity, e.g. "42/500".
  static const registrySize = 'registry_size';

  // ── Proxy / Isolate ────────────────────────────────────────────────────────

  /// Human-readable status of the HLS proxy (STARTING / ALIVE / RESTARTING…).
  static const proxyStatus = 'proxy_status';

  /// Time in ms from engine start to first PROXY_STARTED event.
  static const proxyReadyMs = 'proxy_ready_ms';

  /// Watchdog liveness label: "✅ ALIVE" or "❌ DEAD (N missed)".
  static const isolateHealth = 'isolate_health';

  /// Number of times the isolate has been restarted by the watchdog.
  static const isolateRestarts = 'isolate_restarts';

  /// Depth of the priority manifest request queue.
  static const manifestQueueDepth = 'manifest_q';

  // ── Player Pool ────────────────────────────────────────────────────────────

  /// Slot-to-tweetId bindings, e.g. "[0→abc12, 1→def34]".
  static const poolSlots = 'pool_slots';

  /// Pool capacity resolved at boot, e.g. "3 players".
  static const poolSize = 'pool_size';

  // ── Memory & Disk ──────────────────────────────────────────────────────────

  /// Current RSS of the Flutter process in MB.
  static const ramMb = 'ram_mb';

  /// Number of cached .ts segment files on disk.
  static const diskFiles = 'disk_files';

  /// Total disk usage of the segment cache in MB.
  static const diskSizeMb = 'disk_size_mb';

  /// Number of concurrent first-segment downloads in progress.
  static const activeDownloads = 'active_downloads';

  // ── Performance ───────────────────────────────────────────────────────────

  /// Latest computed downstream bandwidth in kbps.
  static const bandwidthKbps = 'bandwidth_kbps';

  /// Time-to-first-frame for the most recently played video in ms.
  static const lastTtff = 'last_ttff_ms';

  /// Round-trip time of the last manifest request in ms.
  static const lastManifestMs = 'last_manifest_ms';

  /// Serve time of the last segment (DISK or NET) in ms.
  static const lastSegmentMs = 'last_segment_ms';

  /// Cumulative count of segments served from disk cache.
  static const diskHits = 'disk_hits';

  /// Cumulative count of segments fetched from the network.
  static const networkHits = 'network_hits';

  /// Cumulative count of player buffering events.
  static const bufferingEvents = 'buffering_events';

  /// Cumulative count of player error stream events.
  static const errorEvents = 'error_events';

  /// Time from thumbnail-visible to video overlay crossfade completion in ms.
  static const crossfadeMs = 'crossfade_ms';

  // ── Scroll ────────────────────────────────────────────────────────────────

  /// Instantaneous scroll velocity in px/s.
  static const scrollVelocity = 'scroll_velocity';

  /// Qualitative scroll label: SETTLED / BROWSE / FLING.
  static const scrollState = 'scroll_state';

  /// Count of assign() calls skipped because a fling was in progress.
  static const scrollDeferred = 'scroll_deferred';

  // ── Pipeline ──────────────────────────────────────────────────────────────

  /// Current named stage of the video pipeline, e.g. "PROXY_BIND_SUCCESS".
  static const pipelineStatus = 'pipeline_status';

  /// Progress through the pipeline as a percentage string, e.g. "70%".
  static const pipelineProgress = 'pipeline_progress';

  /// Short ID of the video currently being tracked through the pipeline.
  static const currentDiskId = 'current_disk_id';

  // ── App State ─────────────────────────────────────────────────────────────

  /// Foreground / background label for the Flutter app lifecycle.
  static const appState = 'app_state';
}
