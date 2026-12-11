import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../models/track.dart';
import '../models/ytm_models.dart';
import 'saavn_service.dart';
import 'ytm_innertube_service.dart';

class BoundedAudioCandidate {
  final String url;
  final int totalBytes;
  final String contentType;

  const BoundedAudioCandidate({
    required this.url,
    required this.totalBytes,
    required this.contentType,
  });
}

class _CachedStreamList {
  final List<String> urls;
  final DateTime expiresAt;

  const _CachedStreamList({required this.urls, required this.expiresAt});

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class YoutubeService {
  static final YoutubeService _instance = YoutubeService._internal();
  factory YoutubeService() => _instance;
  YoutubeService._internal() {
    _probeClient.connectionTimeout = const Duration(seconds: 3);
  }

  static const String androidClientUserAgent =
      'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip';

  final YoutubeExplode _yt = YoutubeExplode();
  final YtmInnertubeService _innertube = YtmInnertubeService();
  final http.Client _http = http.Client();
  final HttpClient _probeClient = HttpClient();
  final Map<String, _CachedStreamList> _streamCache = {};

  static const Track trackVioletHour = Track(
    id: '4NRXx6U8ABQ',
    title: 'Blinding Lights',
    artist: 'The Weeknd',
    durationSec: 200,
    thumb: 'https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg',
  );

  static const Track trackMoonstruck = Track(
    id: 'TUVcZfQe-Kw',
    title: 'Levitating',
    artist: 'Dua Lipa',
    durationSec: 203,
    thumb: 'https://i.ytimg.com/vi/TUVcZfQe-Kw/hqdefault.jpg',
  );

  static const Track trackTidal = Track(
    id: 'GCdwKhTtNNw',
    title: 'Sweater Weather',
    artist: 'The Neighbourhood',
    durationSec: 240,
    thumb: 'https://i.ytimg.com/vi/GCdwKhTtNNw/hqdefault.jpg',
  );

  static const Track trackUndertow = Track(
    id: 'V9PVRfjEBTI',
    title: 'Birds of a Feather',
    artist: 'Billie Eilish',
    durationSec: 210,
    thumb: 'https://i.ytimg.com/vi/V9PVRfjEBTI/hqdefault.jpg',
  );

  static const Track trackSundown = Track(
    id: 'H5v3kku4y6Q',
    title: 'As It Was',
    artist: 'Harry Styles',
    durationSec: 167,
    thumb: 'https://i.ytimg.com/vi/H5v3kku4y6Q/hqdefault.jpg',
  );

  static const Track trackBlueRoom = Track(
    id: 'JGwWNGJdvx8',
    title: 'Shape of You',
    artist: 'Ed Sheeran',
    durationSec: 233,
    thumb: 'https://i.ytimg.com/vi/JGwWNGJdvx8/hqdefault.jpg',
  );

  static const Track trackOrbit = Track(
    id: 'ApXoWvfEYVU',
    title: 'Sunflower',
    artist: 'Post Malone, Swae Lee',
    durationSec: 158,
    thumb: 'https://i.ytimg.com/vi/ApXoWvfEYVU/hqdefault.jpg',
  );

  static const Track trackSatellite = Track(
    id: 'K3Qzzggn--s',
    title: 'Slow Dancing in the Dark',
    artist: 'Joji',
    durationSec: 218,
    thumb: 'https://i.ytimg.com/vi/K3Qzzggn--s/hqdefault.jpg',
  );

  static List<Track> getCuratedAfterHours() => [
        trackVioletHour,
        trackMoonstruck,
        trackUndertow,
        trackSundown,
      ];

  static List<Track> getCuratedDeepFocus() => [
        trackTidal,
        trackBlueRoom,
        trackOrbit,
        trackSatellite,
      ];

  static List<Track> getCuratedSlowBurn() => [
        trackSundown,
        trackUndertow,
        trackVioletHour,
        trackMoonstruck,
      ];

  static List<Track> getCuratedTopHits() => [
        trackVioletHour,
        trackMoonstruck,
        trackTidal,
        trackSundown,
        const Track(
          id: 'ic8j13piAhQ',
          title: 'Cruel Summer',
          artist: 'Taylor Swift',
          durationSec: 178,
          thumb: 'https://i.ytimg.com/vi/ic8j13piAhQ/hqdefault.jpg',
        ),
        trackOrbit,
        trackUndertow,
      ];

  static List<Track> getCuratedLateNight() => [
        trackVioletHour,
        trackTidal,
        trackSatellite,
        const Track(
          id: '34Na4j8AVgA',
          title: 'Starboy',
          artist: 'The Weeknd ft. Daft Punk',
          durationSec: 230,
          thumb: 'https://i.ytimg.com/vi/34Na4j8AVgA/hqdefault.jpg',
        ),
        trackBlueRoom,
      ];

  static List<Track> getCuratedChill() => [
        const Track(
          id: '9_quEmGP6YI',
          title: 'Snowman',
          artist: 'WYS',
          durationSec: 195,
          thumb: 'https://i.ytimg.com/vi/9_quEmGP6YI/hqdefault.jpg',
        ),
        const Track(
          id: 'BIwGZbKXUro',
          title: 'lofi coffee shop',
          artist: 'nightcity.',
          durationSec: 114,
          thumb: 'https://i.ytimg.com/vi/BIwGZbKXUro/hqdefault.jpg',
        ),
        const Track(
          id: 'hoDvh7v9QP0',
          title: 'Synthetic',
          artist: 'The Midnight',
          durationSec: 200,
          thumb: 'https://i.ytimg.com/vi/hoDvh7v9QP0/hqdefault.jpg',
        ),
        trackSatellite,
      ];

  Future<List<YtmHomeShelf>> getYtmHomeShelves() => _innertube.getHomeShelves();
  Future<YtmHomePage> getYtmHomePage({String? continuation}) =>
      _innertube.getHomePage(continuation: continuation);

  static const Map<String, List<String>> _moodQueries = {
    'all': ['top hits 2026 music', 'trending viral hits', 'indie pop gems', 'electronic dance hits', 'late night r&b'],
    'upbeat': ['upbeat pop dance hits', 'feel good party songs', 'workout motivation edm', 'electro pop anthems'],
    'chill': ['chill lofi beats', 'acoustic chill songs', 'ambient indie relaxing', 'sunday morning acoustic'],
    'focus': ['deep focus instrumental', 'ambient study beats', 'cinematic instrumental', 'minimal electronic focus'],
    'latenight': ['late night drive music', 'moody r&b slow jams', 'midnight synthwave', 'after hours chill'],
    'throwbacks': ['2000s classic hits', '90s pop rock classics', 'greatest throwback anthems', '80s synthwave classics'],
  };

  Future<Map<String, List<Track>>> getHomeSuggestions({
    List<Track> seeds = const [],
    List<String> artists = const [],
    String mood = 'all',
    int page = 0,
  }) async {
    final out = <String, List<Track>>{};
    final saavn = SaavnService();
    final cleanMood = _moodQueries.containsKey(mood) ? mood : 'all';

    try {
      if (seeds.isNotEmpty && (cleanMood == 'all' || page == 0)) {
        final seed = seeds[page % seeds.length];
        if (seed.cleanId.isNotEmpty && !seed.id.startsWith('saavn:')) {
          final rel = await getRadio(
            seed.cleanId,
            title: seed.title,
            artist: seed.artist,
            limit: 12,
          ).timeout(const Duration(seconds: 5), onTimeout: () => const <Track>[]);
          if (rel.isNotEmpty) {
            out['Similar to ${seed.title}'] = rel.take(10).toList();
          }
        }
      }

      final queries = <MapEntry<String, String>>[];
      if (cleanMood == 'all' && artists.isNotEmpty) {
        final art = artists[page % artists.length];
        if (art.isNotEmpty) {
          queries.add(MapEntry('More vibes like $art', '$art hits'));
        }
      }
      final moodList = _moodQueries[cleanMood]!;
      final q = moodList[page % moodList.length];
      final labelMap = const {
        'all': 'Fresh Discoveries',
        'upbeat': 'Upbeat & Energetic Picks',
        'chill': 'Chill & Unwind Mix',
        'focus': 'Deep Focus Sessions',
        'latenight': 'Late Night Vibes',
        'throwbacks': 'Timeless Throwbacks',
      };
      queries.add(MapEntry(labelMap[cleanMood] ?? 'Discover', q));

      final res = await Future.wait(queries.map((e) async {
        final songs = await saavn.search(e.value, limit: 10).catchError((_) => <Track>[]);
        return MapEntry(e.key, songs);
      }));
      for (final entry in res) {
        if (entry.value.isNotEmpty) {
          out[entry.key] = entry.value;
        }
      }
    } catch (_) {}

    if (out.isEmpty) {
      if (cleanMood == 'chill') return {'Chill & Relax': getCuratedChill()};
      if (cleanMood == 'focus') return {'Deep Focus': getCuratedDeepFocus()};
      if (cleanMood == 'latenight') return {'Late Night Drive': getCuratedAfterHours()};
      return {'Suggested Mix': getCuratedTopHits()};
    }
    return out;
  }

  Future<YtmSearchResult> searchYtm(String query, String filter) async {
    final res = await _innertube.search(query, filter);
    if (filter == 'songs' && res.songs.isEmpty) {
      final fallback = await search(query, filter: 'songs', limit: 20);
      return YtmSearchResult(songs: fallback);
    }
    if (filter == 'videos' && res.videos.isEmpty) {
      final fallback = await search(query, filter: 'videos', limit: 20);
      return YtmSearchResult(videos: fallback);
    }
    return res;
  }

  Future<YtmAlbum?> getAlbum(String id) => _innertube.getAlbum(id);
  Future<YtmArtist?> getArtist(String id) => _innertube.getArtist(id);
  Future<YtmPlaylistRef?> getYtPlaylist(String id) => _innertube.getPlaylist(id);
  Future<String?> resolveArtistThumb(String name, {String? artistId}) =>
      _innertube.resolveArtistThumb(name, artistId: artistId);

  Future<List<Track>> search(String query, {String? filter, int limit = 25}) async {
    final q = query.trim();
    if (q.isEmpty) return [];

    final f = (filter ?? 'all').toLowerCase();
    // Prefer YT Music Innertube search first: youtube_explode_dart's web search parser
    // throws NoSuchMethodError on some rich search layouts.
    try {
      final ytmFilter = f == 'videos' ? 'videos' : 'songs';
      final ytm = await _innertube.search(q, ytmFilter).timeout(const Duration(seconds: 7));
      final list = ytmFilter == 'videos'
          ? ytm.videos
          : [...ytm.songs, ...ytm.videos];
      if (list.isNotEmpty) {
        return list.take(limit).toList();
      }
    } catch (e) {
      debugPrint('[YoutubeService] Innertube search fallback note ($filter): $e');
    }

    String effectiveQuery = q;
    if (f == 'songs') {
      effectiveQuery = '$q audio';
    } else if (f == 'videos') {
      effectiveQuery = '$q music video';
    } else if (f == 'albums') {
      effectiveQuery = '$q full album';
    } else if (f == 'artists') {
      effectiveQuery = '$q official channel';
    }

    try {
      final searchResults = await _yt.search.search(effectiveQuery).timeout(const Duration(seconds: 7));
      final tracks = <Track>[];
      for (final item in searchResults) {
        if (tracks.length >= limit) break;
        tracks.add(Track(
          id: item.id.value,
          title: item.title,
          artist: item.author,
          durationSec: item.duration?.inSeconds ?? 180,
          thumb: item.thumbnails.highResUrl.isNotEmpty
              ? item.thumbnails.highResUrl
              : 'https://i.ytimg.com/vi/${item.id.value}/hqdefault.jpg',
          type: f == 'videos' ? 'video' : 'song',
        ));
      }
      return tracks;
    } catch (e) {
      debugPrint('[YoutubeService] Search error ($filter): $e');
      return [];
    }
  }

  Future<List<String>> getSuggestions(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];

    try {
      final url = Uri.parse(
          'https://suggestqueries.google.com/complete/search?client=youtube&ds=yt&q=${Uri.encodeComponent(q)}');
      final resp = await _http.get(url).timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final body = resp.body;
        final start = body.indexOf('[[');
        final end = body.indexOf(']]');
        if (start != -1 && end != -1) {
          final inner = body.substring(start + 2, end);
          final parts = inner.split('],[');
          final list = <String>[];
          for (final part in parts) {
            final firstQuote = part.indexOf('"');
            if (firstQuote != -1) {
              final secondQuote = part.indexOf('"', firstQuote + 1);
              if (secondQuote != -1) {
                list.add(part.substring(firstQuote + 1, secondQuote));
              }
            }
          }
          return list.take(8).toList();
        }
      }
    } catch (e) {
      debugPrint('[YoutubeService] Suggestion error: $e');
    }
    return [];
  }

  static Map<String, List<Track>> getInstantHomeFeed() => {
        'Quick Picks': getCuratedTopHits(),
        'Late Night Drive': getCuratedAfterHours(),
        'Chill & Relax': getCuratedChill(),
        'Discovery Mix': getCuratedLateNight(),
        'Focus & Energy': getCuratedDeepFocus(),
      };

  Future<Map<String, List<Track>>> getHomeFeed() async {
    final saavn = SaavnService();
    try {
      final results = await Future.wait([
        saavn.search('top english songs hits 2026', limit: 12),
        saavn.search('trending viral hits', limit: 12),
        saavn.search('top pop synthwave indie hits', limit: 12),
        saavn.search('chill lofi beats', limit: 12),
        saavn.search('late night vibes', limit: 12),
        saavn.search('workout motivation edm', limit: 12),
      ]);

      return {
        'Quick Picks': results[0].isNotEmpty ? results[0] : getCuratedTopHits(),
        'Trending Now': results[1].isNotEmpty ? results[1] : getCuratedLateNight(),
        'Discovery Mix': results[2].isNotEmpty ? results[2] : getCuratedSlowBurn(),
        'Chill & Relax': results[3].isNotEmpty ? results[3] : getCuratedChill(),
        'Late Night': results[4].isNotEmpty ? results[4] : getCuratedAfterHours(),
        'Workout Energy': results[5].isNotEmpty ? results[5] : getCuratedDeepFocus(),
      };
    } catch (_) {
      return getInstantHomeFeed();
    }
  }

  /// Prioritizes streams playable directly by ExoPlayer and DownloadManager without
  /// bounded byte-range chunking: muxed MP4 (`itag=18`) returns HTTP 200 on un-ranged GET,
  /// while adaptive `mp4Audio` (`itag=140`) often requires bounded ranges.
  @visibleForTesting
  static List<T> prioritizeDirectStreams<T>({
    required List<T> mp4Muxed,
    required List<T> mp4Audio,
    required List<T> otherMuxed,
    required List<T> otherAudio,
  }) =>
      [
        ...mp4Muxed.take(2),
        ...otherMuxed.take(1),
        ...mp4Audio.take(2),
        ...otherAudio.take(1),
      ];

  Future<StreamManifest?> _fetchManifest(String cleanId) async {
    for (final client in const [
      YoutubeApiClient.androidSdkless,
      YoutubeApiClient.android,
    ]) {
      try {
        final manifest = await _yt.videos.streamsClient
            .getManifest(
              cleanId,
              ytClients: [client],
              requireWatchPage: false,
            )
            .timeout(const Duration(seconds: 5));
        if (manifest.muxed.isNotEmpty || manifest.audioOnly.isNotEmpty) {
          return manifest;
        }
      } catch (e) {
        debugPrint('[YoutubeService] Manifest fetch note ($cleanId): $e');
      }
    }
    return null;
  }

  /// Resolves verified playable stream URLs for a YouTube video ID.
  /// Prioritizes muxed mp4 (`itag=18`) first and probes with open un-ranged GET
  /// so ExoPlayer and Android DownloadManager never hit HTTP 403.
  Future<List<String>> resolveStreamCandidates(String trackId) async {
    final cleanId = trackId.replaceFirst('yt:', '');
    if (cleanId.isEmpty || cleanId.startsWith('saavn:')) return const [];

    if (_streamCache.containsKey(cleanId)) {
      final cached = _streamCache[cleanId]!;
      if (!cached.isExpired && cached.urls.isNotEmpty) {
        return cached.urls;
      }
      _streamCache.remove(cleanId);
    }

    try {
      final manifest = await _fetchManifest(cleanId);
      if (manifest == null) return const [];

      final mp4Audio = manifest.audioOnly
          .where((s) => s.container.name.toLowerCase() == 'mp4')
          .toList()
        ..sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));

      final otherAudio = manifest.audioOnly
          .where((s) => s.container.name.toLowerCase() != 'mp4')
          .toList()
        ..sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));

      final mp4Muxed = manifest.muxed
          .where((s) => s.container.name.toLowerCase() == 'mp4')
          .toList()
        ..sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));

      final otherMuxed = manifest.muxed
          .where((s) => s.container.name.toLowerCase() != 'mp4')
          .toList()
        ..sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));

      final ordered = prioritizeDirectStreams<StreamInfo>(
        mp4Muxed: mp4Muxed,
        mp4Audio: mp4Audio,
        otherMuxed: otherMuxed,
        otherAudio: otherAudio,
      );

      if (ordered.isEmpty) return const [];

      // Probe top candidates concurrently using an un-ranged GET matching ExoPlayer/DownloadManager.
      final probeResults = await Future.wait(
        ordered.map((s) async {
          final raw = s.url.toString();
          final ok = await _probeStreamUrl(raw);
          return ok ? raw : null;
        }),
      );

      final verified = probeResults.whereType<String>().toList();
      if (verified.isEmpty) return const [];

      _streamCache[cleanId] = _CachedStreamList(
        urls: verified,
        expiresAt: DateTime.now().add(const Duration(hours: 4, minutes: 30)),
      );
      _pruneCache();
      return verified;
    } catch (e) {
      debugPrint('[YoutubeService] resolveStreamCandidates error for $cleanId: $e');
      return const [];
    }
  }

  /// Resolves an adaptive AAC (`mp4` / `itag=140`) stream validated for bounded
  /// 512KB byte-range slicing when no un-ranged direct stream is available.
  Future<BoundedAudioCandidate?> resolveBoundedAudioCandidate(String trackId) async {
    final cleanId = trackId.replaceFirst('yt:', '');
    if (cleanId.isEmpty || cleanId.startsWith('saavn:')) return null;

    try {
      final manifest = await _fetchManifest(cleanId);
      if (manifest == null) return null;

      final mp4Audio = manifest.audioOnly
          .where((s) => s.container.name.toLowerCase() == 'mp4')
          .toList()
        ..sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));

      for (final stream in mp4Audio.take(2)) {
        final raw = stream.url.toString();
        final probedLen = await _probeBoundedSlice(raw, knownTotal: stream.size.totalBytes);
        if (probedLen != null && probedLen > 0) {
          return BoundedAudioCandidate(
            url: raw,
            totalBytes: probedLen,
            contentType: 'audio/mp4',
          );
        }
      }
    } catch (e) {
      debugPrint('[YoutubeService] resolveBoundedAudioCandidate error for $cleanId: $e');
    }
    return null;
  }

  Future<int?> _probeBoundedSlice(String url, {int knownTotal = 0}) async {
    try {
      final req = await _probeClient
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 3));
      req.headers.set('User-Agent', androidClientUserAgent);
      req.headers.set('Range', 'bytes=0-65535');
      final resp = await req.close().timeout(const Duration(seconds: 3));
      if (resp.statusCode != 206 && resp.statusCode != 200) {
        await resp.drain<void>();
        return null;
      }
      int parsedTotal = knownTotal;
      final contentRange = resp.headers.value('content-range');
      if (contentRange != null) {
        final slash = contentRange.lastIndexOf('/');
        if (slash != -1) {
          parsedTotal = int.tryParse(contentRange.substring(slash + 1)) ?? parsedTotal;
        }
      }
      if (parsedTotal <= 0 && resp.statusCode == 200 && resp.contentLength > 0) {
        parsedTotal = resp.contentLength;
      }
      await resp.drain<void>();
      return parsedTotal > 0 ? parsedTotal : null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> resolveStreamUrl(String trackId) async {
    final list = await resolveStreamCandidates(trackId);
    return list.isNotEmpty ? list.first : null;
  }

  Future<bool> _probeStreamUrl(String url) async {
    // Probe with an OPEN (un-ranged) GET so adaptive streams that 403 on a full
    // request are rejected, while muxed (itag 18) streams that return 200 are kept.
    // Read only the first chunk then cancel to avoid downloading the whole file.
    try {
      final req = await _probeClient
          .getUrl(Uri.parse(url))
          .timeout(const Duration(milliseconds: 2200));
      req.headers.set('User-Agent', androidClientUserAgent);
      final resp = await req.close().timeout(const Duration(milliseconds: 2200));
      if (resp.statusCode != 200 && resp.statusCode != 206) {
        unawaited(resp.drain<void>().catchError((_) {}));
        return false;
      }
      final completer = Completer<bool>();
      int received = 0;
      late StreamSubscription<List<int>> sub;
      sub = resp.listen(
        (chunk) {
          received += chunk.length;
          if (received >= 1024 && !completer.isCompleted) {
            completer.complete(true);
            unawaited(sub.cancel().catchError((_) {}));
          }
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete(true);
        },
        onError: (_) {
          if (!completer.isCompleted) completer.complete(false);
        },
        cancelOnError: true,
      );
      return await completer.future
          .timeout(const Duration(milliseconds: 2200), onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  void invalidateStream(String trackId) {
    _streamCache.remove(trackId.replaceFirst('yt:', ''));
  }

  void _pruneCache() {
    _streamCache.removeWhere((_, v) => v.isExpired);
    if (_streamCache.length > 50) {
      final keysToRemove = _streamCache.keys.take(_streamCache.length - 40).toList();
      for (final k in keysToRemove) {
        _streamCache.remove(k);
      }
    }
  }

  static String normalizeTitleKey(String title) {
    var s = title.toLowerCase();
    s = s.replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ');
    s = s.split(RegExp(r'\s+[-|]\s+')).first;
    s = s.replaceAll(
      RegExp(
        r'\b(?:feat|ft|official|lyrics?|lyric video|audio|video|remix|slowed|reverb|sped up|nightcore|cover|live|acoustic|version|8d)\b',
        caseSensitive: false,
      ),
      ' ',
    );
    s = s.replaceAll(RegExp(r'[^a-z0-9\s]'), ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Filters out seed/same-title variants and already-excluded IDs, suppresses
  /// Liked Songs when enough unliked alternatives exist, and shuffles order.
  static List<Track> mixRadioTracks({
    required List<Track> candidates,
    Track? seedTrack,
    String? seedId,
    String? seedTitle,
    Set<String> excludeIds = const {},
    Set<String> likedIds = const {},
    Set<String> likedTitleKeys = const {},
    int limit = 25,
    math.Random? random,
  }) {
    final effectiveSeedId = (seedId ?? seedTrack?.cleanId ?? '').replaceFirst('yt:', '');
    final rawSeedTitle = seedTitle ?? seedTrack?.title ?? '';
    final seedTitleKey = normalizeTitleKey(rawSeedTitle);

    final seenIds = <String>{
      if (effectiveSeedId.isNotEmpty) effectiveSeedId,
      ...excludeIds.map((e) => e.replaceFirst('yt:', '')),
    };
    final seenTitleArtist = <String>{};

    final fresh = <Track>[];
    final likedFallback = <Track>[];

    for (final c in candidates) {
      final cid = c.cleanId;
      if (cid.isEmpty || seenIds.contains(cid)) continue;

      final tKey = normalizeTitleKey(c.title);
      if (seedTitleKey.isNotEmpty && tKey.isNotEmpty && tKey == seedTitleKey) {
        continue;
      }

      final pairKey = '${tKey.isNotEmpty ? tKey : c.title.toLowerCase()}::${c.artist.toLowerCase()}';
      if (seenTitleArtist.contains(pairKey)) continue;

      seenIds.add(cid);
      seenTitleArtist.add(pairKey);

      final isLiked = likedIds.contains(cid) ||
          likedIds.contains(c.id) ||
          (tKey.isNotEmpty && likedTitleKeys.contains(tKey));
      if (isLiked) {
        likedFallback.add(c);
      } else {
        fresh.add(c);
      }
    }

    final rng = random ?? math.Random();
    fresh.shuffle(rng);
    likedFallback.shuffle(rng);

    if (fresh.length >= 5) {
      return fresh.take(limit).toList();
    }
    return [...fresh, ...likedFallback].take(limit).toList();
  }

  Future<List<Track>> getRadio(
    String videoId, {
    String? title,
    String? artist,
    Set<String> excludeIds = const {},
    Set<String> likedIds = const {},
    Set<String> likedTitleKeys = const {},
    int limit = 25,
    math.Random? random,
  }) async {
    final cleanId = videoId.replaceFirst('yt:', '');
    final pool = <Track>[];

    if (!cleanId.startsWith('saavn:')) {
      try {
        final ytmMix = await _innertube.getRadioMix(cleanId, limit: 45);
        pool.addAll(ytmMix);
      } catch (_) {}

      if (pool.length < 10) {
        try {
          final related = await getRelatedTracks(cleanId, limit: limit);
          pool.addAll(related);
        } catch (_) {}
      }
    }

    if (pool.length < 12) {
      final saavn = SaavnService();
      final queries = <String>[];
      final cleanArtist = (artist ?? '').trim();
      if (cleanArtist.isNotEmpty && cleanArtist.toLowerCase() != 'unknown artist') {
        queries.add('$cleanArtist popular songs');
      }
      const discoveryPool = [
        'top english hits 2026',
        'trending viral pop songs',
        'indie electronic chill mix',
        'midnight synthwave r&b',
      ];
      final rng = random ?? math.Random();
      queries.add(discoveryPool[rng.nextInt(discoveryPool.length)]);

      try {
        final fallbackLists = await Future.wait(
          queries.map((q) => saavn.search(q, limit: 15)),
        );
        for (final list in fallbackLists) {
          pool.addAll(list);
        }
      } catch (_) {}
    }

    return mixRadioTracks(
      candidates: pool,
      seedId: cleanId,
      seedTitle: title,
      excludeIds: excludeIds,
      likedIds: likedIds,
      likedTitleKeys: likedTitleKeys,
      limit: limit,
      random: random,
    );
  }

  Future<List<Track>> getRelatedTracks(String videoId, {int limit = 15}) async {
    final cleanId = videoId.replaceFirst('yt:', '');
    try {
      final video = await _yt.videos.get(cleanId).timeout(const Duration(seconds: 5));
      final related = await _yt.videos.getRelatedVideos(video).timeout(const Duration(seconds: 6));
      if (related != null && related.isNotEmpty) {
        return related
            .take(limit)
            .map((item) => Track(
                  id: item.id.value,
                  title: item.title,
                  artist: item.author,
                  durationSec: item.duration?.inSeconds ?? 180,
                  thumb: item.thumbnails.highResUrl.isNotEmpty
                      ? item.thumbnails.highResUrl
                      : 'https://i.ytimg.com/vi/${item.id.value}/hqdefault.jpg',
                ))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<List<Track>> getPlaylistTracks(String playlistIdOrUrl) async {
    try {
      final playlist = await _yt.playlists.get(playlistIdOrUrl);
      final videos = await _yt.playlists.getVideos(playlist.id).take(80).toList();
      return videos
          .map((v) => Track(
                id: v.id.value,
                title: v.title,
                artist: v.author,
                durationSec: v.duration?.inSeconds ?? 180,
                thumb: v.thumbnails.highResUrl.isNotEmpty
                    ? v.thumbnails.highResUrl
                    : 'https://i.ytimg.com/vi/${v.id.value}/hqdefault.jpg',
                album: playlist.title,
              ))
          .toList();
    } catch (e) {
      debugPrint('[YoutubeService] getPlaylistTracks error: $e');
      return [];
    }
  }

  void dispose() {
    _probeClient.close(force: true);
    _http.close();
    _yt.close();
  }
}
