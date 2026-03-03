import 'dart:async';

import 'package:shelf/shelf.dart';

/// Relative priority of a manifest download inside the proxy isolate.
///
/// The isolate's priority queue processes [playing] requests before
/// [prewarming] requests so that the active player is never starved by
/// background pre-warm traffic.
enum ManifestPriority {
  /// The manifest is needed immediately — the associated player is active.
  playing,

  /// The manifest is being fetched ahead of time for a post the user may
  /// scroll to shortly.
  prewarming,
}

/// A pending manifest download ticket held in the proxy isolate's priority queue.
///
/// [BackgroundEngine] posts a [ManifestRequest]-equivalent message over the
/// isolate `SendPort`, and the isolate reconstructs it into a lightweight
/// record that drives the priority queue. The [completer] is resolved once
/// the Dio response is received (or an error terminates the request).
///
/// [isExpired] guards against stale tickets that accumulated while the network
/// was offline — any request older than 3 seconds is dropped without execution
/// so the queue doesn't fill with dead work.
class ManifestRequest {
  /// The post / tweet identifier whose manifest is being fetched.
  final String id;

  /// Queue priority — [ManifestPriority.playing] is dequeued first.
  final ManifestPriority priority;

  /// Timestamp of construction, used by [isExpired].
  final DateTime createdAt;

  /// Resolved with the shelf [Response] on success.
  final Completer<Response> completer;

  ManifestRequest({
    required this.id,
    required this.priority,
    required this.completer,
  }) : createdAt = DateTime.now();

  /// Returns `true` if more than 3 000 ms have elapsed since this request was
  /// created. Stale requests are removed from the queue without fetching.
  bool get isExpired =>
      DateTime.now().difference(createdAt).inMilliseconds > 3000;
}
