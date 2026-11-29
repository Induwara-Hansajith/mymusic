import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:audio_service/audio_service.dart';
import 'package:mymusic_mobile/models/track.dart';
import 'package:mymusic_mobile/services/local_audio_proxy.dart';
import 'package:mymusic_mobile/services/media_handler.dart';
import 'package:mymusic_mobile/services/audio_player_service.dart';
import 'package:mymusic_mobile/services/youtube_service.dart';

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

  test('MediaNotificationBridge exposes skip, play/pause, stop, and seek controls', () {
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
        MediaAction.stop,
      ],
    );
    expect(playingState.androidCompactActionIndices, [0, 1, 2]);
    expect(playingState.systemActions.contains(MediaAction.seek), isTrue);
    expect(playingState.systemActions.contains(MediaAction.skipToNext), isTrue);
    expect(playingState.systemActions.contains(MediaAction.skipToPrevious), isTrue);
    expect(playingState.processingState, AudioProcessingState.ready);
    expect(playingState.playing, isTrue);
    expect(playingState.repeatMode, AudioServiceRepeatMode.all);
    expect(playingState.shuffleMode, AudioServiceShuffleMode.all);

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

}
