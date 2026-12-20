import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:mymusic_mobile/services/auth_sync_service.dart';
import 'package:mymusic_mobile/services/download_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mymusic_mobile/main.dart';
import 'package:mymusic_mobile/models/track.dart';
import 'package:mymusic_mobile/models/lyrics.dart';
import 'package:mymusic_mobile/models/ytm_models.dart';
import 'package:mymusic_mobile/services/app_update_service.dart';
import 'package:mymusic_mobile/services/dynamic_lyrics_config.dart';
import 'package:audio_service/audio_service.dart';
import 'package:mymusic_mobile/services/audio_player_service.dart';
import 'package:mymusic_mobile/services/media_handler.dart';
import 'package:mymusic_mobile/services/region_service.dart';
import 'package:mymusic_mobile/services/storage_service.dart';
import 'package:mymusic_mobile/services/youtube_service.dart';
import 'package:mymusic_mobile/services/ytm_innertube_service.dart';
import 'package:mymusic_mobile/ui/screens/home_screen.dart';
import 'package:mymusic_mobile/ui/screens/settings_screen.dart';
import 'package:mymusic_mobile/ui/widgets/dynamic_lyrics_studio_v5.dart';
import 'package:mymusic_mobile/ui/widgets/loading_splash_overlay.dart';
import 'package:mymusic_mobile/ui/widgets/mini_player.dart';
import 'package:mymusic_mobile/ui/widgets/now_playing_sheet.dart';

class _PassthroughHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().init();
  });

  test('Track round-trips desktop and mobile duration fields', () {
    final track = Track.fromJson({
      'id': 'yt:abc123',
      'title': 'Neon Nights',
      'artist': 'Synth Wave',
      'artistId': 'UC123',
      'duration': 215,
      'thumb': 'https://example.com/art.jpg',
      'album': 'Midnight Drive',
      'albumId': 'MPREb_456',
      'type': 'song',
    });

    expect(track.cleanId, 'abc123');
    expect(track.durationSec, 215);
    expect(track.artistId, 'UC123');
    expect(track.albumId, 'MPREb_456');

    final json = track.toJson();
    expect(json['duration'], 215);
    expect(json['durationSec'], 215);
  });

  test('StorageService handles playlists, stats, cache, and sync', () async {
    final storage = StorageService();
    const track = Track(
      id: 'yt:t1',
      title: 'Test Track',
      artist: 'Test Artist',
      durationSec: 180,
      thumb: '',
    );

    final pl = await storage.createPlaylist('Roadtrip');
    await storage.addTrackToPlaylist(pl.id, track);
    await storage.renamePlaylist(pl.id, 'Late Night');
    await storage.recordListening(track, seconds: 120);

    final exported = storage.exportAllForSync();
    expect((exported['playlists'] as List).length, 1);
    expect((exported['playlists'] as List).first['name'], 'Late Night');
    expect((exported['playStats'] as Map)['totalPlays'], 1);
    expect((exported['playStats'] as Map)['totalSeconds'], 120);

    await storage.deletePlaylist(pl.id);
    expect(storage.getPlaylists(), isEmpty);

    await storage.applySyncedData({
      'settings': {'wallpaperDim': 0.5, 'lyricsStyle': 'karaoke'},
    });
    expect(storage.getSettingsMap()['wallpaperDim'], 50.0);
    expect(storage.getSettingsMap()['lyricsStyle'], 'karaoke');

    await storage.saveCachedHomeShelves([
      const YtmHomeShelf(
        title: 'Quick Picks',
        songs: [track],
        albums: [
          YtmAlbum(id: 'MPREb_1', title: 'Dawn FM', artist: 'The Weeknd'),
        ],
      ),
    ]);
    final cachedShelves = storage.getCachedHomeShelves();
    expect(cachedShelves.length, 1);
    expect(cachedShelves.first.title, 'Quick Picks');
    expect(cachedShelves.first.songs.first.id, 'yt:t1');
    expect(cachedShelves.first.albums.first.id, 'MPREb_1');

    await storage.saveCachedHomeFeed({
      'Quick Picks': [track],
    });
    final cachedFeed = storage.getCachedHomeFeed();
    expect(cachedFeed['Quick Picks']?.first.id, 'yt:t1');

    const second = Track(
      id: 'yt:t2',
      title: 'Second Track',
      artist: 'Second Artist',
      durationSec: 210,
      thumb: '',
    );
    await storage.savePlaybackSession(
      const PlaybackSession(
        track: second,
        queue: [track, second],
        currentIndex: 1,
        contextTitle: 'Late Night',
        positionMs: 75000,
        durationMs: 210000,
      ),
    );
    final restoredSession = storage.getPlaybackSession();
    expect(restoredSession, isNotNull);
    expect(restoredSession!.track.id, 'yt:t2');
    expect(restoredSession.currentIndex, 1);
    expect(restoredSession.contextTitle, 'Late Night');
    expect(restoredSession.positionMs, 75000);

    await storage.savePlaybackSession(
      const PlaybackSession(
        track: second,
        queue: [second],
        currentIndex: 0,
        contextTitle: 'Queue',
        positionMs: 209500,
        durationMs: 210000,
      ),
    );
    expect(storage.getPlaybackSession()?.positionMs, 0);
    await storage.clearPlaybackSession();
  });

  test('AppUpdateService compares versions and parses GitHub APK releases', () {
    expect(AppUpdateService.isNewerVersion('1.2.0', '1.1.9'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.1.10', '1.1.9'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.1.9.1', '1.1.9'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.1.9.2', '1.1.9.1'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.1.9.3', '1.1.9.2'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.1.9.4', '1.1.9.3'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.1.9.5', '1.1.9.4'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.2.0', '1.1.9.4'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.1.9', '1.1.9.1'), isFalse);
    expect(AppUpdateService.isNewerVersion('1.1.9', '1.1.9'), isFalse);
    expect(AppUpdateService.isNewerVersion('1.1.8', '1.1.9'), isFalse);

    final parsedUnified = AppUpdateService.parseLatestMobileRelease([
      {
        'tag_name': 'v1.2.0',
        'name': 'Build 1.2.0',
        'draft': false,
        'assets': [
          {
            'name': 'My.Music.Setup.1.2.0.exe',
            'browser_download_url':
                'https://example.com/My.Music.Setup.1.2.0.exe',
            'size': 136040000,
          },
          {
            'name': 'latest.yml',
            'browser_download_url': 'https://example.com/latest.yml',
            'size': 330,
          },
          {
            'name': 'My.Music.Mobile.1.2.0.full.apk',
            'browser_download_url':
                'https://example.com/My.Music.Mobile.1.2.0.full.apk',
            'size': 67950000,
          },
        ],
      },
    ]);
    expect(parsedUnified?.version, '1.2.0');
    expect(parsedUnified?.assetName, 'My.Music.Mobile.1.2.0.full.apk');

    final parsed = AppUpdateService.parseLatestMobileRelease([
      {
        'tag_name': 'draft_rel',
        'draft': true,
        'assets': [
          {
            'name': 'My.Music.Mobile.9.9.9.full.apk',
            'browser_download_url': 'https://example.com/draft.apk',
            'size': 70000000,
          },
        ],
      },
      {
        'tag_name': 'my_music_V9',
        'name': 'Build 1.1.9',
        'draft': false,
        'body': 'Release notes',
        'html_url': 'https://github.com/Induwara-Hansajith/mymusic/releases/tag/my_music_V9',
        'assets': [
          {
            'name': 'My.Music.Setup.1.1.9.exe',
            'browser_download_url': 'https://example.com/setup.exe',
            'size': 136000000,
          },
          {
            'name': 'My.Music.Mobile.1.1.9.full.apk',
            'browser_download_url':
                'https://example.com/My.Music.Mobile.1.1.9.full.apk',
            'size': 67521742,
          },
        ],
      },
    ]);

    expect(parsed, isNotNull);
    expect(parsed!.version, '1.1.9');
    expect(parsed.assetName, 'My.Music.Mobile.1.1.9.full.apk');
    expect(parsed.sizeBytes, 67521742);

    final patchRelease = AppUpdateService.parseLatestMobileRelease([
      {
        'tag_name': 'my_music_V9_1',
        'name': 'Build 1.1.9.1',
        'assets': [
          {
            'name': 'My.Music.Mobile.1.1.9.1.full.apk',
            'browser_download_url':
                'https://example.com/My.Music.Mobile.1.1.9.1.full.apk',
            'size': 68000000,
          },
        ],
      },
    ]);
    expect(patchRelease?.version, '1.1.9.1');
    expect(patchRelease?.assetName, 'My.Music.Mobile.1.1.9.1.full.apk');
  });

  test(
    'YouTube image normalization and HD cascade order thumbnails cleanly',
    () {
      expect(
        YtmInnertubeService.upgradeThumbUrl(
          'https://i.ytimg.com/vi/abc123/maxresdefault.jpg?sqp=test',
        ),
        'https://i.ytimg.com/vi/abc123/hqdefault.jpg',
      );
      expect(
        YtmInnertubeService.upgradeThumbUrl(
          'https://yt3.googleusercontent.com/avatar=w1024-h1024-l90-rj',
        ),
        'https://yt3.googleusercontent.com/avatar=w720-h720-l90-rj',
      );
      expect(
        YtmInnertubeService.hdThumbCandidates(
          'https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg',
        ),
        [
          'https://i.ytimg.com/vi/4NRXx6U8ABQ/sddefault.jpg',
          'https://i.ytimg.com/vi/4NRXx6U8ABQ/maxresdefault.jpg',
          'https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg',
          'https://i.ytimg.com/vi/4NRXx6U8ABQ/mqdefault.jpg',
          'https://i.ytimg.com/vi/4NRXx6U8ABQ/default.jpg',
        ],
      );
      expect(
        YtmInnertubeService.hdThumbCandidates(
          'https://i.ytimg.com/vi_webp/4NRXx6U8ABQ/hqdefault.webp',
          preferMaxRes: false,
        ),
        [
          'https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg',
          'https://i.ytimg.com/vi/4NRXx6U8ABQ/mqdefault.jpg',
          'https://i.ytimg.com/vi/4NRXx6U8ABQ/default.jpg',
        ],
      );
    },
  );

  test(
    'Recommendation pages remove duplicate IDs across legacy yt prefixes',
    () {
      const recent = Track(
        id: 'yt:abc123',
        title: 'Recent Song',
        artist: 'Artist',
        durationSec: 180,
        thumb: '',
      );
      const duplicate = Track(
        id: 'abc123',
        title: 'Same Song',
        artist: 'Artist',
        durationSec: 180,
        thumb: '',
      );
      const fresh = Track(
        id: 'def456',
        title: 'Fresh Song',
        artist: 'Artist',
        durationSec: 180,
        thumb: '',
      );

      expect(
        YoutubeService.uniqueTracks(
          [recent, duplicate, fresh],
          excludingIds: const ['def456'],
        ),
        [recent],
      );
    },
  );

  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const MyMusicApp());
    await tester.pump();
    expect(find.byType(MyMusicApp), findsOneWidget);
  });

  testWidgets(
    'Bottom navigation shows 3 tabs (Home, New, Library) + detached Search, and Library opens Settings',
    (WidgetTester tester) async {
      await StorageService().patchSettings({
        'lyricsStyle': 'unsupported-desktop-style',
      });

      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();

      expect(find.text('Home'), findsWidgets);
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Library'), findsOneWidget);
      expect(find.byKey(const Key('detached_search_button')), findsOneWidget);
      expect(find.text('Stats'), findsNothing);
      expect(find.text('Settings'), findsNothing);

      await tester.tap(find.text('Library'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Liked Songs'), findsOneWidget);
      expect(find.text('Recently Played'), findsOneWidget);
      expect(find.text('Downloads'), findsWidgets);
      expect(find.text('YOUR PLAYLISTS (0)'), findsOneWidget);

      await tester.tap(find.byTooltip('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('Account & Cloud Sync'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Lyrics & Visual Animation'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pump();
      expect(find.text('Lyrics & Visual Animation'), findsOneWidget);
    },
  );

  testWidgets('NowPlayingSheet Lyrics tab renders centered animated lyrics', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyMusicApp());
    await tester.pump();

    // Open NowPlayingSheet via MiniPlayer tap
    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NowPlayingSheet), findsOneWidget);

    final lyricsTab = find.text('Lyrics').first;
    await tester.tap(lyricsTab);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Sync'), findsOneWidget);
    expect(find.textContaining('SONARA'), findsNothing);
  });

  testWidgets(
    'NowPlayingSheet keeps screen awake only while Lyrics tab is open and uses Cosmic Engine branding',
    (WidgetTester tester) async {
      const channel = MethodChannel('com.induw.mymusic/native');
      final keepAwakeCalls = <bool>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            if (call.method == 'setKeepScreenOn') {
              final args = call.arguments as Map?;
              keepAwakeCalls.add(args?['enable'] == true);
              return true;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      await StorageService().patchSettings({
        'lyricsStyle': 'cinematic',
        'legacyMode': true,
      });
      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();

      await tester.tap(find.byType(MiniPlayer));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(keepAwakeCalls, isEmpty);

      await tester.tap(find.text('Lyrics').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(keepAwakeCalls, [true]);
      expect(find.textContaining('My Music Cosmic Engine'), findsWidgets);
      expect(find.textContaining('SONARA'), findsNothing);

      await tester.tap(find.text('Up Next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(keepAwakeCalls, [true, false]);

      await tester.tap(find.text('Lyrics').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(keepAwakeCalls, [true, false, true]);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(keepAwakeCalls.last, isFalse);
    },
  );

  testWidgets(
    'Startup restores saved listening timestamp and shows Home discovery songs immediately',
    (WidgetTester tester) async {
      const savedTrack = Track(
        id: 'yt:resume_1',
        title: 'Midnight Drive',
        artist: 'Klang Artist',
        durationSec: 200,
        thumb: '',
      );
      await StorageService().savePlaybackSession(
        const PlaybackSession(
          track: savedTrack,
          queue: [savedTrack],
          currentIndex: 0,
          contextTitle: 'Search: Midnight',
          positionMs: 84000,
          durationMs: 200000,
        ),
      );

      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();

      expect(AudioPlayerService().currentTrack?.id, 'yt:resume_1');
      expect(
        AudioPlayerService().pendingResumePosition,
        const Duration(seconds: 84),
      );
      expect(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.text('Midnight Drive'),
        ),
        findsOneWidget,
      );
      expect(find.text('You may also like'), findsOneWidget);

      await tester.tap(find.byType(MiniPlayer));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('1:24'), findsOneWidget);

      await StorageService().clearPlaybackSession();
      await AudioPlayerService().seek(Duration.zero);
    },
  );

  test('AppUpdateService isNewerVersion detects 1.2.1 > 1.2.0', () {
    expect(AppUpdateService.isNewerVersion('1.2.1', '1.2.0'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.2.0', '1.2.1'), isFalse);
    expect(AppUpdateService.isNewerVersion('1.2.1', '1.2.1'), isFalse);
  });

  testWidgets(
    'TrackCard inside MyMusicApp shows no ParentDataWidget error when download triggers',
    (WidgetTester tester) async {
      final parentDataErrors = <String>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        final msg = details.exceptionAsString();
        if (msg.contains('ParentDataWidget') ||
            msg.contains('Incorrect use of ParentDataWidget')) {
          parentDataErrors.add(msg);
        } else {
          originalOnError?.call(details);
        }
      };
      addTearDown(() {
        FlutterError.onError = originalOnError;
      });

      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      // The home screen renders TrackCard widgets; trigger a download notification
      DownloadService().notifyListeners();
      await tester.pump();
      expect(
        parentDataErrors,
        isEmpty,
        reason: 'ParentDataWidget error: Positioned must be direct child of Stack, not inside ListenableBuilder',
      );
    },
  );

  test('ResilientDnsHttpClient parses DoH A records and formats DNS errors cleanly', () {
    final ips = ResilientDnsHttpClient.parseDohIpAddresses('''
      {
        "Status": 0,
        "Answer": [
          {"name": "example.supabase.co.", "type": 5, "TTL": 60, "data": "alias.supabase.co."},
          {"name": "alias.supabase.co.", "type": 1, "TTL": 300, "data": "104.18.38.10"},
          {"name": "alias.supabase.co.", "type": 1, "TTL": 300, "data": "172.64.149.246"},
          {"name": "alias.supabase.co.", "type": 28, "TTL": 300, "data": "2606:4700::1"}
        ]
      }
    ''');
    expect(ips.map((e) => e.address).toList(), [
      '104.18.38.10',
      '172.64.149.246',
    ]);

    final dnsMsg = AuthSyncService.formatAuthError(
      http.ClientException(
        "SocketException: Failed host lookup: 'sjvnqqacnbnqdljuhpsh.supabase.co' (OS Error: No address associated with hostname, errno = 7)",
        Uri.parse(
          'https://sjvnqqacnbnqdljuhpsh.supabase.co/auth/v1/token?grant_type=pkce',
        ),
      ),
    );
    expect(dnsMsg, contains('DNS lookup failed'));
    expect(dnsMsg, contains('VPN'));
    expect(dnsMsg, isNot(contains('SocketException')));

    expect(
      AuthSyncService.formatAuthError(TimeoutException('timed out')),
      contains('timed out'),
    );
    expect(
      AuthSyncService.formatAuthError(
        const AuthException('Invalid login credentials'),
      ),
      'Invalid login credentials',
    );
  });

  test('ResilientDnsHttpClient falls back to DoH when system DNS fails and retries transient failures', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      var serverHits = 0;
      server.listen((req) async {
        serverHits++;
        final body = await req.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
        if (serverHits == 1) {
          await req.response.detachSocket().then((s) => s.destroy());
          return;
        }
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write('{"ok":true,"echoLen":${body.length}}');
        await req.response.close();
      });

      var systemCalls = 0;
      var dohCalls = 0;
      final client = ResilientDnsHttpClient(
        maxAttempts: 3,
        retryDelay: const Duration(milliseconds: 20),
        systemLookup: (_) async {
          systemCalls++;
          throw const SocketException('Failed host lookup: mock.supabase.co');
        },
        dohLookup: (_) async {
          dohCalls++;
          return [InternetAddress.loopbackIPv4];
        },
      );
      addTearDown(client.close);

      final resp = await client.post(
        Uri.parse(
          'http://mock.supabase.co:${server.port}/auth/v1/token?grant_type=pkce',
        ),
        headers: {'Content-Type': 'application/json'},
        body: '{"auth_code":"abc123"}',
      );

      expect(resp.statusCode, HttpStatus.ok);
      expect(resp.body, '{"ok":true,"echoLen":22}');
      expect(systemCalls, greaterThanOrEqualTo(1));
      expect(dohCalls, greaterThanOrEqualTo(1));
      expect(serverHits, 2);
    }, _PassthroughHttpOverrides());
  });

  testWidgets(
    'Notification panel Like action stays synced with MiniPlayer favorite button',
    (WidgetTester tester) async {
      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();

      final track = AudioPlayerService().currentTrack!;
      expect(StorageService().isFavorite(track.id), isFalse);
      expect(
        MediaNotificationBridge.debugLatestPlaybackState?.controls[3].action,
        MediaAction.custom,
      );
      expect(
        MediaNotificationBridge.debugLatestPlaybackState?.controls[3].label,
        'Like',
      );
      expect(
        MediaNotificationBridge
            .debugLatestPlaybackState
            ?.controls[3]
            .androidIcon,
        'drawable/ic_action_favorite_border',
      );
      expect(find.byIcon(Icons.favorite_border_rounded), findsWidgets);

      // Tapping Like from notification panel updates storage, notification icon, and in-app UI
      await AudioPlayerService().toggleCurrentTrackFavorite();
      await tester.pump(const Duration(milliseconds: 50));
      expect(StorageService().isFavorite(track.id), isTrue);
      expect(
        MediaNotificationBridge.debugLatestPlaybackState?.controls[3].label,
        'Unlike',
      );
      expect(
        MediaNotificationBridge
            .debugLatestPlaybackState
            ?.controls[3]
            .androidIcon,
        'drawable/ic_action_favorite',
      );

      // Open NowPlayingSheet and tap Like back off -> updates notification button back to Like
      await tester.tap(find.byType(MiniPlayer));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(
        find
            .descendant(
              of: find.byType(NowPlayingSheet),
              matching: find.byIcon(Icons.favorite_rounded),
            )
            .first,
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(StorageService().isFavorite(track.id), isFalse);
      expect(
        MediaNotificationBridge.debugLatestPlaybackState?.controls[3].label,
        'Like',
      );
      expect(
        MediaNotificationBridge
            .debugLatestPlaybackState
            ?.controls[3]
            .androidIcon,
        'drawable/ic_action_favorite_border',
      );
    },
  );

  testWidgets(
    'AudioPlayerService syncs live lyrics to lock-screen MediaItem and Settings exposes notification controls',
    (WidgetTester tester) async {
      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();

      await AudioPlayerService().seek(Duration.zero);
      final track = AudioPlayerService().currentTrack!;
      AudioPlayerService().setNotificationLyricsForTest(
        track.id,
        const LyricsData(
          synced: [
            LyricLine(timeSec: 0, text: 'Glow in the midnight'),
            LyricLine(timeSec: 12, text: 'Shadows fade away'),
          ],
        ),
      );
      expect(
        MediaNotificationBridge.debugLatestMediaItem?.artist,
        '♪ Glow in the midnight',
      );
      expect(
        MediaNotificationBridge.debugLatestMediaItem?.displayDescription,
        '${track.artist} • ♪ Shadows fade away',
      );

      await tester.tap(find.text('Library'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.scrollUntilVisible(
        find.text('Lock-Screen Notification Lyrics'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pump();
      expect(find.text('Lock-Screen Notification Lyrics'), findsOneWidget);
      expect(
        find.text('Lock-Screen & Notification Visualizer'),
        findsOneWidget,
      );

      await tester.tap(find.text('Lock-Screen Notification Lyrics'));
      await tester.pump();
      expect(
        MediaNotificationBridge.debugLatestMediaItem?.artist,
        track.artist,
      );
    },
  );

  testWidgets(
    'Settings renders Bandwidth, Quality & Pre-Cache controls and persists selections',
    (WidgetTester tester) async {
      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();

      await tester.tap(find.text('Library'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.scrollUntilVisible(
        find.text('Bandwidth, Quality & Pre-Cache'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pump();

      expect(find.text('Bandwidth, Quality & Pre-Cache'), findsOneWidget);
      expect(find.text('Auto (Adaptive)'), findsOneWidget);
      expect(find.text('Next 5'), findsOneWidget);
      expect(find.text('Next 10'), findsOneWidget);

      await tester.tap(find.text('Low (Data Saver)'));
      await tester.pump();
      await tester.tap(find.text('Next 10'));
      await tester.pump();

      final s = StorageService().getSettingsMap();
      expect(s['audioQuality'], 'low');
      expect(s['preCacheCount'], 10);
    },
  );

  testWidgets(
    'All 5 tabs render at 360x780 @ 1.25x scale with zero RenderFlex overflows',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final overflows = <String>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        final msg = details.exceptionAsString();
        if (msg.contains('overflowed') || msg.contains('RenderFlex')) {
          overflows.add(details.toString());
        } else {
          originalOnError?.call(details);
        }
      };
      try {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.25),
            ),
            child: const MyMusicApp(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        for (final tab in ['New', 'Library']) {
          await tester.tap(find.text(tab).first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
        }
        await tester.tap(find.byTooltip('Settings'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.byKey(const Key('detached_search_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      } finally {
        FlutterError.onError = originalOnError;
      }
      expect(
        overflows,
        isEmpty,
        reason:
            'RenderFlex overflows at 360x780 @ 1.25x: ${overflows.join(', ')}',
      );
    },
  );

  testWidgets(
    'MyMusicApp shows Hidara-inspired LoadingSplashOverlay and dismisses cleanly',
    (WidgetTester tester) async {
      await tester.pumpWidget(const MyMusicApp(showSplash: true));
      await tester.pump();

      expect(find.byType(LoadingSplashOverlay), findsOneWidget);
      expect(find.text('Preparing audio engine...'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(LoadingSplashOverlay), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 650));
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(LoadingSplashOverlay), findsNothing);

      await tester.tap(find.text('Library'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    },
  );

  test('DynamicLyricsConfig exposes 12 v5 presets, 9 layouts, Indic ligature tokenization, and STL5/STL2 codes', () {
    expect(DynamicLyricsConfig.v5Presets.length, 12);
    expect(DynamicLyricsConfig.legacyPresets.length, 8);
    expect(DynamicLyricsConfig.allPresets.length, 20);
    expect(DynamicLyricsConfig.validLayouts.length, 9);
    expect(DynamicLyricsConfig.isDynamicStudioStyle('dynamic-stage'), isTrue);
    expect(DynamicLyricsConfig.isDynamicStudioStyle('stl-sky-ring'), isTrue);
    expect(DynamicLyricsConfig.isDynamicStudioStyle('cinematic'), isFalse);

    final skyRing = DynamicLyricsConfig.getPresetByStyleId('stl-sky-ring');
    expect(skyRing, isNotNull);
    expect(skyRing!.config.layout, 'sky-ring');

    // Sinhala, Tamil, and Hindi conjuncts stay fused in a single animation cluster
    final siInfo = DynamicLyricsConfig.detectScriptInfo('ක්‍රමයෙන්');
    expect(siInfo.id, 'sinhala');
    expect(siInfo.isIndic, isTrue);
    expect(siInfo.lang, 'si');
    expect(DynamicLyricsConfig.segmentScriptClusters('ක්‍රමයෙන්'), [
      'ක්‍ර',
      'ම',
      'යෙ',
      'න්',
    ]);
    expect(DynamicLyricsConfig.segmentScriptClusters('க்ஷணப்').first, 'க்ஷ');
    expect(DynamicLyricsConfig.segmentScriptClusters('क्षितिज').first, 'क्षि');

    // STL5 & STL2 look code roundtrip
    final custom = skyRing.config.copyWith(
      stageEnv: 'aurora',
      lyricBackdrop: 'glass',
      bezier: [0.22, 1.4, 0.36, 1.0],
      presetName: 'My Sky Ring',
    );
    final code5 = custom.generateLookCode(resolvedAutoHex: '#ff6b6b');
    expect(code5.startsWith('STL5:'), isTrue);
    final decoded5 = DynamicLyricsConfig.parseLookCode(code5);
    expect(decoded5, isNotNull);
    expect(decoded5!.layout, 'sky-ring');
    expect(decoded5.stageEnv, 'aurora');
    expect(decoded5.lyricBackdrop, 'glass');
    expect(decoded5.bezier, [0.22, 1.4, 0.36, 1.0]);
    expect(decoded5.presetName, 'My Sky Ring');

    final decoded2 = DynamicLyricsConfig.parseLookCode(
      code5.replaceFirst('STL5:', 'STL2:'),
    );
    expect(decoded2, isNotNull);
    expect(decoded2!.layout, 'sky-ring');

    // Discord ID sanitizer
    expect(
      DynamicLyricsConfig.sanitizeDiscordAppId(' 123456789012345678 '),
      '123456789012345678',
    );
    expect(DynamicLyricsConfig.sanitizeDiscordAppId('12345'), '');
  });

  test('AppUpdateService compares beta pre-release SemVer versions and filters prerelease APK assets', () {
    expect(AppUpdateService.isNewerVersion('1.4.0-beta.1', '1.3.4'), isTrue);
    expect(
      AppUpdateService.isNewerVersion('1.4.0-beta.2', '1.4.0-beta.1'),
      isTrue,
    );
    expect(AppUpdateService.isNewerVersion('1.4.0', '1.4.0-beta.2'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.4.0-beta.1', '1.4.0'), isFalse);

    final releases = [
      {
        'tag_name': 'v1.4.0-beta.1',
        'name': 'Beta 1',
        'draft': false,
        'prerelease': true,
        'assets': [
          {
            'name': 'My.Music.Mobile.1.4.0-beta.1.full.apk',
            'browser_download_url':
                'https://example.invalid/My.Music.Mobile.1.4.0-beta.1.full.apk',
            'size': 25000000,
          },
        ],
      },
      {
        'tag_name': 'v1.3.4',
        'name': 'Stable 1.3.4',
        'draft': false,
        'prerelease': false,
        'assets': [
          {
            'name': 'My.Music.Mobile.1.3.4.full.apk',
            'browser_download_url':
                'https://example.invalid/My.Music.Mobile.1.3.4.full.apk',
            'size': 24000000,
          },
        ],
      },
    ];

    final stableRelease = AppUpdateService.parseLatestMobileRelease(
      releases,
      allowPrerelease: false,
    );
    expect(stableRelease?.version, '1.3.4');

    final betaRelease = AppUpdateService.parseLatestMobileRelease(
      releases,
      allowPrerelease: true,
    );
    expect(betaRelease?.version, '1.4.0-beta.1');
    expect(betaRelease?.assetName, 'My.Music.Mobile.1.4.0-beta.1.full.apk');
  });

  test('YtmSearchResult stores continuation tokens and preserves more than 30 songs', () {
    final songs = List<Track>.generate(
      45,
      (i) => Track(
        id: 'yt:track$i',
        title: 'Song $i',
        artist: 'Artist $i',
        durationSec: 180 + i,
        thumb: 'https://i.ytimg.com/vi/track$i/hqdefault.jpg',
      ),
    );
    final res = YtmSearchResult(
      songs: songs,
      continuation: 'CAMS_PAGE_2_TOKEN',
    );
    expect(res.songs.length, 45);
    expect(res.continuation, 'CAMS_PAGE_2_TOKEN');
  });

  testWidgets(
    'NowPlayingSheet renders DynamicLyricsStageV5 for stl-sky-ring without overflow and Settings exposes Discord App ID',
    (WidgetTester tester) async {
      final skyPreset = DynamicLyricsConfig.getPresetByStyleId('stl-sky-ring')!;
      await StorageService().patchSettings({
        'lyricsStyle': 'stl-sky-ring',
        'dynamicLyricsConfig': skyPreset.config.toJson(),
      });

      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();

      final track = AudioPlayerService().currentTrack!;
      AudioPlayerService().setNotificationLyricsForTest(
        track.id,
        const LyricsData(
          synced: [
            LyricLine(timeSec: 0, text: 'ක්‍රමයෙන් midnight skyline'),
            LyricLine(timeSec: 8, text: 'Starlight over Colombo'),
          ],
        ),
      );

      // Open NowPlayingSheet via MiniPlayer
      await tester.tap(find.byType(MiniPlayer));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(NowPlayingSheet), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(NowPlayingSheet),
          matching: find.text('Lyrics'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(DynamicLyricsStageV5), findsOneWidget);

      // Dismiss NowPlayingSheet
      Navigator.of(tester.element(find.byType(NowPlayingSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      // Verify Discord Rich Presence Application ID controls in Settings
      await tester.tap(find.text('Library'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.scrollUntilVisible(
        find.text('Discord Rich Presence & Sources'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pump();

      expect(find.text('Discord Rich Presence & Sources'), findsOneWidget);
      expect(
        find.text('Discord Application ID (17-22 digits)'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Liquid Glass default UI & Legacy Mode switch excludes Dynamic Lyrics Engine without overflow at 360x780',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final overflows = <String>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        final msg = details.exceptionAsString();
        if (msg.contains('overflowed') || msg.contains('RenderFlex')) {
          overflows.add(details.toString());
        } else {
          originalOnError?.call(details);
        }
      };
      addTearDown(() {
        FlutterError.onError = originalOnError;
      });

      final roulettePreset = DynamicLyricsConfig.getPresetByStyleId(
        'stl-spatial-roulette',
      )!;
      await StorageService().patchSettings({
        'legacyMode': false,
        'lyricsStyle': 'stl-spatial-roulette',
        'dynamicLyricsConfig': roulettePreset.config.toJson(),
      });

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 780),
            textScaler: TextScaler.linear(1.25),
          ),
          child: const MyMusicApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 0. Verify Hero Banner (without little scroll list below) + You may also like
      expect(find.byKey(const Key('home_hero_banner')), findsOneWidget);
      expect(find.text('You may also like'), findsOneWidget);
      expect(find.text('LOSSLESS'), findsWidgets);

      final track = AudioPlayerService().currentTrack!;
      AudioPlayerService().setNotificationLyricsForTest(
        track.id,
        const LyricsData(
          synced: [
            LyricLine(timeSec: 0, text: 'Crystal skyline above the ocean'),
            LyricLine(timeSec: 6, text: 'Midnight echoes fade'),
          ],
        ),
      );

      // 1. Default Liquid Glass UI shows Studio v5 & DynamicLyricsStageV5
      await tester.tap(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.text(track.title),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(NowPlayingSheet), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(NowPlayingSheet),
          matching: find.text('Lyrics'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(DynamicLyricsStageV5), findsOneWidget);
      expect(find.text('Studio v5'), findsOneWidget);

      Navigator.of(tester.element(find.byType(NowPlayingSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      // Verify all 3 primary tabs + Settings render cleanly at 360x780 in Liquid Glass UI
      for (final tab in ['New', 'Library']) {
        await tester.tap(find.text(tab).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 2. Toggle Legacy Mode ON via button in Settings
      await tester.scrollUntilVisible(
        find.text('Switch to Legacy Mode'),
        250,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pump();
      expect(find.text('UI Experience & Legacy Mode'), findsOneWidget);

      await tester.tap(find.text('Switch to Legacy Mode'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(StorageService().getSettingsMap()['legacyMode'], isTrue);
      expect(
        StorageService().getSettingsMap()['lyricsStyle'],
        'stl-spatial-roulette',
      );
      expect(find.text('Switch to Liquid Glass UI'), findsOneWidget);

      // Verify Studio v5 button is removed in Settings when Legacy Mode is ON
      await tester.scrollUntilVisible(
        find.text('Lyrics & Visual Animation'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pump();
      expect(find.text('Customize Dynamic Lyrics Studio v5'), findsNothing);
      expect(
        find.text(
          'Legacy Mode active: using classic lyrics modes without Dynamic Lyrics Studio v5.',
        ),
        findsOneWidget,
      );

      // 3. Re-open NowPlayingSheet Lyrics in Legacy Mode: DynamicLyricsStageV5 must NOT appear
      await tester.tap(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.text(track.title),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(NowPlayingSheet), findsOneWidget);
      await tester.tap(
        find
            .descendant(
              of: find.byType(NowPlayingSheet),
              matching: find.text('Lyrics'),
            )
            .first,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(DynamicLyricsStageV5), findsNothing);
      expect(find.text('Studio v5'), findsNothing);
      expect(find.textContaining('Cosmic Engine'), findsWidgets);
      expect(find.text('Sync'), findsOneWidget);
      expect(find.text('✨ Cosmic'), findsOneWidget);

      Navigator.of(tester.element(find.byType(NowPlayingSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      ScaffoldMessenger.of(tester.element(find.byType(SettingsScreen)))
          .removeCurrentSnackBar();
      await tester.pump(const Duration(seconds: 5));
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify all 3 primary tabs + Settings render cleanly at 360x780 in Legacy Mode
      for (final tab in ['Home', 'New', 'Library']) {
        await tester.tap(find.text(tab).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 4. Verify Settings scroll position stays preserved across PlayerProvider ticks
      await tester.scrollUntilVisible(
        find.text('Discord Rich Presence & Sources'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pump();
      final settingsScrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final offsetBeforeTick = settingsScrollable.position.pixels;
      expect(offsetBeforeTick, greaterThan(200));

      // Simulate player track/state updates while scrolled down in Settings
      AudioPlayerService().setNotificationLyricsForTest(
        track.id,
        const LyricsData(
          synced: [
            LyricLine(timeSec: 0, text: 'Crystal skyline above the ocean'),
          ],
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        settingsScrollable.position.pixels,
        closeTo(offsetBeforeTick, 1.0),
      );

      // 5. Restore Liquid Glass UI
      await tester.scrollUntilVisible(
        find.text('Switch to Liquid Glass UI'),
        -250,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pump();
      await tester.tap(find.text('Switch to Liquid Glass UI'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(StorageService().getSettingsMap()['legacyMode'], isFalse);

      FlutterError.onError = originalOnError;
      expect(overflows, isEmpty);
    },
  );

  test(
    'YtmInnertubeService extracts thumbnails from thumbnailRenderer on two-row home shelves',
    () {
      const playlistUrl =
          'https://yt3.googleusercontent.com/tamil-hits-sample=w544-h544-l90-rj';
      const albumUrl =
          'https://yt3.googleusercontent.com/indian-album-sample=w544-h544-l90-rj';
      const listThumbUrl =
          'https://yt3.googleusercontent.com/list-song-sample=w120-h120-l90-rj';

      final shelves = YtmInnertubeService().parseHomeSectionsForTest([
        {
          'musicCarouselShelfRenderer': {
            'header': {
              'musicCarouselShelfBasicHeaderRenderer': {
                'title': {
                  'runs': [
                    {'text': 'Take it easy'},
                  ],
                },
              },
            },
            'contents': [
              {
                'musicTwoRowItemRenderer': {
                  'title': {
                    'runs': [
                      {'text': 'Tamil Hits 2026'},
                    ],
                  },
                  'subtitle': {
                    'runs': [
                      {'text': 'YouTube Music'},
                    ],
                  },
                  'navigationEndpoint': {
                    'browseEndpoint': {
                      'browseId': 'VLRDCLAK5uy_testtamil',
                      'browseEndpointContextSupportedConfigs': {
                        'browseEndpointContextMusicConfig': {
                          'pageType': 'MUSIC_PAGE_TYPE_PLAYLIST',
                        },
                      },
                    },
                  },
                  'thumbnailRenderer': {
                    'musicThumbnailRenderer': {
                      'thumbnail': {
                        'thumbnails': [
                          {'url': playlistUrl, 'width': 544, 'height': 544},
                        ],
                      },
                    },
                  },
                },
              },
              {
                'musicTwoRowItemRenderer': {
                  'title': {
                    'runs': [
                      {'text': 'Indian Classic Album'},
                    ],
                  },
                  'subtitle': {
                    'runs': [
                      {'text': 'Artist Name'},
                    ],
                  },
                  'navigationEndpoint': {
                    'browseEndpoint': {
                      'browseId': 'MPREb_testindian',
                      'browseEndpointContextSupportedConfigs': {
                        'browseEndpointContextMusicConfig': {
                          'pageType': 'MUSIC_PAGE_TYPE_ALBUM',
                        },
                      },
                    },
                  },
                  'thumbnail': {},
                  'thumbnailRenderer': {
                    'musicThumbnailRenderer': {
                      'thumbnail': {
                        'thumbnails': [
                          {'url': albumUrl, 'width': 544, 'height': 544},
                        ],
                      },
                    },
                  },
                },
              },
              {
                'musicResponsiveListItemRenderer': {
                  'playlistItemData': {'videoId': 'abc123def45'},
                  'flexColumns': [
                    {
                      'musicResponsiveListItemFlexColumnRenderer': {
                        'text': {
                          'runs': [
                            {'text': 'Sample Track'},
                          ],
                        },
                      },
                    },
                  ],
                  'thumbnail': {
                    'musicThumbnailRenderer': {
                      'thumbnail': {
                        'thumbnails': [
                          {'url': listThumbUrl, 'width': 120, 'height': 120},
                        ],
                      },
                    },
                  },
                },
              },
            ],
          },
        },
      ]);

      expect(shelves, hasLength(1));
      expect(shelves.first.playlists, hasLength(1));
      expect(
        shelves.first.playlists.first.thumb,
        'https://yt3.googleusercontent.com/tamil-hits-sample=w720-h720-l90-rj',
      );
      expect(shelves.first.albums, hasLength(1));
      expect(
        shelves.first.albums.first.thumb,
        'https://yt3.googleusercontent.com/indian-album-sample=w720-h720-l90-rj',
      );
      expect(shelves.first.songs, hasLength(1));
      expect(
        shelves.first.songs.first.thumb,
        'https://yt3.googleusercontent.com/list-song-sample=w720-h720-l90-rj',
      );
    },
  );

  test(
    'Removes Tamil Hits and Indian Music shelves and resolves music regions',
    () async {
      expect(RegionService.isBlockedHomeShelfTitle('Tamil Hits'), isTrue);
      expect(RegionService.isBlockedHomeShelfTitle('indian music'), isTrue);
      expect(
        RegionService.isBlockedHomeShelfTitle('Tamil Hits · Mix 2'),
        isTrue,
      );
      expect(
        RegionService.isBlockedHomeShelfTitle('Top songs in Sri Lanka'),
        isFalse,
      );
      expect(
        RegionService.isBlockedHomeShelfTitle('Top songs in India'),
        isFalse,
      );

      final lk = RegionService.resolveRegion('auto', localeCountryCode: 'lk');
      expect(lk.code, 'LK');
      expect(lk.name, 'Sri Lanka');
      expect(RegionService.shelfTitleFor(lk), 'Top songs in Sri Lanka');

      final fallbackUs = RegionService.resolveRegion(
        'auto',
        localeCountryCode: '',
      );
      expect(fallbackUs.code, 'US');

      final global = RegionService.resolveRegion('GLOBAL');
      expect(global.code, 'GLOBAL');
      expect(RegionService.shelfTitleFor(global), 'Global top songs');

      final custom = RegionService.resolveRegion('nz');
      expect(custom.code, 'NZ');
      expect(custom.gl, 'NZ');

      final parsed = YtmInnertubeService().parseHomeSectionsForTest([
        {
          'musicCarouselShelfRenderer': {
            'header': {
              'musicCarouselShelfBasicHeaderRenderer': {
                'title': {
                  'runs': [
                    {'text': 'Tamil Hits'},
                  ],
                },
              },
            },
            'contents': [
              {
                'musicResponsiveListItemRenderer': {
                  'playlistItemData': {'videoId': 'vidtamil001'},
                  'flexColumns': [
                    {
                      'musicResponsiveListItemFlexColumnRenderer': {
                        'text': {
                          'runs': [
                            {'text': 'Tamil Track'},
                          ],
                        },
                      },
                    },
                  ],
                },
              },
            ],
          },
        },
        {
          'musicCarouselShelfRenderer': {
            'header': {
              'musicCarouselShelfBasicHeaderRenderer': {
                'title': {
                  'runs': [
                    {'text': 'Indian Music'},
                  ],
                },
              },
            },
            'contents': [
              {
                'musicResponsiveListItemRenderer': {
                  'playlistItemData': {'videoId': 'vidindian01'},
                  'flexColumns': [
                    {
                      'musicResponsiveListItemFlexColumnRenderer': {
                        'text': {
                          'runs': [
                            {'text': 'Indian Track'},
                          ],
                        },
                      },
                    },
                  ],
                },
              },
            ],
          },
        },
        {
          'musicCarouselShelfRenderer': {
            'header': {
              'musicCarouselShelfBasicHeaderRenderer': {
                'title': {
                  'runs': [
                    {'text': 'Top songs in Sri Lanka'},
                  ],
                },
              },
            },
            'contents': [
              {
                'musicResponsiveListItemRenderer': {
                  'playlistItemData': {'videoId': 'vidsltrack1'},
                  'flexColumns': [
                    {
                      'musicResponsiveListItemFlexColumnRenderer': {
                        'text': {
                          'runs': [
                            {'text': 'Colombo Nights'},
                          ],
                        },
                      },
                    },
                  ],
                },
              },
            ],
          },
        },
      ]);

      expect(parsed.map((s) => s.title).toList(), ['Top songs in Sri Lanka']);

      final storage = StorageService();
      await storage.patchSettings({'contentRegion': 'lk'});
      expect(storage.getSettingsMap()['contentRegion'], 'LK');
      await storage.patchSettings({'contentRegion': 'invalid-123'});
      expect(storage.getSettingsMap()['contentRegion'], 'auto');

      // Simulate stale on-device cache containing removed shelves.
      await storage.prefs.setString(
        'mymusic_home_rich_cache_v2',
        '{"shelves":['
            '{"title":"Tamil Hits","songs":[{"id":"a1","title":"T1","artist":"A1"}]},'
            '{"title":"Indian Music","songs":[{"id":"a2","title":"T2","artist":"A2"}]},'
            '{"title":"Top songs in Sri Lanka","songs":[{"id":"a3","title":"T3","artist":"A3"}]}'
            ']}',
      );
      final cached = storage.getCachedRichHome();
      expect(cached, isNotNull);
      expect(
        cached!.shelves.map((s) => s.title).toList(),
        ['Top songs in Sri Lanka'],
      );
    },
  );

  test(
    'HomeScreen.pickRandomHeroItems picks varied unique thumbnails and avoids previous batch',
    () {
      final pool = [
        for (var i = 0; i < 20; i++)
          Track(
            id: 'yt:track_$i',
            title: 'Track $i',
            artist: 'Artist $i',
            durationSec: 180,
            thumb: 'https://example.com/art_$i.jpg',
          ),
        // Duplicate thumbnail URL should be skipped.
        const Track(
          id: 'yt:dup_thumb',
          title: 'Dup Thumb',
          artist: 'Artist',
          durationSec: 180,
          thumb: 'https://example.com/art_0.jpg',
        ),
        // Empty thumbnail should be skipped when real thumbnails exist.
        const Track(
          id: 'yt:no_thumb',
          title: 'No Thumb',
          artist: 'Artist',
          durationSec: 180,
          thumb: '',
        ),
      ];

      final first = HomeScreen.pickRandomHeroItems<Track>(
        candidates: pool,
        idOf: (t) => t.id,
        thumbOf: (t) => t.thumb,
        hiddenIds: const {'yt:track_1'},
        excludeId: 'yt:track_2',
        maxCount: 8,
        random: math.Random(7),
      );
      expect(first, hasLength(8));
      expect(first.every((t) => t.thumb.isNotEmpty), isTrue);
      expect(first.map((t) => t.id).toSet(), hasLength(8));
      expect(first.map((t) => t.thumb).toSet(), hasLength(8));
      expect(first.any((t) => t.id == 'yt:track_1'), isFalse);
      expect(first.any((t) => t.id == 'yt:track_2'), isFalse);

      final second = HomeScreen.pickRandomHeroItems<Track>(
        candidates: pool,
        idOf: (t) => t.id,
        thumbOf: (t) => t.thumb,
        hiddenIds: const {'yt:track_1'},
        excludeId: 'yt:track_2',
        previousIds: first.map((t) => t.id).toSet(),
        maxCount: 8,
        random: math.Random(99),
      );
      expect(second, hasLength(8));
      // 18 eligible items (20 - hidden - excluded) leaves 10 fresh items,
      // so the second draw must contain zero repeats from the first batch.
      expect(
        second.map((t) => t.id).toSet().intersection(
          first.map((t) => t.id).toSet(),
        ),
        isEmpty,
      );

      final differentSeed = HomeScreen.pickRandomHeroItems<Track>(
        candidates: pool,
        idOf: (t) => t.id,
        thumbOf: (t) => t.thumb,
        maxCount: 8,
        random: math.Random(1234),
      );
      expect(
        differentSeed.map((t) => t.id).toList(),
        isNot(equals(first.map((t) => t.id).toList())),
      );

      // Falls back to empty-thumb items only when no thumbnails exist.
      const fallbackOnly = [
        Track(
          id: 'yt:only_1',
          title: 'Only 1',
          artist: 'Artist',
          durationSec: 120,
          thumb: '',
        ),
      ];
      final fallbackPick = HomeScreen.pickRandomHeroItems<Track>(
        candidates: fallbackOnly,
        idOf: (t) => t.id,
        thumbOf: (t) => t.thumb,
        excludeId: 'yt:only_1',
        random: math.Random(1),
      );
      expect(fallbackPick.map((t) => t.id).toList(), ['yt:only_1']);
    },
  );

  testWidgets(
    'Hero banner uses smooth PageView slideshow and You may also like long-press opens track menu',
    (WidgetTester tester) async {
      await tester.pumpWidget(const MyMusicApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final heroBanner = find.byKey(const Key('home_hero_banner'));
      expect(heroBanner, findsOneWidget);
      expect(
        find.descendant(of: heroBanner, matching: find.byType(PageView)),
        findsOneWidget,
      );

      // Step hero forward and pump smooth animation frames.
      await tester.tap(find.byKey(const Key('hero_next_button')));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 250));

      // Long-press a song card in "You may also like" and verify full actions.
      final ymlRow = find.widgetWithText(InkWell, 'AUTOMIX').first;
      await tester.ensureVisible(ymlRow);
      await tester.pump();
      await tester.longPress(ymlRow);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Play next'), findsOneWidget);
      expect(find.text('Add to Liked'), findsOneWidget);

      await tester.tap(find.text('Add to Liked'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(StorageService().getFavorites(), isNotEmpty);

      // Drain any pending hero accent sync timer cleanly.
      await tester.pump(const Duration(milliseconds: 300));
    },
  );
}