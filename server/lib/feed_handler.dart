// import 'dart:async';
// import 'dart:convert';
// import 'dart:math';

// import 'package:shelf/shelf.dart';
// import 'package:shelf_router/shelf_router.dart';

// import 'feed_generator.dart';

// /// HTTP handler for the `/api/feed` endpoint.
// ///
// /// Supports:
// /// - `GET /api/feed?cursor=X&limit=Y`
// /// - Cursor = base64-encoded integer offset into [allFeedItems]
// /// - Simulated latency: 200–500ms
// /// - Simulated errors: ~5% random 500 responses
// final class FeedHandler {
//   FeedHandler() {
//     _items = allFeedItems;
//   }

//   late final List<Map<String, dynamic>> _items;
//   final _rng = Random();

//   static const double _errorRate = 0.05; // 5% error injection
//   static const int _minLatencyMs = 200;
//   static const int _maxLatencyMs = 500;

//   Router get router {
//     final r = Router();
//     r.get('/api/feed', _handleGetFeed);
//     r.get('/health', _handleHealth);
//     return r;
//   }

//   Future<Response> _handleGetFeed(Request request) async {
//     // Simulate network latency.
//     final latency = _minLatencyMs + _rng.nextInt(_maxLatencyMs - _minLatencyMs);
//     await Future<void>.delayed(Duration(milliseconds: latency));

//     // Simulate random server errors.
//     if (_rng.nextDouble() < _errorRate) {
//       return _jsonResponse(
//         {'error': 'Internal server error (simulated)', 'code': 500},
//         statusCode: 500,
//       );
//     }

//     // Parse query parameters.
//     final params = request.url.queryParameters;
//     final limitRaw = int.tryParse(params['limit'] ?? '20') ?? 20;
//     final limit = limitRaw.clamp(1, 50);
//     final cursorRaw = params['cursor'];

//     int offset;
//     try {
//       offset = cursorRaw != null
//           ? int.parse(utf8.decode(base64Url.decode(cursorRaw)))
//           : 0;
//     } catch (_) {
//       return _jsonResponse(
//         {'error': 'Invalid cursor', 'code': 400},
//         statusCode: 400,
//       );
//     }

//     if (offset < 0 || offset > _items.length) {
//       return _jsonResponse(
//         {'error': 'Cursor out of range', 'code': 400},
//         statusCode: 400,
//       );
//     }

//     final end = (offset + limit).clamp(0, _items.length);
//     final pageItems = _items.sublist(offset, end);
//     final nextOffset = end;
//     final hasMore = nextOffset < _items.length;
//     final nextCursor = hasMore
//         ? base64Url.encode(utf8.encode(nextOffset.toString()))
//         : null;

//     final body = <String, dynamic>{
//       'items': pageItems,
//       'next_cursor': nextCursor,
//       'has_more': hasMore,
//       'total': _items.length,
//       'offset': offset,
//       'count': pageItems.length,
//     };

//     return _jsonResponse(body);
//   }

//   Response _handleHealth(Request request) =>
//       _jsonResponse({'status': 'ok', 'items': _items.length});

//   Response _jsonResponse(
//     Map<String, dynamic> body, {
//     int statusCode = 200,
//   }) =>
//       Response(
//         statusCode,
//         body: jsonEncode(body),
//         headers: const {
//           'Content-Type': 'application/json; charset=utf-8',
//           'Access-Control-Allow-Origin': '*',
//         },
//       );
// }
