import 'package:flutter/foundation.dart';

/// A lightweight notification bus that signals when a [VideoPoolManager] slot
/// has been assigned to a specific tweet ID.
///
/// [VideoCard] listens to this bus so that it knows when the binding it
/// requested has completed and it can finalise the [VideoController] swap.
/// Without this bus, the card would have to poll [VideoPoolManager.getController]
/// on every build, incurring unnecessary work.
///
/// Usage pattern:
/// ```dart
/// AssignmentBus.instance.addListener(_onAssignment);
/// // In listener:
/// if (AssignmentBus.instance.lastAssignedId == widget.payload.tweetId) {
///   // controller is now available
/// }
/// ```
class AssignmentBus extends ChangeNotifier {
  static final AssignmentBus instance = AssignmentBus._();
  AssignmentBus._();

  /// The tweet ID most recently assigned to a player slot.
  String? lastAssignedId;

  /// Notifies all listeners that [tweetId] has been bound to a player slot.
  ///
  /// Called by [VideoPoolManager._processBindQueue] immediately after the
  /// [Media] URL is opened on the assigned [Player].
  void notifyAssignment(String tweetId) {
    lastAssignedId = tweetId;
    notifyListeners();
  }
}
