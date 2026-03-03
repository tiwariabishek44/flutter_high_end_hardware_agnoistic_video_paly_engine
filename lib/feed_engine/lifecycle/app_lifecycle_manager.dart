import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/video_pool_manager.dart';
import '../core/background_engine.dart';
import '../core/telemetry.dart';
import '../config/telemetry_keys.dart';
import '../config/lifecycle_config.dart';
import '../scroll/card_visibility_bus.dart';

/// Bridges the Flutter [AppLifecycleState] notifications to engine actions.
///
/// The feed screen mixes in [WidgetsBindingObserver] and delegates every
/// [didChangeAppLifecycleState] call here. This keeps all lifecycle-related
/// engine interactions in one place and out of the UI layer.
///
/// ## Lifecycle transitions
///
/// | Flutter state       | Engine action                                        |
/// |---------------------|------------------------------------------------------|
/// | paused / inactive   | Pause players, suspend pre-warming, stop token timer |
/// | resumed             | Resume pre-warming, replay last video, restart timer |
///
/// ## Token rotation
///
/// [startTokenRotation] arms a [Timer.periodic] that fires every
/// [LifecycleConfig.tokenRotationHours] hours to call
/// [BackgroundEngine.rotateSessionToken]. This keeps proxy URLs valid without
/// requiring a restart. The timer is stopped when the app backgrounds and
/// restarted on the next foreground resume.
///
/// ## Network recovery
///
/// [onNetworkResumed] is called by [NetworkMonitor] when connectivity returns.
/// It flushes stale bind requests, re-evaluates card visibility (which
/// re-triggers [VideoPoolManager.assign] on every currently-visible card),
/// and resumes pre-warming.
class AppLifecycleManager {
  static final AppLifecycleManager instance = AppLifecycleManager._();
  AppLifecycleManager._();

  String? _lastActiveVideoId;
  bool _isInBackground = false;
  Timer? _tokenRotationTimer;

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Handles an [AppLifecycleState] change forwarded from the feed screen's
  /// [WidgetsBindingObserver.didChangeAppLifecycleState].
  void handleLifecycleChange(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
        _onBackground();
        break;
      case AppLifecycleState.resumed:
        _onForeground();
        break;
      default:
        break;
    }
  }

  /// Called by [NetworkMonitor] when connectivity is restored.
  ///
  /// Flushes stale queue state, re-evaluates all card fractions to trigger
  /// re-assignment, and resumes pre-warming.
  void onNetworkResumed() {
    if (_isInBackground) return;

    // Discard stale bind requests accumulated during the offline window.
    VideoPoolManager.instance.flushStalledQueue();

    // Re-evaluate all tracked fractions without changing them — causes every
    // visible VideoCard to re-fire its assign() call.
    CardVisibilityBus.instance.reEvaluate();

    if (_lastActiveVideoId != null) {
      VideoPoolManager.instance.play(_lastActiveVideoId!);
    }
    BackgroundEngine.instance.resumePrewarming();

    Telemetry.instance.log(
      'LIFECYCLE',
      '🌐 Network resumed — queue flushed, visibility re-evaluated',
    );
  }

  /// Starts the token rotation timer. Call this from [FeedScreen.initState].
  ///
  /// Made public so the feed screen can start it at mount time (on the first
  /// foreground open, before any [AppLifecycleState.resumed] event fires).
  void startTokenRotation() {
    _stopTokenRotation();
    _tokenRotationTimer = Timer.periodic(
      Duration(hours: LifecycleConfig.tokenRotationHours),
      (_) {
        BackgroundEngine.instance.rotateSessionToken();
        Telemetry.instance
            .log('LIFECYCLE', '🔑 Session token rotated (scheduled)');
      },
    );
  }

  /// Stops the token rotation timer and cancels any pending dispose work.
  void dispose() {
    _stopTokenRotation();
  }

  // ── Private ───────────────────────────────────────────────────────────────

  void _onBackground() {
    if (_isInBackground) return;
    _isInBackground = true;
    _lastActiveVideoId = VideoPoolManager.instance.activeSlotId;
    VideoPoolManager.instance.pauseCurrentForScroll();
    BackgroundEngine.instance.suspendPrewarming();
    _stopTokenRotation();
    Telemetry.instance.set(TelemetryKeys.appState, '⏸ BACKGROUND');
    Telemetry.instance.log('LIFECYCLE', '⏸ App backgrounded — engine idle');
  }

  void _onForeground() {
    if (!_isInBackground) return;
    _isInBackground = false;
    BackgroundEngine.instance.resumePrewarming();
    if (_lastActiveVideoId != null) {
      VideoPoolManager.instance.play(_lastActiveVideoId!);
      Telemetry.instance
          .log('LIFECYCLE', '▶️ Resumed video: $_lastActiveVideoId');
    }
    startTokenRotation();
    Telemetry.instance.set(TelemetryKeys.appState, '▶️ FOREGROUND');
    Telemetry.instance.log('LIFECYCLE', '▶️ App foregrounded — engine active');
  }

  void _stopTokenRotation() {
    _tokenRotationTimer?.cancel();
    _tokenRotationTimer = null;
  }
}
