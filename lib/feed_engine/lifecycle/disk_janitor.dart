import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../core/telemetry.dart';
import '../config/cache_config.dart';

/// Performs disk-level maintenance on the HLS segment cache.
///
/// [DiskJanitor] is purely static — it has no instance state. It is called
/// from [SplashScreen] during engine boot for the cold-start sweep.
///
/// ## Cold-start sweep ([runStartupClean])
///
/// Executed once before the feed is shown. It:
/// 1. Deletes all leftover `.tmp` files from interrupted downloads (safe to
///    delete — they were never atomically renamed to the final path).
/// 2. Enforces [CacheConfig.maxCacheBytes] on the remaining `.ts` files by
///    deleting the oldest files (by last-modified time) until the total is
///    within budget.
///
/// ## Runtime cap (proxy isolate side)
///
/// The proxy isolate runs its own cap enforcement after every segment write
/// (see `_enforceRuntimeCap` in `proxy_isolate.dart`). [DiskJanitor] is only
/// for the cold-start path — once the feed is running, the isolate manages
/// its own budget.
class DiskJanitor {
  DiskJanitor._();

  /// Runs the startup cleanup sweep.
  ///
  /// Deletes `.tmp` leftover files and enforces [CacheConfig.maxCacheBytes]
  /// on `.ts` files. Safe to call even if the cache directory does not exist
  /// yet (returns immediately).
  static Future<void> runStartupClean() async {
    final tmpDir = await getTemporaryDirectory();
    final cacheDir = Directory('${tmpDir.path}/hls_v6_isolate');

    if (!cacheDir.existsSync()) {
      Telemetry.instance.log('JANITOR', '📁 No cache dir yet — skipping');
      return;
    }

    final files = cacheDir.listSync().whereType<File>().toList();

    // Step 1: Delete all leftover .tmp files from crashed downloads.
    int tmpDeleted = 0;
    int bytesFreed = 0;
    for (final file in files) {
      if (file.path.endsWith('.tmp')) {
        try {
          bytesFreed += file.lengthSync();
          file.deleteSync();
          tmpDeleted++;
        } catch (_) {}
      }
    }

    Telemetry.instance.log(
      'JANITOR',
      '🧹 Startup: deleted $tmpDeleted .tmp files '
          '(${(bytesFreed / 1024).toStringAsFixed(1)} KB freed)',
    );

    // Step 2: Enforce the cache cap on remaining .ts files.
    await _enforceCap(cacheDir);
  }

  static Future<void> _enforceCap(Directory cacheDir) async {
    final tsFiles = cacheDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.ts'))
        .toList();

    int totalBytes = 0;
    for (final f in tsFiles) {
      try {
        totalBytes += f.lengthSync();
      } catch (_) {}
    }

    final totalMb = (totalBytes / 1024 / 1024).toStringAsFixed(1);
    if (totalBytes <= CacheConfig.maxCacheBytes) {
      Telemetry.instance.log('JANITOR', '✅ Cache OK: ${totalMb}MB / 150MB');
      return;
    }

    // Sort oldest-modified first.
    tsFiles.sort((a, b) {
      try {
        return a.lastModifiedSync().compareTo(b.lastModifiedSync());
      } catch (_) {
        return 0;
      }
    });

    int deletedBytes = 0;
    int deletedCount = 0;
    for (final file in tsFiles) {
      if (totalBytes - deletedBytes <= CacheConfig.maxCacheBytes) break;
      try {
        deletedBytes += file.lengthSync();
        file.deleteSync();
        deletedCount++;
        // Yield every 5 deletions to avoid blocking the event loop.
        if (deletedCount % 5 == 0) await Future.delayed(Duration.zero);
      } catch (_) {}
    }

    Telemetry.instance.log(
      'JANITOR',
      '✂️ Cap enforced: deleted $deletedCount files, '
          'freed ${(deletedBytes / 1024 / 1024).toStringAsFixed(1)}MB',
    );
  }
}
