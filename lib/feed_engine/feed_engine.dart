/// `feed_engine` — a self-contained, Riverpod-free video feed engine.
///
/// ## Quick start
///
/// ```dart
/// import 'package:url_video_play/feed_engine/feed_engine.dart';
///
/// void main() {
///   WidgetsFlutterBinding.ensureInitialized();
///   MediaKit.ensureInitialized();
///   Telemetry.instance.init();
///   VideoPoolManager.instance.init();
///   runApp(const MaterialApp(home: SplashScreen()));
/// }
/// ```
///
/// ## Public surface
///
/// The barrel re-exports every public symbol you need at the app boundary.
/// Internal implementation details (proxy isolate internals, shelf handlers,
/// etc.) are NOT re-exported here — import them directly from their modules
/// only if you have a compelling reason.
///
/// ## Adapter pattern for Riverpod / other DI
///
/// The engine is DI-agnostic.  To wire it into a Riverpod app, create a thin
/// adapter:
///
/// ```dart
/// final telemetryProvider = Provider<Telemetry>((_) => Telemetry.instance);
/// final networkOnlineProvider = Provider<bool>((ref) {
///   // Watch NetworkMonitor.instance.isOnline via a StreamProvider, etc.
/// });
/// ```
///
/// See `ARCHITECTURE.md` for the full integration guide.
library feed_engine;

// ── Config ────────────────────────────────────────────────────────────────
export 'config/cache_config.dart';
export 'config/feed_config.dart';
export 'config/lifecycle_config.dart';
export 'config/network_config.dart';
export 'config/pool_config.dart';
export 'config/registry_config.dart';
export 'config/scroll_config.dart';
export 'config/telemetry_keys.dart';

// ── Models ────────────────────────────────────────────────────────────────
export 'models/feed_post.dart';
export 'models/manifest_request.dart';
export 'models/video_payload.dart';

// ── Core ──────────────────────────────────────────────────────────────────
export 'core/background_engine.dart';
export 'core/device_ram_tier.dart';
export 'core/proxy_readiness_gate.dart';
export 'core/telemetry.dart';
export 'core/video_pool_manager.dart';
// proxy_isolate.dart NOT exported — top-level isolate entry point must not
// be re-exported as a library symbol.

// ── Scroll ────────────────────────────────────────────────────────────────
export 'scroll/card_visibility_bus.dart';
export 'scroll/scroll_bus.dart';
export 'scroll/scroll_intent_detector.dart';

// ── Feed ──────────────────────────────────────────────────────────────────
export 'feed/assignment_bus.dart';
export 'feed/video_scout.dart';
export 'feed/windowed_feed_source.dart';

// ── Lifecycle ─────────────────────────────────────────────────────────────
export 'lifecycle/app_lifecycle_manager.dart';
export 'lifecycle/disk_janitor.dart';
export 'lifecycle/network_monitor.dart';

// ── UI ────────────────────────────────────────────────────────────────────
export 'ui/feed_screen.dart';
export 'ui/post_widget.dart';
export 'ui/splash_screen.dart';
export 'ui/telemetry_dashboard.dart';
export 'ui/video_card.dart';
export 'ui/video_detail_overlay.dart';
export 'ui/video_detail_screen.dart';
export 'ui/video_overlay.dart';

// ── Data ──────────────────────────────────────────────────────────────────
export 'data/test_feed.dart';
