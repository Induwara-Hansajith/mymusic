import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mymusic_mobile/models/lyrics.dart';
import 'package:mymusic_mobile/models/track.dart';
import 'package:mymusic_mobile/providers/library_provider.dart';
import 'package:mymusic_mobile/providers/player_provider.dart';
import 'package:mymusic_mobile/providers/search_provider.dart';
import 'package:mymusic_mobile/providers/theme_provider.dart';
import 'package:mymusic_mobile/services/dynamic_lyrics_config.dart';
import 'package:mymusic_mobile/services/storage_service.dart';
import 'package:mymusic_mobile/ui/screens/main_screen.dart';
import 'package:mymusic_mobile/ui/widgets/aurora_backdrop.dart';
import 'package:mymusic_mobile/ui/widgets/desktop_widgets.dart';
import 'package:mymusic_mobile/ui/widgets/dynamic_lyrics_studio_v5.dart';
import 'package:mymusic_mobile/ui/widgets/glass_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().init();
  });

  testWidgets('Scrolling GlassCard & GlassContainer surfaces omit heavy BackdropFilter blurs by default', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LibraryProvider()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => PlayerProvider()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              children: const [
                GlassCard(child: Text('Card 1')),
                GlassContainer(child: Text('Container 1')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('Card 1'), findsOneWidget);
    expect(find.text('Container 1'), findsOneWidget);
  });

  testWidgets('AuroraBackdrop animates 60 frames with zero child rebuilds via RepaintBoundary', (
    WidgetTester tester,
  ) async {
    int childBuildCount = 0;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LibraryProvider()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => PlayerProvider()),
        ],
        child: MaterialApp(
          home: AuroraBackdrop(
            child: Builder(
              builder: (_) {
                childBuildCount++;
                return const Scaffold(body: Center(child: Text('Stable Foreground')));
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final baselineBuilds = childBuildCount;

    final sw = Stopwatch()..start();
    for (int i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    sw.stop();

    expect(childBuildCount, equals(baselineBuilds));
    expect(sw.elapsedMilliseconds / 60.0, lessThan(16.6));
  });

  testWidgets('DynamicLyricsStageV5 streams 60fps position frames via listenable cleanly and within frame budget', (
    WidgetTester tester,
  ) async {
    final posNotifier = ValueNotifier<Duration>(const Duration(milliseconds: 500));
    addTearDown(posNotifier.dispose);

    int hostBuilds = 0;
    const track = Track(
      id: 'yt:perf_1',
      title: 'Velvet Pulse',
      artist: 'Nocturne',
      durationSec: 180,
      thumb: '',
    );
    const lyrics = LyricsData(
      synced: [
        LyricLine(timeSec: 0, text: 'Sunlight across the skyline'),
        LyricLine(timeSec: 4, text: 'Every beat aligns cleanly'),
        LyricLine(timeSec: 8, text: 'Gliding through the midnight glow'),
      ],
    );
    final cfg = DynamicLyricsConfig.getPresetByStyleId('stl-spatial-roulette')!.config;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 480,
            child: Column(
              children: [
                Builder(
                  builder: (_) {
                    hostBuilds++;
                    return const Text('Host Header');
                  },
                ),
                Expanded(
                  child: DynamicLyricsStageV5(
                    track: track,
                    lyrics: lyrics,
                    position: posNotifier.value,
                    positionListenable: posNotifier,
                    isPlaying: true,
                    lyricOffsetMs: 0,
                    accentColor: const Color(0xFF38BDF8),
                    lowResourceMode: false,
                    config: cfg,
                    onSeek: (_) {},
                    onConfigChanged: (_, {styleId}) async {},
                    onOpenStudio: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final baselineHostBuilds = hostBuilds;

    final sw = Stopwatch()..start();
    for (int f = 0; f < 60; f++) {
      posNotifier.value = Duration(milliseconds: 500 + f * 16);
      await tester.pump(const Duration(milliseconds: 16));
    }
    sw.stop();

    expect(hostBuilds, equals(baselineHostBuilds));
    expect(find.textContaining('Sunlight', findRichText: true), findsWidgets);
    expect(sw.elapsedMilliseconds / 60.0, lessThan(16.6));
  });

  testWidgets('MainScreen floating dock and search overlay avoid live BackdropFilter blurs', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LibraryProvider()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => PlayerProvider()),
          ChangeNotifierProvider(create: (_) => SearchProvider()),
        ],
        child: const MaterialApp(home: MainScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(BackdropFilter), findsNothing);

    await tester.tap(find.byKey(const Key('detached_search_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('Paused DynamicLyricsStageV5 still updates lyrics when scrubbed via positionListenable', (
    WidgetTester tester,
  ) async {
    final posNotifier = ValueNotifier<Duration>(const Duration(milliseconds: 500));
    addTearDown(posNotifier.dispose);

    const track = Track(
      id: 'yt:perf_paused',
      title: 'Calm Echo',
      artist: 'Nocturne',
      durationSec: 180,
      thumb: '',
    );
    const lyrics = LyricsData(
      synced: [
        LyricLine(timeSec: 0, text: 'Opening quiet verse'),
        LyricLine(timeSec: 6, text: 'Chorus arrives cleanly'),
      ],
    );
    final cfg = DynamicLyricsConfig.getPresetByStyleId('stl-spatial-roulette')!.config;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 480,
            child: DynamicLyricsStageV5(
              track: track,
              lyrics: lyrics,
              position: posNotifier.value,
              positionListenable: posNotifier,
              isPlaying: false,
              lyricOffsetMs: 0,
              accentColor: const Color(0xFF38BDF8),
              lowResourceMode: false,
              config: cfg,
              onSeek: (_) {},
              onConfigChanged: (_, {styleId}) async {},
              onOpenStudio: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Opening', findRichText: true), findsWidgets);

    posNotifier.value = const Duration(seconds: 7);
    await tester.pump();
    expect(find.textContaining('Chorus', findRichText: true), findsWidgets);
  });
}
