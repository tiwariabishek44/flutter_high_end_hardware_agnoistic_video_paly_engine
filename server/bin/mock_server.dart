// import 'dart:io';

// import 'package:args/args.dart';
//  import 'package:shelf/shelf.dart';
// import 'package:shelf/shelf_io.dart' as shelf_io;

// Future<void> main(List<String> args) async {
//   final parser = ArgParser()
//     ..addOption(
//       'port',
//       abbr: 'p',
//       defaultsTo: '8080',
//       help: 'Port to listen on.',
//     )
//     ..addOption(
//       'host',
//       abbr: 'h',
//       defaultsTo: 'localhost',
//       help: 'Host/interface to bind to.',
//     )
//     ..addFlag(
//       'help',
//       negatable: false,
//       help: 'Show this help.',
//     );

//   final result = parser.parse(args);

//   if (result['help'] as bool) {
//     stdout.writeln('Feed Mock Server\n');
//     stdout.writeln(parser.usage);
//     exit(0);
//   }

//   final port = int.parse(result['port'] as String);
//   final host = result['host'] as String;

//   final handler = FeedHandler();

//   final pipeline = const Pipeline()
//       .addMiddleware(logRequests())
//       .addMiddleware(_corsMiddleware())
//       .addHandler(handler.router.call);

//   final server = await shelf_io.serve(pipeline, host, port);
//   server.autoCompress = true;

//   stdout.writeln(
//       '✅ Feed mock server running at http://${server.address.host}:${server.port}');
//   stdout.writeln(
//       '   GET http://${server.address.host}:${server.port}/api/feed?limit=20');
//   stdout.writeln('   GET http://${server.address.host}:${server.port}/health');
//   stdout.writeln('\nPress Ctrl+C to stop.\n');

//   // Keep running until killed.
//   await ProcessSignal.sigint.watch().first;
//   stdout.writeln('\nShutting down...');
//   await server.close(force: false);
//   exit(0);
// }

// /// Adds CORS headers so the Flutter web target can reach the mock server.
// Middleware _corsMiddleware() {
//   return (Handler handler) {
//     return (Request request) async {
//       if (request.method == 'OPTIONS') {
//         return Response.ok(
//           '',
//           headers: const {
//             'Access-Control-Allow-Origin': '*',
//             'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
//             'Access-Control-Allow-Headers': 'Content-Type, Authorization',
//           },
//         );
//       }
//       final response = await handler(request);
//       return response.change(headers: const {
//         'Access-Control-Allow-Origin': '*',
//       });
//     };
//   };
// }
