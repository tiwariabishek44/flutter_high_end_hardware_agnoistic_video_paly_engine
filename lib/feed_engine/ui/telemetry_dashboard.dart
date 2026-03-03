/// Developer telemetry HUD displayed at the bottom of [FeedScreen].
///
/// Toggled via the bug-report icon in the AppBar.  Subscribes to
/// [Telemetry.instance.stats] — a [ValueNotifier] that updates at most once
/// per frame — and renders a compact monospace grid of engine metrics.
///
/// Metrics displayed:
///   Row 1 : PROXY status · RAM · bandwidth · active downloads
///   Row 2 : TTFF · last manifest latency · last segment latency · crossfade
///   Row 3 : disk hits · network hits · buffering events · net errors · engine errors
///   Row 4 : scroll state · velocity · deferred assigns · disk usage
///   Row 5 : pipeline label + progress bar · current disk ID
///   Row 6 : pool slot map · pool size · registry · window · network state · app state
library feed_engine.ui.telemetry_dashboard;

import 'package:flutter/material.dart';

import '../core/telemetry.dart';
import '../config/telemetry_keys.dart';

/// Full-width collapsible telemetry HUD for development builds.
///
/// The class name is intentionally public so [FeedScreen] can import it
/// without relying on a private symbol.
class TelemetryDashboard extends StatelessWidget {
  const TelemetryDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: Telemetry.instance.stats,
      builder: (context, stats, _) {
        final proxyColor = stats[TelemetryKeys.proxyStatus] == 'ALIVE'
            ? Colors.greenAccent
            : stats[TelemetryKeys.proxyStatus] == 'DEAD'
                ? Colors.redAccent
                : Colors.orangeAccent;

        return Container(
          width: double.infinity,
          color: const Color(0xFF0D1117),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Row 1 — proxy · RAM · bandwidth · active downloads
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    StatChip(
                      label: 'PROXY',
                      value: stats[TelemetryKeys.proxyStatus] ?? '-',
                      color: proxyColor,
                    ),
                    StatChip(
                      label: 'RAM',
                      value: '${stats[TelemetryKeys.ramMb]} MB',
                      color: Colors.blueAccent,
                    ),
                    StatChip(
                      label: 'BW',
                      value: '${stats[TelemetryKeys.bandwidthKbps]} kbps',
                      color: Colors.cyanAccent,
                    ),
                    StatChip(
                      label: 'DL',
                      value: '${stats[TelemetryKeys.activeDownloads]}',
                      color: Colors.purpleAccent,
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // Row 2 — TTFF · manifest · segment · crossfade
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    StatChip(
                      label: 'TTFF',
                      value: stats[TelemetryKeys.lastTtff] ?? '-',
                      color: Colors.greenAccent,
                    ),
                    StatChip(
                      label: 'MANIFEST',
                      value: stats[TelemetryKeys.lastManifestMs] ?? '-',
                      color: Colors.orangeAccent,
                    ),
                    StatChip(
                      label: 'SEGMENT',
                      value: stats[TelemetryKeys.lastSegmentMs] ?? '-',
                      color: Colors.orangeAccent,
                    ),
                    StatChip(
                      label: 'CROSSFADE',
                      value: stats[TelemetryKeys.crossfadeMs] ?? '-',
                      color: Colors.greenAccent,
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // Row 3 — disk hits · net hits · buffering · net errors · engine errors
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    StatChip(
                      label: 'DISK HIT',
                      value: stats[TelemetryKeys.diskHits] ?? '0',
                      color: Colors.tealAccent,
                    ),
                    StatChip(
                      label: 'NET HIT',
                      value: stats[TelemetryKeys.networkHits] ?? '0',
                      color: Colors.tealAccent,
                    ),
                    StatChip(
                      label: 'BUFFER',
                      value: stats[TelemetryKeys.bufferingEvents] ?? '0',
                      color: Colors.yellowAccent,
                    ),
                    StatChip(
                      label: 'NET ERR',
                      value: stats[TelemetryKeys.networkErrors] ?? '0',
                      color: Colors.orangeAccent,
                    ),
                    StatChip(
                      label: 'ENG ERR',
                      value: stats[TelemetryKeys.engineErrors] ?? '0',
                      color: Colors.redAccent,
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // Row 4 — scroll state · velocity · deferred · disk size
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    StatChip(
                      label: 'SCROLL',
                      value: stats[TelemetryKeys.scrollState] ?? 'SETTLED',
                      color:
                          _scrollStateColor(stats[TelemetryKeys.scrollState]),
                    ),
                    StatChip(
                      label: 'VEL',
                      value: '${stats[TelemetryKeys.scrollVelocity]} px/s',
                      color: Colors.white54,
                    ),
                    StatChip(
                      label: 'DEFERRED',
                      value: stats[TelemetryKeys.scrollDeferred] ?? '0',
                      color: Colors.white54,
                    ),
                    StatChip(
                      label: 'DISK',
                      value: '${stats[TelemetryKeys.diskSizeMb]}MB',
                      color: Colors.orangeAccent,
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // Row 5 — pipeline label + bar / disk ID
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          StatChip(
                            label: 'PIPELINE',
                            value:
                                stats[TelemetryKeys.pipelineStatus] ?? 'IDLE',
                            color: Colors.blueAccent,
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: (double.tryParse(
                                        (stats[TelemetryKeys
                                                    .pipelineProgress] ??
                                                '0')
                                            .replaceAll('%', ''),
                                      ) ??
                                      0) /
                                  100,
                              backgroundColor: Colors.white10,
                              color: Colors.greenAccent,
                              minHeight: 4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      flex: 2,
                      child: StatChip(
                        label: 'DISK ID',
                        value: stats[TelemetryKeys.currentDiskId] ?? '-',
                        color: Colors.orangeAccent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Row 6 — pool slot map + size
                Row(children: [
                  Text(
                    'POOL: ${stats[TelemetryKeys.poolSlots]}',
                    style: const TextStyle(
                      color: Colors.greenAccent,
                      fontSize: 9,
                      fontFamily: 'monospace',
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(width: 8),
                  StatChip(
                    label: 'POOL SIZE',
                    value: stats[TelemetryKeys.poolSize] ?? '?',
                    color: Colors.purpleAccent,
                  ),
                ]),

                // Row 7 — registry · window · network · app lifecycle
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    StatChip(
                      label: 'REGISTRY',
                      value: stats[TelemetryKeys.registrySize] ?? '0/500',
                      color: Colors.tealAccent,
                    ),
                    StatChip(
                      label: 'WINDOW',
                      value: stats[TelemetryKeys.feedWindowSize] ?? '-',
                      color: Colors.cyanAccent,
                    ),
                    StatChip(
                      label: 'NET',
                      value: stats[TelemetryKeys.networkState] ?? '-',
                      color: Colors.greenAccent,
                    ),
                    StatChip(
                      label: 'APP',
                      value: stats[TelemetryKeys.appState] ?? '-',
                      color: Colors.blueAccent,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Color _scrollStateColor(String? state) {
    switch (state) {
      case 'FLING':
        return Colors.redAccent;
      case 'BROWSE':
        return Colors.yellowAccent;
      default:
        return Colors.greenAccent;
    }
  }
}

/// A two-line label/value chip used throughout [TelemetryDashboard].
///
/// [label] is rendered in a muted uppercase style; [value] in a bold
/// monospace style coloured by [color].
class StatChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const StatChip({
    super.key,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Colors.white38,
            fontSize: 8,
            letterSpacing: 0.5,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 10,
            fontWeight: FontWeight.bold,
            fontFamily: 'monospace',
          ),
        ),
      ],
    );
  }
}
