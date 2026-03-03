import 'package:flutter/foundation.dart';

import '../core/telemetry.dart';

/// Tracks the visibility fraction of every [VideoCard] in the feed and
/// derives two higher-level signals:
///
/// - [partiallyVisible]: the set of list indices whose cards are at least
///   40 % on screen. These are candidates for player pre-assignment.
/// - [fullyVisible]: the single list index of the card that is most on
///   screen (≥ 60 %). This is the "crown winner" — the FeedScreen plays
///   this card when the scroll settles.
///
/// ## Freeze / unfreeze
///
/// When the user taps a card and [VideoDetailScreen] is pushed, [freeze] is
/// called so that the back-stack navigation does not fire spurious
/// [partiallyVisible] / [fullyVisible] updates that would restart playback
/// mid-transition. [unfreeze] re-evaluates all tracked fractions when the
/// user returns to the feed.
///
/// ## Why not use the Flutter scrollview position?
///
/// The feed contains posts of varying heights (text-only, image, video).
/// Fraction-based visibility via [VisibilityDetector] is far more accurate
/// than geometric position arithmetic on a variable-height list.
class CardVisibilityBus {
  static final CardVisibilityBus instance = CardVisibilityBus._();
  CardVisibilityBus._();

  /// The set of list indices that are ≥ 40 % visible.
  final ValueNotifier<Set<int>> partiallyVisible = ValueNotifier({});

  /// The index of the card that is ≥ 60 % visible and has the highest
  /// fraction. `null` when no card meets the threshold.
  final ValueNotifier<int?> fullyVisible = ValueNotifier(null);

  final Map<int, double> _fractions = {};
  bool _isFrozen = false;

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Freezes visibility updates.
  ///
  /// Call this before pushing a route on top of the feed so that route
  /// transitions do not trigger spurious player assignments.
  void freeze() {
    _isFrozen = true;
    Telemetry.instance.log('BUS', '🥶 Feed Visibility Frozen');
  }

  /// Resumes visibility updates and immediately re-evaluates all fractions.
  ///
  /// Call this when the feed is back in the foreground (e.g. in the `.then`
  /// callback of `Navigator.push`).
  void unfreeze() {
    _isFrozen = false;
    Telemetry.instance.log('BUS', '🔥 Feed Visibility Unfrozen');
    _evaluate();
  }

  /// Re-evaluates all currently tracked fractions without changing them.
  ///
  /// Useful after an offline→online transition where the fractions are stale
  /// but the [VisibilityDetector] callbacks have already fired — calling this
  /// re-triggers [partiallyVisible] and [fullyVisible] listeners, which in
  /// turn cause [VideoCard] to re-issue [VideoPoolManager.assign] calls.
  void reEvaluate() {
    _evaluate();
    Telemetry.instance.log(
      'BUS',
      '🔄 Visibility re-evaluated — ${_fractions.length} cards checked',
    );
  }

  /// Called by each [VideoCard]'s [VisibilityDetector] callback.
  ///
  /// [listIndex] is the card's position in the [ListView]. [fraction] is the
  /// fraction of the card's area that is currently on screen (0.0–1.0).
  void reportVisibility(int listIndex, double fraction) {
    if (fraction <= 0.0) {
      _fractions.remove(listIndex);
    } else {
      _fractions[listIndex] = fraction;
    }
    _evaluate();
  }

  // ── Internals ──────────────────────────────────────────────────────────────

  void _evaluate() {
    if (_isFrozen) return;

    final newPartial = <int>{};
    int? newFull;
    double maxFraction = 0.0;

    _fractions.forEach((index, fraction) {
      if (fraction >= 0.40) newPartial.add(index);
      if (fraction >= 0.60 && fraction > maxFraction) {
        newFull = index;
        maxFraction = fraction;
      }
    });

    if (!_setsEqual(newPartial, partiallyVisible.value)) {
      partiallyVisible.value = newPartial;
    }
    if (newFull != fullyVisible.value) {
      fullyVisible.value = newFull;
    }
  }

  bool _setsEqual(Set<int> a, Set<int> b) =>
      a.length == b.length && a.containsAll(b);
}
