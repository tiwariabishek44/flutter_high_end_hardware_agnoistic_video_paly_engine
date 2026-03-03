import '../config/scroll_config.dart';

/// Detects and classifies the current scroll intent based on real-time
/// velocity measurements.
///
/// [ScrollIntentDetector] is the single source of truth for "is the user
/// flinging right now?" It does not observe the [ScrollController] directly —
/// instead [ScrollBus.onScrollUpdate] feeds it velocity samples as they
/// arrive from [ScrollUpdateNotification] events.
///
/// ## Why a detector instead of reading velocity directly?
///
/// Flutter's [ScrollUpdateNotification] does not expose a reliable cumulative
/// velocity in all build modes. By computing velocity from consecutive pixel
/// positions (delta / elapsed) in the feed screen and routing it here, every
/// consumer ([VideoPoolManager], [ScrollBus], [FeedScreen]) shares the same
/// value without each computing its own.
///
/// ## Config
///
/// [config] exposes the [ScrollConfig] defaults so that consumers can read
/// the thresholds ([ScrollConfig.flingVelocityThreshold]) without importing
/// [ScrollConfig] directly if they already import this file.
class ScrollIntentDetector {
  static final ScrollIntentDetector instance = ScrollIntentDetector._();
  ScrollIntentDetector._();

  /// The scroll tuning parameters used by this detector. Exposed so that
  /// [ScrollBus] and [VideoPoolManager] can access thresholds consistently.
  final ScrollConfig config = const ScrollConfig();

  double _currentVelocity = 0.0;

  /// The most recently reported scroll velocity in pixels per second.
  double get currentVelocity => _currentVelocity;

  /// `true` when [currentVelocity] exceeds [ScrollConfig.flingVelocityThreshold].
  ///
  /// Used as a gate by [VideoPoolManager.assign] and the eviction scorer to
  /// prevent player thrashing during fast flings.
  bool get isScrollingFast => _currentVelocity > config.flingVelocityThreshold;

  /// Updates the tracked velocity with the latest measurement.
  ///
  /// Call this from every [ScrollUpdateNotification] and from
  /// [ScrollEndNotification] (with `0.0`) so the detector stays in sync.
  void updateVelocity(double vel) {
    _currentVelocity = vel;
  }

  /// Alias for [updateVelocity] — preserves the naming used by [ScrollBus].
  void onVelocityUpdate(double vel) => updateVelocity(vel);
}
