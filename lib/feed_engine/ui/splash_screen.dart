/// App entry point widget shown for at least 4 seconds while the engine boots.
///
/// Boot sequence (executed in [_runEngineBoot]):
///   1. [DiskJanitor.runStartupClean] — removes stale `.tmp` files and
///      enforces the 150 MB cache cap before any network activity.
///   2. [BackgroundEngine.start] + [BackgroundEngine.ready] — spawns the
///      Dart isolate, opens the shelf HTTP proxy, waits for the port signal.
///   3. Video registration loop — 200 [VideoPayload] entries (cycling the 6
///      seed payloads in [testFeed]) are registered with the engine's registry.
///   4. [VideoScout.initialStaggeredLoad] — triggers the first ±10-window
///      preload so segment data is warm before the feed appears.
///
/// After boot completes the screen waits for the remaining time in the 4-second
/// minimum, then issues a [MaterialPageRoute] replacement to [FeedScreen].
library feed_engine.ui.splash_screen;

import 'package:flutter/material.dart';

import '../lifecycle/disk_janitor.dart';
import '../core/background_engine.dart';
import '../feed/video_scout.dart';
import '../models/video_payload.dart';
import '../core/telemetry.dart';
import '../data/test_feed.dart';
import 'feed_screen.dart';

/// Minimum-duration splash that boots the background engine in parallel.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String _statusText = 'INITIALISING ENGINE...';

  @override
  void initState() {
    super.initState();
    _initializeApp();
  }

  // ── Boot orchestration ────────────────────────────────────────────────────

  Future<void> _initializeApp() async {
    _setStatus('STARTING ISOLATE CORE...');
    final List<VideoPayload> feed = await _runEngineBoot();

    // Enforce a minimum 4-second splash even if boot was faster.
    await Future.delayed(const Duration(seconds: 4));

    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => FeedScreen(initialFeed: feed)),
      );
    }
  }

  void _setStatus(String msg) {
    if (mounted) setState(() => _statusText = msg);
    Telemetry.instance.log('SPLASH', msg);
  }

  /// Runs all engine boot steps and returns the registered [VideoPayload] list.
  Future<List<VideoPayload>> _runEngineBoot() async {
    // Step 1 — purge stale cache files before any network activity.
    _setStatus('CLEANING CACHE...');
    await DiskJanitor.runStartupClean();

    // Step 2 — spawn the isolate and wait for the shelf proxy to open.
    _setStatus('STARTING ISOLATE CORE...');
    await BackgroundEngine.instance.start();
    await BackgroundEngine.instance.ready;

    // Step 3 — register 200 video entries (cycling the 6 testFeed seeds).
    _setStatus('REGISTERING FEED TO ISOLATE...');
    final List<VideoPayload> feed = [];
    for (int i = 0; i < 200; i++) {
      final b = testFeed[i % testFeed.length];
      final v = VideoPayload(
        tweetId: 'tweet_$i',
        targetChunklistUrl: b.targetChunklistUrl,
        firstSegmentUrl: b.firstSegmentUrl,
        manifestContentBase64: b.manifestContentBase64,
        thumbnailUrl: b.thumbnailUrl,
      );
      feed.add(v);
      BackgroundEngine.instance.registerVideo(v);
    }

    // Step 4 — prime the ±10-entry preload window.
    _setStatus('LOADING CACHE WINDOW...');
    VideoScout.instance.setPayloads(feed);
    await VideoScout.instance.initialStaggeredLoad();

    _setStatus('READY ✅');
    return feed;
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'VIDEO ENGINE',
              style: TextStyle(
                color: Colors.blueAccent,
                fontSize: 24,
                fontWeight: FontWeight.bold,
                letterSpacing: 4,
              ),
            ),
            const SizedBox(height: 20),
            const CircularProgressIndicator(
              color: Colors.blueAccent,
              strokeWidth: 2,
            ),
            const SizedBox(height: 16),
            Text(
              _statusText,
              style: const TextStyle(
                color: Colors.black54,
                fontSize: 11,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
