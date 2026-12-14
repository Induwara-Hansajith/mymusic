import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mymusic_mobile/providers/library_provider.dart';
import 'package:mymusic_mobile/providers/player_provider.dart';
import 'package:mymusic_mobile/providers/theme_provider.dart';
import 'package:mymusic_mobile/services/audio_player_service.dart';
import 'package:mymusic_mobile/services/local_audio_proxy.dart';
import 'package:mymusic_mobile/services/media_handler.dart';
import 'package:mymusic_mobile/services/storage_service.dart';
import 'package:mymusic_mobile/services/youtube_service.dart';
import 'package:mymusic_mobile/ui/screens/settings_screen.dart';

void main() {
  const nativeChannel = MethodChannel('com.induw.mymusic/native');

  group('MediaNotificationBridge & background service survival', () {
    tearDown(() {
      MediaNotificationBridge.onStop = null;
      MediaNotificationBridge.shouldSurviveTaskRemoval = null;
    });

    test('keepForegroundAlive prevents transient idle from killing Android AudioService', () {
      final recoveryState = MediaNotificationBridge.buildPlaybackState(
        playing: false,
        processingState: ProcessingState.idle,
        isLoading: false,
        position: const Duration(seconds: 42),
        bufferedPosition: const Duration(seconds: 42),
        speed: 1.0,
        loopMode: LoopMode.off,
        shuffleEnabled: false,
        keepForegroundAlive: true,
      );
      expect(recoveryState.processingState, AudioProcessingState.loading);

      final forcedIdleState = MediaNotificationBridge.buildPlaybackState(
        playing: false,
        processingState: ProcessingState.idle,
        isLoading: false,
        position: Duration.zero,
        bufferedPosition: Duration.zero,
        speed: 1.0,
        loopMode: LoopMode.off,
        shuffleEnabled: false,
        forceIdle: true,
        keepForegroundAlive: true,
      );
      expect(forcedIdleState.processingState, AudioProcessingState.idle);
    });

    test('onTaskRemoved keeps service alive when loading/interrupted/recovering', () async {
      final handler = MyMusicAudioHandler();
      int stopCalls = 0;
      MediaNotificationBridge.onStop = () {
        stopCalls++;
      };

      // Even if playing == false momentarily, loading or shouldSurviveTaskRemoval keeps service alive.
      handler.playbackState.add(
        MediaNotificationBridge.buildPlaybackState(
          playing: false,
          processingState: ProcessingState.idle,
          isLoading: false,
          position: const Duration(seconds: 15),
          bufferedPosition: const Duration(seconds: 15),
          speed: 1.0,
          loopMode: LoopMode.off,
          shuffleEnabled: false,
        ),
      );
      MediaNotificationBridge.shouldSurviveTaskRemoval = () => true;
      await handler.onTaskRemoved();
      expect(stopCalls, 0);

      // Loading state also survives task removal even without the flag.
      MediaNotificationBridge.shouldSurviveTaskRemoval = () => false;
      handler.playbackState.add(
        MediaNotificationBridge.buildPlaybackState(
          playing: false,
          processingState: ProcessingState.loading,
          isLoading: true,
          position: Duration.zero,
          bufferedPosition: Duration.zero,
          speed: 1.0,
          loopMode: LoopMode.off,
          shuffleEnabled: false,
        ),
      );
      await handler.onTaskRemoved();
      expect(stopCalls, 0);

      // Explicitly idle and nothing surviving stops cleanly.
      handler.playbackState.add(
        MediaNotificationBridge.buildPlaybackState(
          playing: false,
          processingState: ProcessingState.idle,
          isLoading: false,
          position: Duration.zero,
          bufferedPosition: Duration.zero,
          speed: 1.0,
          loopMode: LoopMode.off,
          shuffleEnabled: false,
          forceIdle: true,
        ),
      );
      await handler.onTaskRemoved();
      expect(stopCalls, 1);
    });
  });

  group('Stream URL expiry, premature completion, and audio interruptions', () {
    test('YoutubeService.isStreamUrlExpiringSoon detects near-expiry URLs accurately', () {
      final now = DateTime.fromMillisecondsSinceEpoch(1750000000000, isUtc: true);
      final nowSec = now.millisecondsSinceEpoch ~/ 1000;

      expect(
        YoutubeService.isStreamUrlExpiringSoon(
          'https://rr1---sn-test.googlevideo.com/videoplayback?expire=${nowSec - 10}',
          now: now,
        ),
        isTrue,
      );
      expect(
        YoutubeService.isStreamUrlExpiringSoon(
          'https://rr1---sn-test.googlevideo.com/videoplayback?expire=${nowSec + 240}',
          now: now,
        ),
        isTrue,
      );
      expect(
        YoutubeService.isStreamUrlExpiringSoon(
          'https://rr1---sn-test.googlevideo.com/videoplayback?expire=${nowSec + 1800}',
          now: now,
        ),
        isFalse,
      );
      expect(
        YoutubeService.isStreamUrlExpiringSoon(
          'https://aac.saavncdn.com/077/demo_320.mp4',
          now: now,
        ),
        isFalse,
      );
    });

    test('Premature completion and audio focus loss decisions trigger recovery and resume', () {
      expect(
        AudioPlayerService.isPrematureCompletion(
          position: const Duration(seconds: 40),
          duration: const Duration(seconds: 210),
          isMixing: false,
        ),
        isTrue,
      );
      expect(
        AudioPlayerService.isPrematureCompletion(
          position: const Duration(seconds: 205),
          duration: const Duration(seconds: 210),
          isMixing: false,
        ),
        isFalse,
      );

      expect(
        AudioPlayerService.decideAudioInterruption(
          begin: true,
          type: AudioInterruptionType.duck,
          isPlaying: true,
          pausedByInterruption: false,
        ),
        InterruptionAction.duck,
      );
      expect(
        AudioPlayerService.decideAudioInterruption(
          begin: true,
          type: AudioInterruptionType.pause,
          isPlaying: true,
          pausedByInterruption: false,
        ),
        InterruptionAction.pauseForInterruption,
      );
      expect(
        AudioPlayerService.decideAudioInterruption(
          begin: false,
          type: AudioInterruptionType.unknown,
          isPlaying: false,
          pausedByInterruption: true,
        ),
        InterruptionAction.resumeFromInterruption,
      );
    });

    test('LocalAudioProxy falls back to 1 MB bounded Range chunks when upstream returns 403 on unbounded Range', () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final payload = List<int>.generate(4096, (i) => i % 251);
      final seenRanges = <String>[];

      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((HttpRequest req) async {
        final range = req.headers.value(HttpHeaders.rangeHeader) ?? '';
        seenRanges.add(range);
        // Reject open-ended Range: bytes=0- with 403 Forbidden (mimics YouTube throttled/restricted edge)
        if (range == 'bytes=0-' || range.isEmpty) {
          req.response.statusCode = HttpStatus.forbidden;
          await req.response.close();
          return;
        }
        final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range);
        if (m == null) {
          req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          await req.response.close();
          return;
        }
        final start = int.parse(m.group(1)!);
        final reqEnd = int.parse(m.group(2)!);
        final end = reqEnd >= payload.length ? payload.length - 1 : reqEnd;
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'audio/mp4');
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/${payload.length}',
        );
        req.response.headers.contentLength = end - start + 1;
        req.response.add(payload.sublist(start, end + 1));
        await req.response.close();
      });

      final client = HttpClient();
      try {
        final proxiedUrl = await LocalAudioProxy().registerDirect(
          'http://127.0.0.1:${upstream.port}/stream.m4a',
        );
        final req = await client.getUrl(Uri.parse(proxiedUrl));
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-');
        final res = await req.close();
        expect(res.statusCode, HttpStatus.partialContent);
        final received = await res.fold<List<int>>(<int>[], (acc, chunk) {
          acc.addAll(chunk);
          return acc;
        });
        expect(received, equals(payload));
        expect(seenRanges.any((r) => r == 'bytes=0-'), isTrue);
        expect(seenRanges.any((r) => r.startsWith('bytes=0-1048575')), isTrue);
      } finally {
        client.close(force: true);
        await upstream.close(force: true);
        HttpOverrides.global = prevOverrides;
      }
    });
  });

  group('Battery optimization MethodChannel & Settings card', () {
    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      await StorageService().init();
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, null);
    });

    test('AudioPlayerService.isBatteryOptimizationIgnored reflects native status', () async {
      bool ignored = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, (MethodCall call) async {
        if (call.method == 'isBatteryOptimizationIgnored') return ignored;
        return null;
      });

      expect(await AudioPlayerService().isBatteryOptimizationIgnored(), isFalse);
      ignored = true;
      expect(await AudioPlayerService().isBatteryOptimizationIgnored(), isTrue);
    });

    testWidgets('SettingsScreen renders Background Playback & Battery card without overflow when restricted', (
      WidgetTester tester,
    ) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, (MethodCall call) async {
        if (call.method == 'isBatteryOptimizationIgnored') return false;
        return true;
      });

      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => LibraryProvider()),
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider(create: (_) => PlayerProvider()),
          ],
          child: MaterialApp(
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.25)),
              child: child!,
            ),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Background Playback & Battery'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Background Playback & Battery'), findsOneWidget);
      expect(find.text('Allow Unrestricted'), findsOneWidget);
      expect(find.text('App Battery Settings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
