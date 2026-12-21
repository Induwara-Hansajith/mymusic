import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:mymusic_mobile/models/track.dart';
import 'package:mymusic_mobile/services/local_audio_proxy.dart';
import 'package:mymusic_mobile/services/network_quality_service.dart';
import 'package:mymusic_mobile/services/audio_precache_service.dart';
import 'package:mymusic_mobile/services/media_handler.dart';
import 'package:mymusic_mobile/services/notification_visualizer_service.dart';
import 'package:mymusic_mobile/services/audio_player_service.dart';
import 'package:mymusic_mobile/services/saavn_service.dart';
import 'package:mymusic_mobile/services/youtube_service.dart';
import 'package:mymusic_mobile/services/ytm_innertube_service.dart';

void main() {
  test('isLocalAudioPath distinguishes local files from remote stream URLs', () {
    expect(
      AudioPlayerService.isLocalAudioPath(
        'https://aac.saavncdn.com/077/0b02a92687d1ae3369b6859f44872e52_320.mp4',
      ),
      isFalse,
    );
    expect(
      AudioPlayerService.isLocalAudioPath(
        'https://rr1---sn-npoeenez.googlevideo.com/videoplayback?expire=1795&mime=video%2Fmp4',
      ),
      isFalse,
    );
    expect(
      AudioPlayerService.isLocalAudioPath('http://127.0.0.1:8080/track.mp4'),
      isFalse,
    );

    expect(
      AudioPlayerService.isLocalAudioPath('/data/user/0/com.induw.mymusic/app_flutter/downloads/t1.m4a'),
      isTrue,
    );
    expect(
      AudioPlayerService.isLocalAudioPath('C:\\Users\\induw\\Music\\song.mp3'),
      isTrue,
    );
    expect(
      AudioPlayerService.isLocalAudioPath('file:///data/user/0/com.induw.mymusic/files/song.m4a'),
      isTrue,
    );
  });

  test('buildAudioSource routes HTTPS streams to ProgressiveAudioSource with correct headers', () {
    final mediaItem = MediaItem(
      id: '4NRXx6U8ABQ',
      title: 'Blinding Lights',
      artist: 'The Weeknd',
    );

    final saavnSource = AudioPlayerService.buildAudioSource(
      'https://aac.saavncdn.com/077/sample_320.mp4',
      mediaItem,
    ) as ProgressiveAudioSource;
    expect(saavnSource.uri.scheme, 'https');
    expect(saavnSource.headers, isNull);

    final ytSource = AudioPlayerService.buildAudioSource(
      'https://rr2---sn-foo.googlevideo.com/videoplayback?itag=18',
      mediaItem,
    ) as ProgressiveAudioSource;
    expect(ytSource.uri.scheme, 'https');
    expect(
      ytSource.headers?['User-Agent'],
      YoutubeService.androidClientUserAgent,
    );

    final fileSource = AudioPlayerService.buildAudioSource(
      '/data/user/0/com.induw.mymusic/downloads/track.m4a',
      mediaItem,
    ) as ProgressiveAudioSource;
    expect(fileSource.uri.scheme, 'file');
  });

  test('prioritizeDirectStreams places muxed mp4 ahead of adaptive audio', () {
    final ordered = YoutubeService.prioritizeDirectStreams<String>(
      mp4Muxed: ['tag18'],
      mp4Audio: ['tag140', 'tag139'],
      otherMuxed: ['tag22'],
      otherAudio: ['tag251'],
    );

    expect(ordered.first, 'tag18');
    expect(ordered, ['tag18', 'tag22', 'tag140', 'tag139', 'tag251']);
  });

  test('curated playlists contain valid non-empty IDs without dead placeholders', () {
    const deadIds = {
      'd5gx_qLp_i8',
      'K3QzzggA_-s',
      'jfKfPfyJRdk',
      '5yx6BWlEVcY',
      'DWcJFNfaw9c',
      '_7Pz8qE49vY',
    };
    final allCurated = [
      ...YoutubeService.getCuratedAfterHours(),
      ...YoutubeService.getCuratedDeepFocus(),
      ...YoutubeService.getCuratedSlowBurn(),
      ...YoutubeService.getCuratedTopHits(),
      ...YoutubeService.getCuratedLateNight(),
      ...YoutubeService.getCuratedChill(),
    ];
    expect(allCurated, isNotEmpty);
    for (final track in allCurated) {
      expect(track.id, isNotEmpty);
      expect(deadIds.contains(track.cleanId), isFalse,
          reason: 'Track ${track.title} uses stale dead videoId ${track.cleanId}');
    }
  });

  test('MediaNotificationBridge exposes skip, play/pause, like/unlike, stop, and seek controls', () async {
    final playingState = MediaNotificationBridge.buildPlaybackState(
      playing: true,
      processingState: ProcessingState.ready,
      isLoading: false,
      position: const Duration(seconds: 42),
      bufferedPosition: const Duration(seconds: 90),
      speed: 1.0,
      loopMode: LoopMode.all,
      shuffleEnabled: true,
      queueIndex: 2,
    );

    expect(
      playingState.controls.map((c) => c.action).toList(),
      [
        MediaAction.skipToPrevious,
        MediaAction.pause,
        MediaAction.skipToNext,
        MediaAction.custom,
        MediaAction.stop,
      ],
    );
    expect(playingState.controls[3].label, 'Like');
    expect(playingState.controls[3].androidIcon, 'drawable/ic_action_favorite_border');
    expect(
      playingState.controls[3].customAction?.name,
      MediaNotificationBridge.customActionToggleLike,
    );
    expect(playingState.androidCompactActionIndices, [0, 1, 2]);
    expect(playingState.systemActions.contains(MediaAction.seek), isTrue);
    expect(playingState.systemActions.contains(MediaAction.skipToNext), isTrue);
    expect(playingState.systemActions.contains(MediaAction.skipToPrevious), isTrue);
    expect(playingState.processingState, AudioProcessingState.ready);
    expect(playingState.playing, isTrue);
    expect(playingState.repeatMode, AudioServiceRepeatMode.all);
    expect(playingState.shuffleMode, AudioServiceShuffleMode.all);

    final likedState = MediaNotificationBridge.buildPlaybackState(
      playing: true,
      processingState: ProcessingState.ready,
      isLoading: false,
      position: const Duration(seconds: 42),
      bufferedPosition: const Duration(seconds: 90),
      speed: 1.0,
      loopMode: LoopMode.all,
      shuffleEnabled: true,
      queueIndex: 2,
      isLiked: true,
    );
    expect(likedState.controls[3].label, 'Unlike');
    expect(likedState.controls[3].androidIcon, 'drawable/ic_action_favorite');
    expect(
      likedState.controls[3].customAction?.name,
      MediaNotificationBridge.customActionToggleLike,
    );

    var toggleLikeTapped = 0;
    final prevCallback = MediaNotificationBridge.onToggleLike;
    MediaNotificationBridge.onToggleLike = () => toggleLikeTapped++;
    try {
      final handler = MyMusicAudioHandler();
      await handler.customAction(MediaNotificationBridge.customActionToggleLike);
      expect(toggleLikeTapped, 1);
    } finally {
      MediaNotificationBridge.onToggleLike = prevCallback;
    }

    final transitionState = MediaNotificationBridge.buildPlaybackState(
      playing: false,
      processingState: ProcessingState.idle,
      isLoading: true,
      position: Duration.zero,
      bufferedPosition: Duration.zero,
      speed: 1.0,
      loopMode: LoopMode.off,
      shuffleEnabled: false,
    );
    expect(transitionState.processingState, AudioProcessingState.loading);
    expect(transitionState.controls[1].action, MediaAction.play);

    final item = MediaNotificationBridge.toMediaItem(
      const Track(
        id: 'yt:abc',
        title: 'Midnight',
        artist: 'Luna',
        durationSec: 200,
        thumb: 'https://i.ytimg.com/vi/abc/maxresdefault.jpg',
      ),
      contextTitle: 'Night Drive',
    );
    expect(item.album, 'Night Drive');
    expect(item.duration, const Duration(seconds: 200));
    expect(item.artUri.toString(), 'https://i.ytimg.com/vi/abc/hqdefault.jpg');
    expect(item.artist, 'Luna');
    expect(item.artHeaders, isNotNull);

    final lyricItem = MediaNotificationBridge.toMediaItem(
      const Track(
        id: 'yt:abc',
        title: 'Midnight',
        artist: 'Luna',
        durationSec: 200,
        thumb: 'https://i.ytimg.com/vi/abc/hqdefault.jpg',
      ),
      lyricLine: 'Dancing under neon skies',
      nextLyricLine: 'Wait for morning light',
      overrideArtUri: Uri.file('/tmp/notif_viz_1.png'),
    );
    expect(lyricItem.title, 'Midnight');
    expect(lyricItem.artist, '♪ Dancing under neon skies');
    expect(lyricItem.displaySubtitle, '♪ Dancing under neon skies');
    expect(lyricItem.album, 'Luna • ♪ Wait for morning light');
    expect(lyricItem.displayDescription, 'Luna • ♪ Wait for morning light');
    expect(lyricItem.artUri, Uri.file('/tmp/notif_viz_1.png'));
    expect(lyricItem.artHeaders, isNull);
  });

  test('NotificationVisualizerService renders valid animated PNG frames for particle and random visualizers', () async {
    final viz = NotificationVisualizerService();
    const track = Track(
      id: 'yt:viz_test_1',
      title: 'Starlight',
      artist: 'Aurora',
      durationSec: 180,
      thumb: '',
    );

    expect(viz.resolveActiveMode('particles', track.id), 'particles');
    expect(viz.resolveActiveMode('off', track.id), 'off');
    expect(
      NotificationVisualizerService.concreteModes.contains(
        viz.resolveActiveMode('random', track.id, stepBucket: 2),
      ),
      isTrue,
    );

    for (final mode in NotificationVisualizerService.concreteModes) {
      final png = await viz.renderFrameBytes(
        track: track,
        mode: mode,
        positionSec: 4.0,
        hasActiveLyric: true,
      );
      expect(png, isNotNull, reason: 'mode=$mode returned null bytes');
      expect(png!.length, greaterThan(500), reason: 'mode=$mode too small');
      // Verify PNG signature bytes
      expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    }

    final frameA = await viz.renderFrameBytes(
      track: track,
      mode: 'particles',
      positionSec: 1.0,
      hasActiveLyric: true,
    );
    final frameB = await viz.renderFrameBytes(
      track: track,
      mode: 'particles',
      positionSec: 3.5,
      hasActiveLyric: true,
    );
    expect(frameA, isNot(equals(frameB)));
  });

  test('normalizeTitleKey strips version/remix suffixes so same-song duplicates are detected', () {
    expect(YoutubeService.normalizeTitleKey('Blinding Lights'), 'blinding lights');
    expect(
      YoutubeService.normalizeTitleKey('Blinding Lights (Slowed + Reverb)'),
      'blinding lights',
    );
    expect(
      YoutubeService.normalizeTitleKey('Blinding Lights [Official Audio]'),
      'blinding lights',
    );
    expect(
      YoutubeService.normalizeTitleKey('Blinding Lights - Remix'),
      'blinding lights',
    );
  });

  test('mixRadioTracks excludes same-title variants, recent IDs, and Liked Songs while shuffling', () {
    const seed = Track(
      id: 'seed1',
      title: 'Starboy',
      artist: 'The Weeknd',
      durationSec: 230,
      thumb: '',
    );
    final candidates = [
      const Track(id: 'dup1', title: 'Starboy (Slowed + Reverb)', artist: 'MixChannel', durationSec: 200, thumb: ''),
      const Track(id: 'dup2', title: 'Starboy [Official Video]', artist: 'The Weeknd', durationSec: 210, thumb: ''),
      const Track(id: 'recent1', title: 'Already Played', artist: 'Artist R', durationSec: 180, thumb: ''),
      const Track(id: 'liked1', title: 'Liked Song One', artist: 'Artist L1', durationSec: 180, thumb: ''),
      const Track(id: 'liked2', title: 'Liked Song Two', artist: 'Artist L2', durationSec: 180, thumb: ''),
      const Track(id: 'f1', title: 'After Hours', artist: 'The Weeknd', durationSec: 190, thumb: ''),
      const Track(id: 'f2', title: 'Save Your Tears', artist: 'The Weeknd', durationSec: 195, thumb: ''),
      const Track(id: 'f3', title: 'Midnight City', artist: 'M83', durationSec: 205, thumb: ''),
      const Track(id: 'f4', title: 'Resonance', artist: 'HOME', durationSec: 215, thumb: ''),
      const Track(id: 'f5', title: 'Nightcall', artist: 'Kavinsky', durationSec: 225, thumb: ''),
      const Track(id: 'f6', title: 'Instant Crush', artist: 'Daft Punk', durationSec: 235, thumb: ''),
    ];

    final outA = YoutubeService.mixRadioTracks(
      candidates: candidates,
      seedTrack: seed,
      excludeIds: const {'recent1'},
      likedIds: const {'liked1'},
      likedTitleKeys: const {'liked song two'},
      limit: 10,
      random: math.Random(1),
    );
    final outB = YoutubeService.mixRadioTracks(
      candidates: candidates,
      seedTrack: seed,
      excludeIds: const {'recent1'},
      likedIds: const {'liked1'},
      likedTitleKeys: const {'liked song two'},
      limit: 10,
      random: math.Random(42),
    );

    final idsA = outA.map((t) => t.cleanId).toList();
    expect(idsA, isNot(contains('seed1')));
    expect(idsA, isNot(contains('dup1')));
    expect(idsA, isNot(contains('dup2')));
    expect(idsA, isNot(contains('recent1')));
    expect(idsA, isNot(contains('liked1')));
    expect(idsA, isNot(contains('liked2')));
    expect(idsA.toSet(), {'f1', 'f2', 'f3', 'f4', 'f5', 'f6'});
    expect(outA.map((t) => t.id).toList(), isNot(equals(outB.map((t) => t.id).toList())));
    expect(YoutubeService.sharesArtist(seed, outA.first), isFalse);
    for (int i = 1; i < outA.length; i++) {
      expect(YoutubeService.sharesArtist(outA[i - 1], outA[i]), isFalse);
    }
  });

  test('normalizeTitleKey preserves non-Latin Unicode scripts and diversifies skewed artist pools', () {
    expect(YoutubeService.normalizeTitleKey('සඳ කිනිති (Cover)'), 'සඳ කිනිති');

    final skewed = [
      const Track(id: 'a1', title: 'A1', artist: 'Artist A', durationSec: 180, thumb: ''),
      const Track(id: 'a2', title: 'A2', artist: 'Artist A', durationSec: 180, thumb: ''),
      const Track(id: 'a3', title: 'A3', artist: 'Artist A, Guest', durationSec: 180, thumb: ''),
      const Track(id: 'a4', title: 'A4', artist: 'Artist A', durationSec: 180, thumb: ''),
      const Track(id: 'b1', title: 'B1', artist: 'Artist B', durationSec: 180, thumb: ''),
      const Track(id: 'c1', title: 'C1', artist: 'Artist C', durationSec: 180, thumb: ''),
      const Track(id: 'd1', title: 'D1', artist: 'Artist D', durationSec: 180, thumb: ''),
      const Track(id: 'e1', title: 'E1', artist: 'Artist E', durationSec: 180, thumb: ''),
    ];
    final div = YoutubeService.diversifyTracks(
      skewed,
      prevArtist: 'Artist A',
      random: math.Random(17),
    );
    expect(div.length, skewed.length);
    expect(
      YoutubeService.sharesArtist(
        const Track(id: 'seed', title: 'S', artist: 'Artist A', durationSec: 180, thumb: ''),
        div.first,
      ),
      isFalse,
    );
    for (int i = 1; i < div.length; i++) {
      expect(YoutubeService.sharesArtist(div[i - 1], div[i]), isFalse);
    }
  });

  test('AudioPlayerService.diversifyRemainingQueue preserves Play Next tracks and prevents same-artist streaks', () {
    final queue = [
      const Track(id: 'cur', title: 'Current', artist: 'Artist A', durationSec: 180, thumb: ''),
      const Track(id: 'pin1', title: 'Play Next Same Artist', artist: 'Artist A', durationSec: 180, thumb: ''),
      const Track(id: 'u1', title: 'Up 1', artist: 'Artist A', durationSec: 180, thumb: ''),
      const Track(id: 'u2', title: 'Up 2', artist: 'Artist A', durationSec: 180, thumb: ''),
      const Track(id: 'u3', title: 'Up 3', artist: 'Artist B', durationSec: 180, thumb: ''),
      const Track(id: 'u4', title: 'Up 4', artist: 'Artist C', durationSec: 180, thumb: ''),
      const Track(id: 'u5', title: 'Up 5', artist: 'Artist D', durationSec: 180, thumb: ''),
    ];
    final nextQueue = AudioPlayerService.diversifyRemainingQueue(
      queue: queue,
      currentIndex: 0,
      pinnedPlayNextCount: 1,
      random: math.Random(55),
    );
    expect(nextQueue[0].id, 'cur');
    expect(nextQueue[1].id, 'pin1');
    expect(YoutubeService.sharesArtist(nextQueue[1], nextQueue[2]), isFalse);
    for (int i = 3; i < nextQueue.length; i++) {
      expect(YoutubeService.sharesArtist(nextQueue[i - 1], nextQueue[i]), isFalse);
    }
  });

  test('LocalAudioProxy serves direct and bounded byte-range slices over loopback', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sampleBytes = List<int>.generate(20, (i) => i + 65); // 'A'..'T'
    upstream.listen((req) async {
      final range = req.headers.value(HttpHeaders.rangeHeader);
      if (range != null) {
        final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range);
        if (m != null) {
          final start = int.parse(m.group(1)!);
          final end = int.parse(m.group(2)!).clamp(start, sampleBytes.length - 1);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/${sampleBytes.length}');
          req.response.headers.set(HttpHeaders.contentLengthHeader, '${end - start + 1}');
          req.response.add(sampleBytes.sublist(start, end + 1));
          await req.response.close();
          return;
        }
      }
      req.response.statusCode = HttpStatus.ok;
      req.response.headers.set(HttpHeaders.contentLengthHeader, '${sampleBytes.length}');
      req.response.add(sampleBytes);
      await req.response.close();
    });

    final proxy = LocalAudioProxy();
    final boundedUrl = await proxy.registerBounded(
      url: 'http://127.0.0.1:${upstream.port}/audio.m4a',
      totalBytes: sampleBytes.length,
      contentType: 'audio/mp4',
    );
    final client = HttpClient();
    final req = await client.getUrl(Uri.parse(boundedUrl));
    req.headers.set(HttpHeaders.rangeHeader, 'bytes=2-5');
    final resp = await req.close();
    expect(resp.statusCode, HttpStatus.partialContent);
    expect(resp.headers.value(HttpHeaders.contentRangeHeader), 'bytes 2-5/20');
    final body = await resp.expand((c) => c).toList();
    expect(body, [67, 68, 69, 70]);

    client.close(force: true);
    await upstream.close(force: true);
  });

  test('SaavnService.isAccurateMatch rejects instrumentals, karaoke, covers, and duration mismatches', () {
    // Rejects 8-bit emulation / karaoke / cover artists even when songwriter credit matches
    expect(
      SaavnService.isAccurateMatch(
        {
          'title': 'Stay (16-Bit The Kid Laroi & Justin Bieber Emulation)',
          'subtitle': 'Arcade Player - The Impossible Game Soundtrack, Vol. 66',
          'more_info': {
            'album': 'The Impossible Game Soundtrack, Vol. 66',
            'duration': '155',
            'music': 'The Kid LAROI, Justin Bieber',
            'artistMap': {
              'primary_artists': [{'name': 'Arcade Player'}],
            },
          },
        },
        'STAY',
        'The Kid LAROI, Justin Bieber',
        expectedDurationSec: 142,
      ),
      isFalse,
    );

    expect(
      SaavnService.isAccurateMatch(
        {
          'title': 'Perfect (Originally Perfomed By Ed Sheeran) (Melody Karaoke Version)',
          'subtitle': 'ZZang KARAOKE',
          'more_info': {
            'album': 'ZZang KARAOKE Greatest POP Vol.10',
            'duration': '262',
            'music': 'Ed Sheeran',
            'artistMap': {
              'primary_artists': [{'name': 'ZZang KARAOKE'}],
            },
          },
        },
        'Perfect',
        'Ed Sheeran',
        expectedDurationSec: 263,
      ),
      isFalse,
    );

    // Rejects songwriter-only cover artists like The Piano Guys or Key by Key
    expect(
      SaavnService.isAccurateMatch(
        {
          'title': 'Dancin (Piano Version)',
          'subtitle': 'Key by Key - Dancin (Piano Version)',
          'more_info': {
            'album': 'Dancin (Piano Version)',
            'duration': '199',
            'music': 'Aaron Smith, Shalyn Walker',
            'artistMap': {
              'primary_artists': [{'name': 'Key by Key'}],
            },
          },
        },
        'Dancin',
        'Aaron Smith',
        expectedDurationSec: 199,
      ),
      isFalse,
    );

    // Rejects unrelated title collisions ("Shape" by Kaka vs "Shape of You Hardtekk")
    expect(
      SaavnService.isAccurateMatch(
        {
          'title': 'Shape',
          'subtitle': 'Kaka - Another Side',
          'more_info': {
            'album': 'Another Side',
            'duration': '199',
            'artistMap': {
              'primary_artists': [{'name': 'Kaka'}],
            },
          },
        },
        'Shape of You Hardtekk (Slowed)',
        'GoldZoro',
        expectedDurationSec: 257,
      ),
      isFalse,
    );

    // Rejects duration mismatch even if title & primary artist match
    expect(
      SaavnService.isAccurateMatch(
        {
          'title': 'Dancin',
          'subtitle': 'Aaron Smith - Dancin',
          'more_info': {
            'album': 'Dancin',
            'duration': '80',
            'artistMap': {
              'primary_artists': [{'name': 'Aaron Smith'}],
            },
          },
        },
        'Dancin',
        'Aaron Smith',
        expectedDurationSec: 199,
      ),
      isFalse,
    );

    // Accepts genuine vocal match by primary performer
    expect(
      SaavnService.isAccurateMatch(
        {
          'title': 'Perfect',
          'subtitle': 'Ed Sheeran - ÷',
          'more_info': {
            'album': '÷',
            'duration': '263',
            'music': 'Ed Sheeran',
            'artistMap': {
              'primary_artists': [{'name': 'Ed Sheeran'}],
            },
          },
        },
        'Perfect',
        'Ed Sheeran',
        expectedDurationSec: 263,
      ),
      isTrue,
    );
  });

  test('YoutubeService.headersForStreamUrl and isCandidateMatch guard stream UA and fallback relevance', () {
    expect(
      YoutubeService.headersForStreamUrl(
        'https://rr2---sn-foo.googlevideo.com/videoplayback?c=VISIONOS&itag=140',
      )['User-Agent'],
      YoutubeService.safariClientUserAgent,
    );
    expect(
      YoutubeService.headersForStreamUrl(
        'https://rr2---sn-foo.googlevideo.com/videoplayback?c=ANDROID&itag=18',
      )['User-Agent'],
      YoutubeService.androidClientUserAgent,
    );
    expect(
      YoutubeService.headersForStreamUrl(
        'https://rr2---sn-foo.googlevideo.com/videoplayback?c=IOS&itag=140',
      )['User-Agent'],
      YoutubeService.iosClientUserAgent,
    );

    const target = Track(
      id: 'kIft-LUHHVA',
      title: 'Espresso',
      artist: 'Sabrina Carpenter',
      durationSec: 176,
      thumb: '',
    );
    const pianoCover = Track(
      id: 'lnY8ai0vBBI',
      title: 'espresso (piano instrumental)',
      artist: 'Chilled Pig',
      durationSec: 109,
      thumb: '',
    );
    const realAlt = Track(
      id: 'eVli-tstM5E',
      title: 'Espresso (Official Audio)',
      artist: 'Sabrina Carpenter',
      durationSec: 180,
      thumb: '',
    );
    expect(YoutubeService.isCandidateMatch(pianoCover, target), isFalse);
    expect(YoutubeService.isCandidateMatch(realAlt, target), isTrue);
  });

  test('YtmInnertubeService.rankSearchTracks puts real vocal tracks above karaoke, piano covers, and hour mixes', () {
    const karaoke = Track(
      id: 'bGHgwxqnObc',
      title: 'STAY +1Key No Guide melody Original by The Kid LAROI & Justin Bieber',
      artist: '歌っちゃ王',
      durationSec: 139,
      thumb: '',
    );
    const mix = Track(
      id: 't9I5mPI7y-A',
      title: 'STAY Nonstop Collection Mix 1 Hour',
      artist: 'DJ Mix',
      durationSec: 5249,
      thumb: '',
    );
    const official = Track(
      id: 'XfEMj-z3TtA',
      title: 'STAY',
      artist: 'The Kid LAROI, Justin Bieber',
      durationSec: 142,
      thumb: '',
    );
    final ranked = YtmInnertubeService.rankSearchTracks(
      [karaoke, mix, official],
      'stay kid laroi',
    );
    expect(ranked.first.id, official.id);
    expect(ranked.last.id, karaoke.id);
  });

  test('NetworkQualityService adapts tier with connection speed, metered state, stalls, and manual override', () {
    expect(
      NetworkQualityService.computeAdaptiveTier(
        isConnected: true,
        isMetered: false,
        isCellular: false,
        nativeDownstreamKbps: 25000,
        measuredThroughputKbps: 4200,
      ),
      'high',
    );
    expect(
      NetworkQualityService.computeAdaptiveTier(
        isConnected: true,
        isMetered: true,
        isCellular: true,
        measuredThroughputKbps: 1400,
      ),
      'medium',
    );
    expect(
      NetworkQualityService.computeAdaptiveTier(
        isConnected: true,
        isMetered: true,
        isCellular: true,
        measuredThroughputKbps: 280,
      ),
      'low',
    );
    expect(
      NetworkQualityService.computeAdaptiveTier(
        isConnected: true,
        isMetered: false,
        isCellular: false,
        measuredThroughputKbps: 5000,
        recentStalls: 2,
      ),
      'low',
    );
    expect(
      NetworkQualityService.resolveEffectiveQuality(
        preference: 'high',
        adaptiveTier: 'low',
      ),
      'high',
    );
    expect(NetworkQualityService.normalizePreCacheCount(null), 5);
    expect(NetworkQualityService.normalizePreCacheCount(10), 10);
    expect(NetworkQualityService.normalizePreCacheCount(0), 0);
    expect(
      NetworkQualityService.effectivePreCacheCount(
        requested: 10,
        isConnected: true,
        isMetered: false,
        isCellular: false,
        qualityTier: 'high',
        recentStalls: 0,
        playbackBuffering: false,
      ),
      3,
    );
    expect(
      NetworkQualityService.effectivePreCacheCount(
        requested: 10,
        isConnected: true,
        isMetered: false,
        isCellular: true,
        qualityTier: 'high',
        recentStalls: 0,
        playbackBuffering: false,
      ),
      1,
    );
    expect(
      NetworkQualityService.effectivePreCacheCount(
        requested: 5,
        isConnected: true,
        isMetered: false,
        isCellular: false,
        qualityTier: 'high',
        recentStalls: 0,
        playbackBuffering: true,
      ),
      0,
    );
  });

  test('YoutubeService quality sorting and Saavn bitrate variants obey low, medium, and high tiers', () {
    final formats = [
      (name: 'muxed_360', bps: 650000, muxed: true),
      (name: 'aac_128', bps: 128000, muxed: false),
      (name: 'aac_48', bps: 48000, muxed: false),
    ];

    final lowAudio = YoutubeService.sortFormatsForQuality(
      formats.where((f) => !f.muxed),
      (f) => f.bps,
      quality: 'low',
    );
    expect(lowAudio.map((f) => f.name).toList(), ['aac_48', 'aac_128']);

    final medAudio = YoutubeService.sortFormatsForQuality(
      formats.where((f) => !f.muxed),
      (f) => f.bps,
      quality: 'medium',
    );
    expect(medAudio.first.name, 'aac_128');

    final lowDirect = YoutubeService.prioritizeDirectStreamsForQuality<String>(
      mp4Muxed: ['muxed_360'],
      mp4Audio: ['aac_48', 'aac_128'],
      otherMuxed: [],
      otherAudio: [],
      quality: 'low',
    );
    expect(lowDirect.first, 'aac_48');

    final saavn = SaavnService();
    const plain96 = 'https://aac.saavncdn.com/077/sample_96.mp4';
    final lowSaavn = saavn.selectStreamsForUrl(plain96, true, quality: 'low');
    expect(lowSaavn.first.bitrate, 96);
    expect(lowSaavn.any((s) => s.bitrate == 320), isFalse);

    final medSaavn = saavn.selectStreamsForUrl(plain96, true, quality: 'medium');
    expect(medSaavn.first.bitrate, 160);

    final highSaavn = saavn.selectStreamsForUrl(plain96, true, quality: 'high');
    expect(highSaavn.first.bitrate, 320);
  });

  test('AudioPreCacheService slices next 5 or 10 tracks, caches over HTTP, and enforces LRU eviction', () async {
    final queue = List<Track>.generate(
      15,
      (i) => Track(
        id: 't$i',
        title: 'Track $i',
        artist: 'Artist',
        durationSec: 180,
        thumb: '',
      ),
    );
    final picked5 = AudioPreCacheService.selectUpcomingTracks(
      queue: queue,
      currentIndex: 1,
      count: 5,
      downloadedIds: {'t3'},
    );
    expect(picked5.map((t) => t.id).toList(), ['t2', 't4', 't5', 't6', 't7']);

    final picked10 = AudioPreCacheService.selectUpcomingTracks(
      queue: queue,
      currentIndex: 1,
      count: 10,
      downloadedIds: {'t3'},
    );
    expect(picked10.length, 10);
    expect(picked10.first.id, 't2');
    expect(picked10.last.id, 't12');

    final tmpDir = await Directory.systemTemp.createTemp('mymusic_precache_test_');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.statusCode = HttpStatus.ok;
      req.response.add(List<int>.filled(8192, 65));
      await req.response.close();
    });

    try {
      await AudioPreCacheService.instance.configureForTesting(tmpDir);
      final url = 'http://127.0.0.1:${server.port}/audio.m4a';
      await AudioPreCacheService.instance.preCacheTrack(
        track: queue[2],
        qualityTier: 'low',
        resolveUrls: () async => [url],
        maxBytesOverride: 10000,
      );
      await AudioPreCacheService.instance.preCacheTrack(
        track: queue[4],
        qualityTier: 'low',
        resolveUrls: () async => [url],
        maxBytesOverride: 10000,
      );

      expect(await AudioPreCacheService.instance.getCachedFile('t2', 'low'), isNull);
      expect(await AudioPreCacheService.instance.getCachedFile('t4', 'low'), isNotNull);
      expect(
        await AudioPreCacheService.instance.getCachedFile('t4', 'high', allowAnyCachedTier: false),
        isNull,
      );
      expect(
        await AudioPreCacheService.instance.getCachedFile('t4', 'high', allowAnyCachedTier: true),
        isNotNull,
      );
    } finally {
      await AudioPreCacheService.instance.clear();
      await server.close(force: true);
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    }
  });

  test('AudioPreCacheService never commits truncated files and resumes Range drops cleanly', () async {
    final tmpDir = await Directory.systemTemp.createTemp('mymusic_trunc_test_');
    final full = List<int>.generate(16384, (i) => i % 251);
    final rawServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    rawServer.listen((sock) async {
      final buf = <int>[];
      await for (final chunk in sock) {
        buf.addAll(chunk);
        final reqStr = String.fromCharCodes(buf);
        if (!reqStr.contains('\r\n\r\n')) continue;
        final isAlwaysTrunc = reqStr.contains('/always-trunc');
        final rangeMatch = RegExp(r'Range:\s*bytes=(\d+)-(\d*)', caseSensitive: false).firstMatch(reqStr);
        if (isAlwaysTrunc || rangeMatch == null) {
          sock.add(
            'HTTP/1.1 200 OK\r\nContent-Type: audio/mp4\r\nContent-Length: ${full.length}\r\nConnection: close\r\n\r\n'
                .codeUnits,
          );
          sock.add(full.sublist(0, 6144));
          await sock.flush();
          sock.destroy();
          return;
        }
        final start = int.parse(rangeMatch.group(1)!);
        final end = rangeMatch.group(2)!.isEmpty
            ? full.length - 1
            : math.min(full.length - 1, int.parse(rangeMatch.group(2)!));
        final slice = full.sublist(start, end + 1);
        sock.add(
          'HTTP/1.1 206 Partial Content\r\nContent-Type: audio/mp4\r\nContent-Range: bytes $start-$end/${full.length}\r\nContent-Length: ${slice.length}\r\nConnection: close\r\n\r\n'
              .codeUnits,
        );
        sock.add(slice);
        await sock.flush();
        await sock.close();
        return;
      }
    });

    try {
      await AudioPreCacheService.instance.configureForTesting(tmpDir);
      const badTrack = Track(id: 'trunc1', title: 'T', artist: 'A', durationSec: 180, thumb: '');
      final bad = await AudioPreCacheService.instance.preCacheTrack(
        track: badTrack,
        qualityTier: 'low',
        resolveUrls: () async => ['http://127.0.0.1:${rawServer.port}/always-trunc'],
      );
      expect(bad, isNull);
      expect(await AudioPreCacheService.instance.getCachedFile('trunc1', 'low'), isNull);

      const goodTrack = Track(id: 'resume1', title: 'R', artist: 'A', durationSec: 180, thumb: '');
      final good = await AudioPreCacheService.instance.preCacheTrack(
        track: goodTrack,
        qualityTier: 'low',
        resolveUrls: () async => ['http://127.0.0.1:${rawServer.port}/resume'],
      );
      expect(good, isNotNull);
      expect(await good!.readAsBytes(), equals(full));
    } finally {
      await AudioPreCacheService.instance.clear();
      await rawServer.close();
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    }
  });

  test('LocalAudioProxy._serveBounded retries transient 503 slice failure mid-stream without truncating song', () async {
    final full = List<int>.generate(620 * 1024, (i) => i % 247);
    int secondSliceCalls = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final range = req.headers.value(HttpHeaders.rangeHeader) ?? 'bytes=0-';
      final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range)!;
      final start = int.parse(m.group(1)!);
      final end = m.group(2)!.isEmpty
          ? full.length - 1
          : math.min(full.length - 1, int.parse(m.group(2)!));
      if (start >= 512 * 1024) {
        secondSliceCalls++;
        if (secondSliceCalls == 1) {
          req.response.statusCode = HttpStatus.serviceUnavailable;
          await req.response.close();
          return;
        }
      }
      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/${full.length}');
      req.response.contentLength = end - start + 1;
      req.response.add(full.sublist(start, end + 1));
      await req.response.close();
    });

    final client = HttpClient();
    try {
      final pUrl = await LocalAudioProxy().registerBounded(
        url: 'http://127.0.0.1:${server.port}/chunked',
        totalBytes: full.length,
        contentType: 'audio/mp4',
      );
      final req = await client.getUrl(Uri.parse(pUrl));
      final res = await req.close();
      final bytes = <int>[];
      await for (final c in res) {
        bytes.addAll(c);
      }
      expect(secondSliceCalls, greaterThanOrEqualTo(2));
      expect(bytes.length, full.length);
      expect(bytes, equals(full));
    } finally {
      client.close(force: true);
      await server.close(force: true);
    }
  });

  test('AudioPlayerService interruption handling ducks notifications without stopping and resumes on end', () {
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
        begin: false,
        type: AudioInterruptionType.duck,
        isPlaying: true,
        pausedByInterruption: false,
      ),
      InterruptionAction.restoreVolume,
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
    expect(
      AudioPlayerService.decideAudioInterruption(
        begin: false,
        type: AudioInterruptionType.pause,
        isPlaying: false,
        pausedByInterruption: false,
      ),
      InterruptionAction.restoreVolume,
    );

    expect(
      AudioPlayerService.isPrematureCompletion(
        position: const Duration(seconds: 65),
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
      AudioPlayerService.isPrematureCompletion(
        position: const Duration(seconds: 65),
        duration: const Duration(seconds: 210),
        isMixing: true,
      ),
      isFalse,
    );
  });

  test('LocalAudioProxy.addressFamilyForSignedUrl and YoutubeService.playerClientFamilyOrder handle IPv4/IPv6 dual-stack URLs', () {
    expect(
      LocalAudioProxy.addressFamilyForSignedUrl(
        'https://rr2---sn-foo.googlevideo.com/videoplayback?ip=2a09%3Abac1%3A4300%3Af8%3A%3A29e%3A5b&itag=140',
      ),
      InternetAddressType.IPv6,
    );
    expect(
      LocalAudioProxy.addressFamilyForSignedUrl(
        'https://rr2---sn-foo.googlevideo.com/videoplayback?ip=142.251.72.162&itag=140',
      ),
      InternetAddressType.IPv4,
    );
    expect(
      LocalAudioProxy.addressFamilyForSignedUrl(
        'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
      ),
      isNull,
    );

    expect(
      YoutubeService.playerClientFamilyOrder(null),
      [InternetAddressType.IPv4, InternetAddressType.IPv6],
    );
    expect(
      YoutubeService.playerClientFamilyOrder(InternetAddressType.IPv4),
      [InternetAddressType.IPv4, InternetAddressType.IPv6],
    );
    expect(
      YoutubeService.playerClientFamilyOrder(InternetAddressType.IPv6),
      [InternetAddressType.IPv6, InternetAddressType.IPv4],
    );
  });

  test('LocalAudioProxy._serveBounded resumes from exact cursor when first slice truncates early', () async {
    final full = List<int>.generate(600 * 1024, (i) => (i * 31) % 251);
    final rawServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final seenRanges = <String>[];
    int requestNum = 0;

    rawServer.listen((sock) async {
      final buf = <int>[];
      await for (final chunk in sock) {
        buf.addAll(chunk);
        final reqStr = String.fromCharCodes(buf);
        if (!reqStr.contains('\r\n\r\n')) continue;
        requestNum++;
        final m = RegExp(r'Range:\s*bytes=(\d+)-(\d*)', caseSensitive: false).firstMatch(reqStr)!;
        final start = int.parse(m.group(1)!);
        final reqEnd = m.group(2)!.isEmpty ? full.length - 1 : math.min(full.length - 1, int.parse(m.group(2)!));
        seenRanges.add('$start-$reqEnd');
        final slice = full.sublist(start, reqEnd + 1);
        // Drop the very first slice mid-way (after 100 KB) to simulate TCP truncation.
        if (requestNum == 1 && slice.length > 100 * 1024) {
          sock.add(
            'HTTP/1.1 206 Partial Content\r\nContent-Type: audio/mp4\r\nContent-Range: bytes $start-$reqEnd/${full.length}\r\nContent-Length: ${slice.length}\r\nConnection: close\r\n\r\n'
                .codeUnits,
          );
          sock.add(slice.sublist(0, 100 * 1024));
          await sock.flush();
          sock.destroy();
          return;
        }
        sock.add(
          'HTTP/1.1 206 Partial Content\r\nContent-Type: audio/mp4\r\nContent-Range: bytes $start-$reqEnd/${full.length}\r\nContent-Length: ${slice.length}\r\nConnection: close\r\n\r\n'
              .codeUnits,
        );
        sock.add(slice);
        await sock.flush();
        await sock.close();
        return;
      }
    });

    final client = HttpClient();
    try {
      final pUrl = await LocalAudioProxy().registerBounded(
        url: 'http://127.0.0.1:${rawServer.port}/short-first-slice',
        totalBytes: full.length,
        contentType: 'audio/mp4',
      );
      final req = await client.getUrl(Uri.parse(pUrl));
      final res = await req.close();
      final bytes = <int>[];
      await for (final c in res) {
        bytes.addAll(c);
      }
      expect(seenRanges.length, greaterThanOrEqualTo(2));
      expect(seenRanges[1].startsWith('${100 * 1024}-'), isTrue);
      expect(bytes.length, full.length);
      expect(bytes, equals(full));
    } finally {
      client.close(force: true);
      await rawServer.close();
    }
  });

  test('YoutubeService.rankVerifiedStreamCandidates and AudioPlayerService recovery helpers prevent restart from 0:00', () {
    expect(
      YoutubeService.rankVerifiedStreamCandidates(
        verified: const ['yt-1mb-cap', 'yt-full', 'yt-other-cap'],
        fullRangeVerified: const {'yt-full'},
      ),
      ['yt-full', 'yt-1mb-cap', 'yt-other-cap'],
    );

    expect(
      AudioPlayerService.resolveRecoveryPosition(
        deckPosition: Duration.zero,
        lastKnownPosition: const Duration(seconds: 74),
        sameTrack: true,
      ),
      const Duration(seconds: 74),
    );
    expect(
      AudioPlayerService.resolveRecoveryPosition(
        deckPosition: Duration.zero,
        lastKnownPosition: const Duration(seconds: 74),
        sameTrack: false,
      ),
      Duration.zero,
    );
    expect(
      AudioPlayerService.resolveRecoveryPosition(
        deckPosition: const Duration(seconds: 81),
        lastKnownPosition: const Duration(seconds: 74),
        sameTrack: true,
      ),
      const Duration(seconds: 81),
    );

    expect(
      AudioPlayerService.shouldRejectRecoveryReset(
        isRecovery: true,
        requestedPosition: const Duration(seconds: 65),
        actualPosition: Duration.zero,
      ),
      isTrue,
    );
    expect(
      AudioPlayerService.shouldRejectRecoveryReset(
        isRecovery: true,
        requestedPosition: const Duration(seconds: 65),
        actualPosition: const Duration(seconds: 64),
      ),
      isFalse,
    );
    expect(
      AudioPlayerService.shouldRejectRecoveryReset(
        isRecovery: false,
        requestedPosition: const Duration(seconds: 65),
        actualPosition: Duration.zero,
      ),
      isFalse,
    );

    expect(
      AudioPlayerService.shouldResetRecoveryCount(
        currentPosition: const Duration(seconds: 72),
        recoveryAnchorPosition: const Duration(seconds: 65),
      ),
      isFalse,
    );
    expect(
      AudioPlayerService.shouldResetRecoveryCount(
        currentPosition: const Duration(seconds: 82),
        recoveryAnchorPosition: const Duration(seconds: 65),
      ),
      isTrue,
    );
  });

  test('YoutubeService.pastCutoffRangeHeader probes past 1.5 MB / 2 MB and shortens limited cache TTL', () {
    expect(
      YoutubeService.pastCutoffRangeHeader('https://aac.saavncdn.com/foo/bar_320.mp4'),
      isNull,
    );
    expect(
      YoutubeService.pastCutoffRangeHeader(
        'https://rr1---sn.googlevideo.com/videoplayback?itag=140&clen=800000',
      ),
      isNull,
    );
    expect(
      YoutubeService.pastCutoffRangeHeader(
        'https://rr1---sn.googlevideo.com/videoplayback?itag=140&clen=1666892',
      ),
      'bytes=1500000-1501023',
    );
    expect(
      YoutubeService.pastCutoffRangeHeader(
        'https://rr1---sn.googlevideo.com/videoplayback?itag=140&clen=4146321',
      ),
      'bytes=2097152-2098175',
    );
    expect(
      YoutubeService.pastCutoffRangeHeader(
        'https://rr1---sn.googlevideo.com/videoplayback?itag=140',
        knownTotalBytes: 2868185,
      ),
      'bytes=2097152-2098175',
    );
    expect(
      YoutubeService.pastCutoffRangeHeader(
        'https://rr1---sn.googlevideo.com/videoplayback?itag=140',
      ),
      'bytes=1500000-1501023',
    );
    expect(
      YoutubeService.streamCacheTtl(hasFullRangeCandidate: true),
      const Duration(hours: 4, minutes: 30),
    );
    expect(
      YoutubeService.streamCacheTtl(hasFullRangeCandidate: false),
      const Duration(minutes: 2),
    );
    expect(
      YoutubeService.shouldTryVisionOsFallback(
        alreadyVisionOs: false,
        hasOver1MbFormat: true,
        hasVerifiedOver1MbCandidate: false,
        hasAnyFullRangeCandidate: true,
      ),
      isTrue,
    );
    expect(
      YoutubeService.shouldTryVisionOsFallback(
        alreadyVisionOs: false,
        hasOver1MbFormat: true,
        hasVerifiedOver1MbCandidate: true,
        hasAnyFullRangeCandidate: true,
      ),
      isFalse,
    );
    expect(
      YoutubeService.shouldTryVisionOsFallback(
        alreadyVisionOs: true,
        hasOver1MbFormat: true,
        hasVerifiedOver1MbCandidate: false,
        hasAnyFullRangeCandidate: false,
      ),
      isFalse,
    );
    expect(
      YoutubeService.shouldTryVisionOsFallback(
        alreadyVisionOs: false,
        hasOver1MbFormat: false,
        hasVerifiedOver1MbCandidate: false,
        hasAnyFullRangeCandidate: true,
      ),
      isFalse,
    );
  });
}
