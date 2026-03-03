/// All engine logic lives in [lib/feed_engine/].
/// This file only wires the platform bindings and launches [SplashScreen].
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'feed_engine/core/telemetry.dart';
import 'feed_engine/core/video_pool_manager.dart';
import 'feed_engine/ui/splash_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  Telemetry.instance.init();
  VideoPoolManager.instance.init();
  runApp(
    const MaterialApp(home: SplashScreen(), debugShowCheckedModeBanner: false),
  );
}
