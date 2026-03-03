# Diff Details

Date : 2026-03-02 16:53:12

Directory /home/master-x/Desktop/update/app and lib url video play/url_video_play/lib

Total : 44 files,  1232 codes, 1030 comments, 352 blanks, all 2614 lines

[Summary](results.md) / [Details](details.md) / [Diff Summary](diff.md) / Diff Details

## Files
| filename | language | code | comment | blank | total |
| :--- | :--- | ---: | ---: | ---: | ---: |
| [lib/appcontainer.dart](/lib/appcontainer.dart) | Dart | 0 | 0 | -1 | -1 |
| [lib/feed\_engine/ARCHITECTURE.md](/lib/feed_engine/ARCHITECTURE.md) | Markdown | 249 | 0 | 56 | 305 |
| [lib/feed\_engine/config/cache\_config.dart](/lib/feed_engine/config/cache_config.dart) | Dart | 3 | 17 | 1 | 21 |
| [lib/feed\_engine/config/feed\_config.dart](/lib/feed_engine/config/feed_config.dart) | Dart | 5 | 18 | 3 | 26 |
| [lib/feed\_engine/config/lifecycle\_config.dart](/lib/feed_engine/config/lifecycle_config.dart) | Dart | 6 | 25 | 4 | 35 |
| [lib/feed\_engine/config/network\_config.dart](/lib/feed_engine/config/network_config.dart) | Dart | 7 | 21 | 5 | 33 |
| [lib/feed\_engine/config/pool\_config.dart](/lib/feed_engine/config/pool_config.dart) | Dart | 6 | 21 | 4 | 31 |
| [lib/feed\_engine/config/registry\_config.dart](/lib/feed_engine/config/registry_config.dart) | Dart | 4 | 20 | 2 | 26 |
| [lib/feed\_engine/config/scroll\_config.dart](/lib/feed_engine/config/scroll_config.dart) | Dart | 8 | 18 | 3 | 29 |
| [lib/feed\_engine/config/telemetry\_keys.dart](/lib/feed_engine/config/telemetry_keys.dart) | Dart | 34 | 46 | 42 | 122 |
| [lib/feed\_engine/core/background\_engine.dart](/lib/feed_engine/core/background_engine.dart) | Dart | 334 | 63 | 62 | 459 |
| [lib/feed\_engine/core/device\_ram\_tier.dart](/lib/feed_engine/core/device_ram_tier.dart) | Dart | 27 | 25 | 3 | 55 |
| [lib/feed\_engine/core/proxy\_isolate.dart](/lib/feed_engine/core/proxy_isolate.dart) | Dart | 417 | 85 | 57 | 559 |
| [lib/feed\_engine/core/proxy\_readiness\_gate.dart](/lib/feed_engine/core/proxy_readiness_gate.dart) | Dart | 11 | 19 | 6 | 36 |
| [lib/feed\_engine/core/telemetry.dart](/lib/feed_engine/core/telemetry.dart) | Dart | 88 | 59 | 20 | 167 |
| [lib/feed\_engine/core/video\_pool\_manager.dart](/lib/feed_engine/core/video_pool_manager.dart) | Dart | 255 | 74 | 59 | 388 |
| [lib/feed\_engine/data/test\_feed.dart](/lib/feed_engine/data/test_feed.dart) | Dart | 70 | 6 | 3 | 79 |
| [lib/feed\_engine/feed/assignment\_bus.dart](/lib/feed_engine/feed/assignment_bus.dart) | Dart | 10 | 21 | 4 | 35 |
| [lib/feed\_engine/feed/video\_scout.dart](/lib/feed_engine/feed/video_scout.dart) | Dart | 31 | 25 | 10 | 66 |
| [lib/feed\_engine/feed/windowed\_feed\_source.dart](/lib/feed_engine/feed/windowed_feed_source.dart) | Dart | 153 | 47 | 26 | 226 |
| [lib/feed\_engine/feed\_engine.dart](/lib/feed_engine/feed_engine.dart) | Dart | 35 | 46 | 9 | 90 |
| [lib/feed\_engine/lifecycle/app\_lifecycle\_manager.dart](/lib/feed_engine/lifecycle/app_lifecycle_manager.dart) | Dart | 82 | 43 | 18 | 143 |
| [lib/feed\_engine/lifecycle/disk\_janitor.dart](/lib/feed_engine/lifecycle/disk_janitor.dart) | Dart | 75 | 29 | 16 | 120 |
| [lib/feed\_engine/lifecycle/network\_monitor.dart](/lib/feed_engine/lifecycle/network_monitor.dart) | Dart | 70 | 42 | 16 | 128 |
| [lib/feed\_engine/models/feed\_post.dart](/lib/feed_engine/models/feed_post.dart) | Dart | 30 | 33 | 16 | 79 |
| [lib/feed\_engine/models/manifest\_request.dart](/lib/feed_engine/models/manifest_request.dart) | Dart | 19 | 24 | 10 | 53 |
| [lib/feed\_engine/models/video\_payload.dart](/lib/feed_engine/models/video_payload.dart) | Dart | 14 | 24 | 6 | 44 |
| [lib/feed\_engine/scroll/card\_visibility\_bus.dart](/lib/feed_engine/scroll/card_visibility_bus.dart) | Dart | 55 | 45 | 17 | 117 |
| [lib/feed\_engine/scroll/scroll\_bus.dart](/lib/feed_engine/scroll/scroll_bus.dart) | Dart | 36 | 31 | 10 | 77 |
| [lib/feed\_engine/scroll/scroll\_intent\_detector.dart](/lib/feed_engine/scroll/scroll_intent_detector.dart) | Dart | 13 | 33 | 8 | 54 |
| [lib/feed\_engine/ui/feed\_screen.dart](/lib/feed_engine/ui/feed_screen.dart) | Dart | 225 | 44 | 42 | 311 |
| [lib/feed\_engine/ui/post\_widget.dart](/lib/feed_engine/ui/post_widget.dart) | Dart | 164 | 23 | 12 | 199 |
| [lib/feed\_engine/ui/splash\_screen.dart](/lib/feed_engine/ui/splash_screen.dart) | Dart | 99 | 23 | 18 | 140 |
| [lib/feed\_engine/ui/telemetry\_dashboard.dart](/lib/feed_engine/ui/telemetry_dashboard.dart) | Dart | 277 | 28 | 16 | 321 |
| [lib/feed\_engine/ui/video\_card.dart](/lib/feed_engine/ui/video_card.dart) | Dart | 302 | 58 | 49 | 409 |
| [lib/feed\_engine/ui/video\_detail\_overlay.dart](/lib/feed_engine/ui/video_detail_overlay.dart) | Dart | 219 | 17 | 19 | 255 |
| [lib/feed\_engine/ui/video\_detail\_screen.dart](/lib/feed_engine/ui/video_detail_screen.dart) | Dart | 155 | 21 | 12 | 188 |
| [lib/feed\_engine/ui/video\_overlay.dart](/lib/feed_engine/ui/video_overlay.dart) | Dart | 98 | 18 | 13 | 129 |
| [lib/feed\_view\_model.dart](/lib/feed_view_model.dart) | Dart | -156 | -28 | -41 | -225 |
| [lib/hls\_proxy\_service.dart](/lib/hls_proxy_service.dart) | Dart | 0 | 0 | -1 | -1 |
| [lib/interface.dart](/lib/interface.dart) | Dart | 0 | 0 | -1 | -1 |
| [lib/main.dart](/lib/main.dart) | Dart | -2,298 | -134 | -279 | -2,711 |
| [lib/telemetry\_event.dart](/lib/telemetry_event.dart) | Dart | 0 | 0 | -1 | -1 |
| [lib/video\_pool.dart](/lib/video_pool.dart) | Dart | 0 | 0 | -1 | -1 |

[Summary](results.md) / [Details](details.md) / [Diff Summary](diff.md) / Diff Details