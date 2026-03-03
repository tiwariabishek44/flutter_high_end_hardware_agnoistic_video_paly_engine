import 'dart:async';

import 'package:flutter/foundation.dart';

import 'scroll_intent_detector.dart';
import 'card_visibility_bus.dart';
import '../core/telemetry.dart';

/// A globally-scoped scroll state bus that notifies listeners when the feed
/// transitions between fast-scrolling and settled states.
///
/// [FeedScreen] calls [onScrollUpdate] on every [ScrollUpdateNotification]
/// and [ScrollEndNotification]. [ScrollBus] translates raw velocity readings
/// into a binary `isScrolling` flag that the rest of the engine observes.
///
/// ## Why binary?
///
/// Most engine consumers (player assignment, eviction, play resumption) only
/// care whether scrolling is "in progress" or "settled". A binary flag is
/// cheaper to observe than a continuous velocity stream and avoids spurious
/// widget rebuilds from micro-fluctuations.
///
/// ## Settle debounce
///
/// A fling with velocity > [ScrollIntentDetector.config.flingVelocityThreshold]
/// sets [isScrolling] to `true` and arms a 100 ms settle timer. If the next
/// sample is also fast the timer is reset; once the feed coasts below the
/// threshold for 100 ms the timer fires and [isScrolling] toggles to `false`.
///
/// The [ScrollConfig.settleCooldownMs] guard prevents rapid oscillation when
/// the feed decelerates through the threshold multiple times per second.
class ScrollBus {
  static final ScrollBus instance = ScrollBus._();
  ScrollBus._();

  /// `true` while the feed is in a fast-fling state.
  ///
  /// Listen with [ValueNotifier.addListener] or a [ValueListenableBuilder].
  final ValueNotifier<bool> isScrolling = ValueNotifier(false);

  Timer? _settleTimer;
  DateTime _lastSettle = DateTime.fromMillisecondsSinceEpoch(0);

  /// Processes a new velocity sample (pixels per second).
  ///
  /// Feeds the reading to [ScrollIntentDetector] and arms / resets the settle
  /// timer when the velocity exceeds [ScrollConfig.flingVelocityThreshold].
  void onScrollUpdate(double velocityPxPs) {
    ScrollIntentDetector.instance.onVelocityUpdate(velocityPxPs);

    if (velocityPxPs >
        ScrollIntentDetector.instance.config.flingVelocityThreshold) {
      // "Still on screen" guard: if a video is already ≥60 % visible the user
      // is micro-adjusting their view, not navigating away. Keep playing.
      // Only classify as a fling (and pause) when no card holds the crown —
      // i.e. the active card has already scrolled significantly off screen.
      final crownHeld = CardVisibilityBus.instance.fullyVisible.value != null;
      if (crownHeld) {
        // Feed is in motion but the focal card is still fully on screen.
        // Reset the settle timer without setting isScrolling — playback
        // continues uninterrupted.
        _settleTimer?.cancel();
        _settleTimer = Timer(const Duration(milliseconds: 100), _onSettle);
        return;
      }

      isScrolling.value = true;
      _settleTimer?.cancel();
      _settleTimer = Timer(const Duration(milliseconds: 100), _onSettle);
    }
  }

  void _onSettle() {
    final now = DateTime.now();
    if (now.difference(_lastSettle).inMilliseconds <
        ScrollIntentDetector.instance.config.settleCooldownMs) {
      return;
    }
    _lastSettle = now;
    isScrolling.value = false;
    Telemetry.instance.log(
      'SCROLL_BUS',
      '✅ Scroll settled — pipeline released',
    );
  }

  /// Immediately marks the feed as settled (used on [FeedScreen.dispose]).
  void forceSettle() {
    _settleTimer?.cancel();
    _lastSettle = DateTime.fromMillisecondsSinceEpoch(0);
    isScrolling.value = false;
  }
}
