import 'dart:math';

/// Deterministic feed item generator.
/// Given the same [totalItems] and item index, always produces the same item —
/// making test runs reproducible and CI diffs predictable.

const List<String> _hlsStreams = [
  'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
  'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_ts/master.m3u8',
  'https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8',
  'https://cdn.jwplayer.com/manifests/pZxWPRg4.m3u8',
];

const List<String> _authorNames = [
  'Alice Johnson', 'Bob Smith', 'Carol White', 'Dave Brown', 'Eve Davis',
  'Frank Miller', 'Grace Wilson', 'Henry Moore', 'Iris Taylor', 'Jack Anderson',
  'Karen Thomas', 'Leo Jackson', 'Mia Harris', 'Noah Martin', 'Olivia Garcia',
  'Paul Martinez', 'Quinn Robinson', 'Rachel Clark', 'Sam Lewis', 'Tina Lee',
];

const List<String> _sampleTexts = [
  'Just shipped a major performance improvement to the feed algorithm. 60fps on budget devices! 🚀',
  'Interesting study: users engage 3x more with video content vs static images in social feeds.',
  'Hot take: cursor-based pagination is always better than offset pagination at scale. Fight me.',
  'Rebuilt the entire image pipeline using LRU eviction + decode-at-display-resolution. Memory is down 40%.',
  'Threading model matters. One decoder at a time = stable memory. Multiple decoders = OOM lottery.',
  'The key to smooth scrolling is not about adding more RAM. It\'s about releasing resources you\'re not using.',
  'HLS adaptive bitrate is underrated for mobile. Start low, ramp up. No buffering spinners.',
  'Viewport-aware autoplay is a UX superpower. Only plays what you\'re watching. Battery-friendly too.',
  'Clean architecture saves you at 3am when a hotfix is due. Domain stays pure. Data layer adapts.',
  'Dart sealed classes + exhaustive switch = zero runtime type errors. The pattern matcher is your friend.',
  'Riverpod autodispose is the best lifecycle manager for mobile apps. No explicit dispose() nightmares.',
  'Building a feed at 100k MAU? Profile first. Optimize after. The profiler never lies.',
  'Flutter\'s SliverList with a custom delegate gives you surgical control over item lifecycle.',
  'Object pool pattern for video controllers: max 3 active. LRU evict. Zero leaks. 100% reuse.',
  'Shimmer placeholders aren\'t just pretty. They reduce perceived latency by 200ms in user studies.',
  'Pagination threshold at 80% scroll depth = silky infinite scroll. No loading gaps.',
  'Blurhash previews load in microseconds. Your users barely notice the transition to the full image.',
  'App lifecycle hooks + video controller pool = no ghost decoders running in the background.',
  'Frame budget monitoring in production: log every frame >16ms. Jank is the enemy of retention.',
  'The feed engine is the heart of any social app. Get it right and everything else is details.',
];

const List<String> _captions = [
  'Beautiful sunset today 🌅',
  'New video post — check it out!',
  'From today\'s conference 📸',
  'Behind the scenes 🎬',
  'This view never gets old 🏔️',
  'Making memories ✨',
  'Live from the event 🎤',
  'Quick tip in today\'s video',
  'Worth watching till the end',
];

const List<int> _imageSizes = [800, 1080, 1200, 1920];
const List<double> _aspectRatios = [1.0, 4 / 3, 16 / 9, 9 / 16, 3 / 4];

/// Total feed items the server holds (200+).
const int kTotalItems = 240;

/// Returns a JSON-serializable map for feed item at absolute [index] (0-based).
Map<String, dynamic> generateFeedItem(int index) {
  final rng = Random(index); // fixed seed per index = deterministic

  // Distribution: 40% text, 30% image, 30% video
  final bucket = index % 10;
  final String type;
  if (bucket < 4) {
    type = 'text';
  } else if (bucket < 7) {
    type = 'image';
  } else {
    type = 'video';
  }

  final authorIndex = rng.nextInt(_authorNames.length);
  final authorName = _authorNames[authorIndex];
  final authorHandle = '@${authorName.split(' ').first.toLowerCase()}${authorIndex + 100}';
  final createdAt = DateTime.utc(2026, 1, 1)
      .subtract(Duration(minutes: index * 37 + rng.nextInt(60)))
      .toIso8601String();

  final base = <String, dynamic>{
    'id': 'item_${index.toString().padLeft(4, '0')}',
    'type': type,
    'author_id': 'user_${(authorIndex + 1).toString().padLeft(3, '0')}',
    'author_name': authorName,
    'author_handle': authorHandle,
    'author_avatar_url': 'https://i.pravatar.cc/150?img=${(authorIndex % 70) + 1}',
    'created_at': createdAt,
    'like_count': rng.nextInt(50000),
    'reply_count': rng.nextInt(5000),
    'repost_count': rng.nextInt(10000),
  };

  switch (type) {
    case 'text':
      base['text'] = _sampleTexts[index % _sampleTexts.length];

    case 'image':
      final width = _imageSizes[rng.nextInt(_imageSizes.length)];
      final ar = _aspectRatios[rng.nextInt(_aspectRatios.length)];
      final height = (width / ar).round();
      final seed = index + 1000;
      base['image_url'] = 'https://picsum.photos/seed/$seed/$width/$height';
      base['image_width'] = width;
      base['image_height'] = height;
      base['blurhash'] = 'L6PZfSjE.AyE_3t7t7R*';
      base['caption'] = _captions[rng.nextInt(_captions.length - 1)];

    case 'video':
      final hlsUrl = _hlsStreams[index % _hlsStreams.length];
      final thumbSeed = index + 2000;
      base['video_url'] = hlsUrl;
      base['thumbnail_url'] = 'https://picsum.photos/seed/$thumbSeed/1280/720';
      base['video_width'] = 1280;
      base['video_height'] = 720;
      base['duration_seconds'] = 30 + rng.nextInt(270); // 30s–5min
      base['caption'] = _captions[rng.nextInt(_captions.length - 1)];
  }

  return base;
}

/// Returns a full list of all [kTotalItems] feed items (pre-generated).
List<Map<String, dynamic>> get allFeedItems =>
    List.generate(kTotalItems, generateFeedItem);
