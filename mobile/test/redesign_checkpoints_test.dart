import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';

import 'package:mymusic_mobile/main.dart';
import 'package:mymusic_mobile/models/lyrics.dart';
import 'package:mymusic_mobile/models/track.dart';
import 'package:mymusic_mobile/providers/player_provider.dart';
import 'package:mymusic_mobile/providers/theme_provider.dart';
import 'package:mymusic_mobile/services/audio_player_service.dart';
import 'package:mymusic_mobile/services/dynamic_lyrics_config.dart';
import 'package:mymusic_mobile/services/romanizer.dart';
import 'package:mymusic_mobile/services/storage_service.dart';
import 'package:mymusic_mobile/ui/screens/home_screen.dart';
import 'package:mymusic_mobile/ui/theme.dart';
import 'package:mymusic_mobile/ui/widgets/dynamic_lyrics_studio_v5.dart';
import 'package:mymusic_mobile/ui/widgets/mini_player.dart';
import 'package:mymusic_mobile/ui/widgets/now_playing_sheet.dart';

double _wcagContrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

Uint8List _solidRgba(int r, int g, int b, {int pixels = 64}) {
  final list = Uint8List(pixels * 4);
  for (int i = 0; i < pixels; i++) {
    list[i * 4] = r;
    list[i * 4 + 1] = g;
    list[i * 4 + 2] = b;
    list[i * 4 + 3] = 255;
  }
  return list;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().init();
  });

  testWidgets(
    'Checkpoint 1 & 2 & 7: Mobile Home has NO middle playback bar, NO scroll strip below Hero, NO Now Playing conflict, and clears bottom overlays',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 3-tab Apple-style bar + detached search circle
      expect(find.text('Home'), findsWidgets);
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Library'), findsOneWidget);
      expect(find.byKey(const Key('detached_search_button')), findsOneWidget);

      // Checkpoint 2: Hero banner is present with inline nav, and NO little PageView scroll list below it
      final heroFinder = find.byKey(const Key('home_hero_banner'));
      expect(heroFinder, findsOneWidget);
      final heroRect = tester.getRect(heroFinder);
      expect(heroRect.height, greaterThanOrEqualTo(360.0));
      final allHomePageViews = find.descendant(
        of: find.byType(HomeScreen),
        matching: find.byType(PageView),
      );
      final heroPageViews = find.descendant(
        of: heroFinder,
        matching: find.byType(PageView),
      );
      expect(allHomePageViews.evaluate().length, heroPageViews.evaluate().length);
      for (final el in heroPageViews.evaluate()) {
        expect(
          tester.getRect(find.byElementPredicate((e) => e == el)).top,
          lessThan(heroRect.bottom),
        );
      }
      expect(find.byKey(const Key('hero_inline_nav')), findsOneWidget);
      expect(find.byKey(const Key('hero_play_button')), findsOneWidget);
      expect(
        find.descendant(of: heroFinder, matching: find.byType(SlideTransition)),
        findsWidgets,
      );

      // Hero Banner must NEVER switch to or display an unrelated Now Playing song
      const unrelated = Track(
        id: 'unrelated_np_mobile_999',
        title: 'Unrelated Playing Song',
        artist: 'Other Artist',
        durationSec: 200,
        thumb: '',
      );
      AudioPlayerService().setInitialTrack(unrelated, [
        unrelated,
      ], context: 'Test');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        find.descendant(
          of: heroFinder,
          matching: find.text('Unrelated Playing Song'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: heroFinder,
          matching: find.textContaining('NOW PLAYING'),
        ),
        findsNothing,
      );

      // Checkpoint 1: NO middle horizontal playback bar between Hero banner and "You may also like"
      final ymlFinder = find.text('You may also like');
      expect(ymlFinder, findsOneWidget);
      final ymlTop = tester.getTopLeft(ymlFinder).dy;
      expect(ymlTop, greaterThan(heroRect.bottom));

      // Ensure no shuffle/prev/repeat icons exist inside HomeScreen at all
      expect(
        find.descendant(
          of: find.byType(HomeScreen),
          matching: find.byIcon(Icons.shuffle_rounded),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(HomeScreen),
          matching: find.byIcon(Icons.skip_previous_rounded),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(HomeScreen),
          matching: find.byIcon(Icons.repeat_rounded),
        ),
        findsNothing,
      );

      // Checkpoint 7: Scroll HomeScreen to bottom and confirm final song card clears MiniPlayer top
      final homeScroll = find
          .descendant(
            of: find.byType(HomeScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      for (var step = 0; step < 4; step++) {
        await tester.drag(homeScroll, const Offset(0, -1200));
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 250));

      final miniTop = tester.getTopLeft(find.byType(MiniPlayer)).dy;
      final lastBadgeFinder = find
          .descendant(
            of: find.byType(HomeScreen),
            matching: find.text('LOSSLESS'),
          )
          .last;
      expect(tester.getBottomLeft(lastBadgeFinder).dy, lessThan(miniTop));
    },
  );

  testWidgets(
    'Checkpoint 3: Outline-free multilingual lyrics with Sinhala/Tamil/Hindi clusters and Romanization',
    (WidgetTester tester) async {
      // Even legacy pvpWords or explicit outline:true JSON must stay outline-free
      final forced = DynamicLyricsConfig.fromJson({
        'outline': true,
        'layout': 'center',
      });
      expect(forced.outline, isFalse);
      expect(
        DynamicLyricsConfig.getPresetByStyleId('stl-pvp-words')?.config.outline,
        isFalse,
      );

      // Indic conjunct clustering
      expect(
        DynamicLyricsConfig.segmentScriptClusters('ක්‍රමයෙන්').first,
        'ක්‍ර',
      );
      expect(DynamicLyricsConfig.segmentScriptClusters('க்ஷணப்').first, 'க்ஷ');
      expect(
        DynamicLyricsConfig.segmentScriptClusters('क्षितिज').first,
        'क्षि',
      );

      // Singlish / Tanglish / Hinglish Romanization
      expect(IndicRomanizer.romanizeText('ඔබ මගේ'), 'oba magee');
      expect(IndicRomanizer.romanizeText('நான் உன்னை'), 'naan unnai');
      expect(IndicRomanizer.romanizeText('तुम ही हो'), 'tum hii ho');

      const track = Track(
        id: 'indic_1',
        title: 'Oba Mage',
        artist: 'Test',
        durationSec: 180,
        thumb: '',
      );
      const lyrics = LyricsData(
        synced: [
          LyricLine(timeSec: 0.0, text: 'ඔබ මගේ හදවතේ'),
          LyricLine(timeSec: 6.0, text: 'तुम ही हो'),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 480,
              child: DynamicLyricsStageV5(
                track: track,
                lyrics: lyrics,
                position: const Duration(seconds: 1),
                isPlaying: true,
                lyricOffsetMs: 0,
                accentColor: const Color(0xFFA855F7),
                lowResourceMode: true,
                showRomanization: true,
                config: DynamicLyricsConfig.defaults.copyWith(
                  layout: 'center',
                  karaokeFill: true,
                ),
                onSeek: (_) {},
                onConfigChanged: (_, {styleId}) async {},
                onOpenStudio: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Romanized sub-line rendered beneath active Sinhala lyric
      expect(find.text('oba magee hadawathee'), findsOneWidget);

      // Verify RichText spans have zero hard black outline offset shadows and Indic lines keep height >= 1.65
      final richTexts = tester
          .widgetList<RichText>(find.byType(RichText))
          .toList();
      expect(richTexts, isNotEmpty);
      var checkedIndicHeight = false;
      for (final rt in richTexts) {
        final plain = rt.text.toPlainText();
        final isIndicText = RegExp(r'[\u0D80-\u0DFF\u0B80-\u0BFF\u0900-\u097F]')
            .hasMatch(plain);
        final style =
            rt.text.style ??
            (rt.text is TextSpan
                ? (rt.text as TextSpan).children?.firstOrNull?.style
                : null);
        if (style != null) {
          if (isIndicText &&
              (style.fontSize ?? 0) >= 20.0 &&
              style.height != null) {
            checkedIndicHeight = true;
            expect(style.height, greaterThanOrEqualTo(1.65));
          }
          for (final sh in (style.shadows ?? const <Shadow>[])) {
            expect(sh.offset.dx.abs(), lessThan(0.5));
          }
        }
      }
      expect(checkedIndicHeight, isTrue);
    },
  );

  testWidgets(
    'Checkpoint 4: Orchid purple fallback, near-black/white/gray filtering, Dark & Light auto-contrast',
    (WidgetTester tester) async {
      // 1. Neutral gray/white/black pixels return null -> orchid purple fallback (276 deg)
      expect(
        ThemeProvider.extractPaletteFromRgba(_solidRgba(128, 128, 128)),
        isNull,
      );
      expect(ThemeProvider.extractPaletteFromRgba(_solidRgba(8, 8, 8)), isNull);
      expect(
        ThemeProvider.extractPaletteFromRgba(_solidRgba(248, 248, 248)),
        isNull,
      );

      // 2. Purple (Afterglow Drive), Amber-Gold (Moonlit Floor), Blue (Late Night Frequencies)
      final purple = const Color(0xFF9333EA);
      final amberGold = const Color(0xFFF59E0B);
      final deepBlue = const Color(0xFF1D4ED8);

      expect(
        _wcagContrast(purple, AppTheme.contrastInkFor(purple)),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _wcagContrast(amberGold, AppTheme.contrastInkFor(amberGold)),
        greaterThanOrEqualTo(4.5),
      );
      expect(AppTheme.contrastInkFor(amberGold), const Color(0xFF0B0D14));
      expect(
        _wcagContrast(deepBlue, AppTheme.contrastInkFor(deepBlue)),
        greaterThanOrEqualTo(4.5),
      );
      expect(AppTheme.contrastInkFor(deepBlue), Colors.white);

      // 3. Toggle Dark / Light Mode in live app
      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();

      final ctx = tester.element(find.byType(HomeScreen));
      final themeProvider = ctx.read<ThemeProvider>();
      expect(themeProvider.isLightMode, isFalse);

      await tester.tap(find.byIcon(Icons.dark_mode_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(themeProvider.isLightMode, isTrue);
      expect(find.byIcon(Icons.light_mode_rounded), findsOneWidget);
    },
  );

  testWidgets(
    'Checkpoint 5: Offline segmented toggle filters Home Hero, Carousel, and You may also like',
    (WidgetTester tester) async {
      const offlineTrack = Track(
        id: 'local_offline_1',
        title: 'Offline Sunset',
        artist: 'Local Studio',
        durationSec: 195,
        thumb: '',
        localPath: '/storage/Music/My Music/Offline Sunset.mp3',
      );
      await StorageService().addDownloaded(offlineTrack);

      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Offline'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('OFFLINE HI-FI · MUSIC/MY MUSIC'), findsOneWidget);
      expect(find.text('Offline Sunset'), findsWidgets);
      // Online-only curated track must not appear inside Home (Hero, Carousel, or You may also like) under Offline
      expect(
        find.descendant(
          of: find.byType(HomeScreen),
          matching: find.text('Blinding Lights'),
        ),
        findsNothing,
      );

      await tester.tap(find.text('Music'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('YOUTUBE MUSIC'), findsOneWidget);
    },
  );

  test('Checkpoint 6: Single-fire AutoMix midpoint handoff swaps strictly once at progress >= 0.5', () {
    final player = PlayerProvider();
    const outTrack = Track(
      id: 'out_1',
      title: 'Afterglow Drive',
      artist: 'A',
      durationSec: 180,
      thumb: '',
    );
    const inTrack = Track(
      id: 'in_2',
      title: 'Moonlit Floor',
      artist: 'B',
      durationSec: 190,
      thumb: '',
    );
    AudioPlayerService().setInitialTrack(outTrack, [
      outTrack,
      inTrack,
    ], context: 'Test Queue');

    final startCount = player.midpointHandoffCount;
    bool swapped = false;

    // First half (< 0.5): must NOT swap
    swapped = player.stepAutoMixMidpointForTest(
      progress: 0.25,
      incomingTrack: inTrack,
      incomingIndex: 1,
      alreadySwapped: swapped,
    );
    expect(swapped, isFalse);
    expect(player.midpointHandoffCount, startCount);

    swapped = player.stepAutoMixMidpointForTest(
      progress: 0.49,
      incomingTrack: inTrack,
      incomingIndex: 1,
      alreadySwapped: swapped,
    );
    expect(swapped, isFalse);
    expect(player.midpointHandoffCount, startCount);

    // Exactly at midpoint (0.50): fires ONCE
    swapped = player.stepAutoMixMidpointForTest(
      progress: 0.50,
      incomingTrack: inTrack,
      incomingIndex: 1,
      alreadySwapped: swapped,
    );
    expect(swapped, isTrue);
    expect(player.midpointHandoffCount, startCount + 1);

    // Subsequent crossfade ticks (0.75, 1.0): must NOT fire again
    swapped = player.stepAutoMixMidpointForTest(
      progress: 0.75,
      incomingTrack: inTrack,
      incomingIndex: 1,
      alreadySwapped: swapped,
    );
    swapped = player.stepAutoMixMidpointForTest(
      progress: 1.0,
      incomingTrack: inTrack,
      incomingIndex: 1,
      alreadySwapped: swapped,
    );
    expect(player.midpointHandoffCount, startCount + 1);
  });

  testWidgets(
    'Checkpoint 8: Enlarged Home hero, zero carousel BackdropFilter, Home settings icon, and Desktop cloud-saved tracks sync',
    (WidgetTester tester) async {
      const cloudSaved = Track(
        id: 'desk_cloud_1',
        title: 'Desktop Saved Symphony',
        artist: 'Desktop Artist',
        durationSec: 215,
        thumb: '',
      );
      await StorageService().addCloudSavedTrack(cloudSaved);

      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Smooth carousel uses zero expensive BackdropFilter inside HomeScreen cards
      expect(
        find.descendant(
          of: find.byType(HomeScreen),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );

      // Enlarged hero banner height >= 360px with no scroll strip underneath
      final heroFinder = find.byKey(const Key('home_hero_banner'));
      final heroRect = tester.getRect(heroFinder);
      expect(heroRect.height, greaterThanOrEqualTo(360.0));
      final allHomePageViews = find.descendant(
        of: find.byType(HomeScreen),
        matching: find.byType(PageView),
      );
      final heroPageViews = find.descendant(
        of: heroFinder,
        matching: find.byType(PageView),
      );
      expect(allHomePageViews.evaluate().length, heroPageViews.evaluate().length);
      for (final el in heroPageViews.evaluate()) {
        expect(
          tester.getRect(find.byElementPredicate((e) => e == el)).top,
          lessThan(heroRect.bottom),
        );
      }

      // Settings icon button on Home opens SettingsScreen cleanly
      final settingsBtn = find.byKey(const Key('home_settings_button'));
      expect(settingsBtn, findsOneWidget);
      await tester.tap(settingsBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Account & Cloud Sync'), findsOneWidget);

      // Library -> Downloads shows tracks saved from Desktop & Cloud
      await tester.tap(find.text('Library'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.textContaining('cloud saved'), findsOneWidget);
      await tester.tap(find.text('Downloads').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Desktop Saved Symphony'), findsOneWidget);
    },
  );

  testWidgets(
    'Checkpoint 9: Home card-and-list shelves, Speed Dial menu, & NowPlayingSheet status-bar clearance',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 32, bottom: 20);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPadding();
      });

      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Verify Mood chips, Home your way, Speed Dial 3x2, Quick Picks, & Moods & genres tiles exist below the Hero banner
      final homeScroll = find
          .descendant(
            of: find.byType(HomeScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.drag(homeScroll, const Offset(0, -320));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('All'), findsOneWidget);
      expect(find.text('Relax'), findsOneWidget);
      expect(find.text('Home your way'), findsOneWidget);
      expect(find.text('Speed dial'), findsOneWidget);
      expect(find.text('START RADIO FROM A SONG'), findsOneWidget);
      expect(find.text('Quick picks'), findsOneWidget);
      expect(find.text('Play all'), findsOneWidget);
      await tester.drag(homeScroll, const Offset(0, -680));
      await tester.pump();
      expect(find.text('Moods & genres'), findsOneWidget);

      // Verify Speed dial options menu exposes Pin to Speed dial, Play Next & Hide from Home
      final firstSdMenu = find
          .descendant(
            of: find.byType(HomeScreen),
            matching: find.byIcon(Icons.more_vert_rounded),
          )
          .first;
      await tester.ensureVisible(firstSdMenu);
      await tester.tap(firstSdMenu);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Pin to Speed dial'), findsOneWidget);
      expect(find.text('Play Next'), findsOneWidget);
      expect(find.text('Hide from Home'), findsOneWidget);
      await tester.tap(find.text('Pin to Speed dial'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Open NowPlayingSheet via MiniPlayer tap and verify status bar clearance + compact touchable controls
      await tester.tap(find.byType(MiniPlayer));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(NowPlayingSheet), findsOneWidget);

      final dismissChevron = find.byIcon(Icons.keyboard_arrow_down_rounded);
      expect(dismissChevron, findsOneWidget);
      final dismissTop = tester.getTopLeft(dismissChevron).dy;
      expect(dismissTop, greaterThanOrEqualTo(32.0));

      final skipNextBtn = find.byIcon(Icons.skip_next_rounded).last;
      final swipeUpLyrics = find.text('Swipe up for Dynamic Lyrics');
      expect(tester.getBottomLeft(skipNextBtn).dy, lessThan(720.0));
      expect(tester.getBottomLeft(swipeUpLyrics).dy, lessThan(730.0));
    },
  );
}
