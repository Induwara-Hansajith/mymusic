import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mymusic_mobile/models/track.dart';
import 'package:mymusic_mobile/models/ytm_models.dart';
import 'package:mymusic_mobile/providers/library_provider.dart';
import 'package:mymusic_mobile/providers/player_provider.dart';
import 'package:mymusic_mobile/providers/search_provider.dart';
import 'package:mymusic_mobile/providers/theme_provider.dart';
import 'package:mymusic_mobile/services/audio_player_service.dart';
import 'package:mymusic_mobile/services/storage_service.dart';
import 'package:mymusic_mobile/ui/screens/main_screen.dart';
import 'package:mymusic_mobile/ui/screens/search_screen.dart';
import 'package:mymusic_mobile/ui/widgets/mini_player.dart';

class _StubSearchProvider extends SearchProvider {
  String _stubQuery = '';
  YtmSearchResult _stubResult = const YtmSearchResult();

  @override
  String get query => _stubQuery;

  @override
  YtmSearchResult get ytmResult => _stubResult;

  @override
  bool get isSearching => false;

  @override
  bool get isLoadingMore => false;

  @override
  bool get hasMore => false;

  @override
  void onQueryChanged(String newQuery) {
    _stubQuery = newQuery;
  }

  @override
  Future<void> executeSearch(String queryToSearch, {String? filter}) async {
    _stubQuery = queryToSearch.trim();
    _stubResult = YtmSearchResult(
      songs: List.generate(
        8,
        (i) => Track(
          id: 'stub_song_$i',
          title: 'Neon Song ${i + 1}',
          artist: 'Artist ${i + 1}',
          durationSec: 180,
          thumb: '',
        ),
      ),
    );
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().init();
    const track = Track(
      id: 'search_test_track_1',
      title: 'Night Drive',
      artist: 'Test Artist',
      durationSec: 180,
      thumb: '',
    );
    AudioPlayerService().setInitialTrack(track, [track], context: 'Test');
  });

  testWidgets(
    'MiniPlayer stays visible and interactive on SearchScreen after submitting search',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final themeProvider = ThemeProvider();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => LibraryProvider()),
            ChangeNotifierProvider.value(value: themeProvider),
            ChangeNotifierProvider(create: (_) => PlayerProvider()),
            ChangeNotifierProvider<SearchProvider>(
              create: (_) => _StubSearchProvider(),
            ),
          ],
          child: const MaterialApp(home: MainScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Baseline on Home: MiniPlayer is visible and tappable.
      expect(find.byType(MiniPlayer).hitTestable(), findsOneWidget);

      // Open search overlay and submit a search query.
      await tester.tap(find.byKey(const Key('detached_search_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(SearchScreen), findsOneWidget);

      final input = find.byType(TextField);
      await tester.enterText(input, 'neon');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // MiniPlayer must stay above the search overlay and remain tappable.
      expect(find.byType(MiniPlayer).hitTestable(), findsOneWidget);
      expect(find.byKey(const Key('mini_queue_button')).hitTestable(), findsOneWidget);

      // Search input should drop focus after submitting so the keyboard does not hide MiniPlayer.
      final textField = tester.widget<TextField>(input);
      expect(textField.focusNode?.hasFocus, isFalse);

      // Final search result footer clears MiniPlayer top when scrolled to the bottom.
      final searchScroll = find
          .descendant(
            of: find.byType(SearchScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      for (var step = 0; step < 5; step++) {
        await tester.drag(searchScroll, const Offset(0, -1000));
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 200));
      final miniTop = tester.getTopLeft(find.byType(MiniPlayer)).dy;
      final footer = find.text('Showing all 8 results');
      expect(footer, findsOneWidget);
      expect(tester.getBottomLeft(footer).dy, lessThan(miniTop));

      // Verify Light Mode keeps detached search button icon readable against its background.
      themeProvider.toggleThemeMode();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final searchBtn = find.byKey(const Key('detached_search_button'));
      expect(searchBtn.hitTestable(), findsOneWidget);
      final searchIcon = tester.widget<Icon>(
        find.descendant(of: searchBtn, matching: find.byIcon(Icons.search_rounded)),
      );
      final surface = tester.widget<Container>(
        find.descendant(of: searchBtn, matching: find.byType(Container)).first,
      );
      final dec = surface.decoration as BoxDecoration?;
      final bg = dec?.color ?? dec?.gradient?.colors.first ?? Colors.white;
      final l1 = (searchIcon.color ?? Colors.black).computeLuminance();
      final l2 = bg.computeLuminance();
      final hi = l1 > l2 ? l1 : l2;
      final lo = l1 > l2 ? l2 : l1;
      final contrast = (hi + 0.05) / (lo + 0.05);
      expect(contrast, greaterThanOrEqualTo(3.0));
    },
  );
}
