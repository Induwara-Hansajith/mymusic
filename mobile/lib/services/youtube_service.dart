import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/track.dart';
import '../models/ytm_models.dart';
import 'local_audio_proxy.dart';
import 'network_quality_service.dart';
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

class _CachedFormatList {
  final List<_DirectFormat> formats;
  final DateTime expiresAt;

  const _CachedFormatList({required this.formats, required this.expiresAt});

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class _WatchSession {
  final String cookieHeader;
  final String visitorData;
  final int? sts;
  final DateTime expiresAt;

  const _WatchSession({
    required this.cookieHeader,
    required this.visitorData,
    required this.sts,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class _DirectFormat {
  final String url;
  final int itag;
  final bool isMuxed;
  final bool isMp4;
  final String contentType;
  final int bitrate;
  final int totalBytes;

  const _DirectFormat({
    required this.url,
    required this.itag,
    required this.isMuxed,
    required this.isMp4,
    required this.contentType,
    required this.bitrate,
    required this.totalBytes,
  });
}

class YoutubeService {
  static final YoutubeService _instance = YoutubeService._internal();
  factory YoutubeService() => _instance;
  YoutubeService._internal() {
    _probeClient.connectionTimeout = const Duration(seconds: 4);
    _probeClient.connectionFactory = LocalAudioProxy.connectMatchingUrlFamily;
    _ipv4Client.connectionTimeout = const Duration(seconds: 4);
    _ipv4Client.connectionFactory = (uri, proxyHost, proxyPort) =>
        LocalAudioProxy.connectWithFamily(
          uri,
          proxyHost,
          proxyPort,
          preferredFamily: InternetAddressType.IPv4,
          fallbackToOtherFamily: false,
        );
    _ipv6Client.connectionTimeout = const Duration(seconds: 4);
    _ipv6Client.connectionFactory = (uri, proxyHost, proxyPort) =>
        LocalAudioProxy.connectWithFamily(
          uri,
          proxyHost,
          proxyPort,
          preferredFamily: InternetAddressType.IPv6,
          fallbackToOtherFamily: false,
        );
  }

  /// Returns address-family order for Innertube player calls, keeping the
  /// last working family first across network transitions.
  @visibleForTesting
  static List<InternetAddressType> playerClientFamilyOrder(
    InternetAddressType? preferred,
  ) {
    if (preferred == InternetAddressType.IPv6) {
      return const [InternetAddressType.IPv6, InternetAddressType.IPv4];
    }
    return const [InternetAddressType.IPv4, InternetAddressType.IPv6];
  }

  /// Stable identity for filtering the same song out of multiple recommendation
  /// pages (including `yt:` IDs returned by older cache entries).
  static String trackIdentity(Track track) => track.cleanId.trim();

  /// Preserves the first occurrence of each song in [tracks].
  static List<Track> uniqueTracks(
    Iterable<Track> tracks, {
    Iterable<String> excludingIds = const [],
  }) {
    final seen = excludingIds
        .map((id) => id.replaceFirst('yt:', '').trim())
        .toSet();
    final out = <Track>[];
    for (final track in tracks) {
      final id = trackIdentity(track);
      if (id.isEmpty || !seen.add(id)) continue;
      out.add(track);
    }
    return out;
  }

  static const String androidClientUserAgent =
      'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip';
  static const String iosClientUserAgent =
      'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';
  static const String safariClientUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  static Map<String, String> headersForStreamUrl(String url) {
    if (RegExp(r'[?&]c=IOS(?:&|$)', caseSensitive: false).hasMatch(url)) {
      return const {'User-Agent': iosClientUserAgent};
    }
    if (RegExp(
      r'[?&]c=(?:VISIONOS|WEB|TVHTML5)(?:&|$)',
      caseSensitive: false,
    ).hasMatch(url)) {
      return const {'User-Agent': safariClientUserAgent};
    }
    return const {'User-Agent': androidClientUserAgent};
  }

  /// Checks whether a signed CDN stream URL's `expire=` query timestamp is
  /// already expired or within [margin] of expiring.
  static bool isStreamUrlExpiringSoon(
    String url, {
    Duration margin = const Duration(minutes: 10),
    DateTime? now,
  }) {
    final uri = Uri.tryParse(url);
    final rawExp = uri?.queryParameters['expire'];
    if (rawExp == null || rawExp.isEmpty) return false;
    final expSec = int.tryParse(rawExp);
    if (expSec == null || expSec <= 0) return false;
    final current = now ?? DateTime.now();
    final expiresAt = DateTime.fromMillisecondsSinceEpoch(expSec * 1000);
    return !expiresAt.isAfter(current.add(margin));
  }

  static final RegExp _fallbackModRe = RegExp(
    r'\b(?:nightcore|slowed|reverb|sped\s*up|instrumental|karaoke|bgm|ringtone|8d|lofi|lo-fi|emulation|8-?bit|16-?bit|piano|violin|flute|cover|parody|tribute)\b',
    caseSensitive: false,
  );

  /// Verifies that an alternate search candidate matches [target] well enough to
  /// replace its stream without playing an unrelated track under [target]'s thumbnail.
  static bool isCandidateMatch(Track candidate, Track target) {
    if (candidate.cleanId == target.cleanId) return true;
    if (!_fallbackModRe.hasMatch(target.title) &&
        (_fallbackModRe.hasMatch(candidate.title) ||
            _fallbackModRe.hasMatch(candidate.artist))) {
      return false;
    }

    final wantKey = normalizeTitleKey(target.title);
    final gotKey = normalizeTitleKey(candidate.title);
    if (wantKey.isEmpty || gotKey.isEmpty) return false;

    final wantTokens = wantKey.split(' ').where((w) => w.length >= 2).toSet();
    final gotTokens = gotKey.split(' ').where((w) => w.length >= 2).toSet();
    if (wantTokens.isEmpty || gotTokens.isEmpty) return false;

    final overlap = wantTokens.intersection(gotTokens).length;
    final minReq = wantTokens.length <= 2
        ? wantTokens.length
        : math.max(2, (wantTokens.length * 0.75).ceil());
    if (overlap < minReq) return false;

    final cleanTargetArtist = target.artist.trim().toLowerCase();
    if (cleanTargetArtist.isNotEmpty &&
        cleanTargetArtist != 'unknown' &&
        cleanTargetArtist != 'unknown artist') {
      final wantArt = cleanTargetArtist
          .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
          .split(RegExp(r'\s+'))
          .where(
            (w) => w.length >= 2 && w != 'the' && w != 'and' && w != 'topic',
          )
          .toSet();
      final gotArt = '${candidate.artist} ${candidate.title}'
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
          .split(RegExp(r'\s+'))
          .where((w) => w.length >= 2)
          .toSet();
      if (wantArt.isNotEmpty && wantArt.intersection(gotArt).isEmpty) {
        return false;
      }
    }

    if (target.durationSec > 20 && candidate.durationSec > 20) {
      final tolerance = math.max(25.0, target.durationSec * 0.25);
      if ((candidate.durationSec - target.durationSec).abs() > tolerance) {
        return false;
      }
    }
    return true;
  }

  final YoutubeExplode _yt = YoutubeExplode();
  final YtmInnertubeService _innertube = YtmInnertubeService();
  final http.Client _http = http.Client();
  final HttpClient _probeClient = HttpClient();
  final HttpClient _ipv4Client = HttpClient();
  final HttpClient _ipv6Client = HttpClient();
  InternetAddressType? _preferredYtFamily;
  final Map<String, _CachedStreamList> _streamCache = {};
  final Map<String, _CachedFormatList> _formatCache = {};
  final Map<String, DateTime> _formatMissUntil = {};
  final Map<String, Future<List<_DirectFormat>>> _inFlightFormats = {};
  int _cachedNetworkEpoch = NetworkQualityService.instance.networkEpoch;
  _WatchSession? _watchSession;

  void _invalidateOnNetworkChange() {
    final epoch = NetworkQualityService.instance.networkEpoch;
    if (epoch != _cachedNetworkEpoch) {
      _cachedNetworkEpoch = epoch;
      _preferredYtFamily = null;
      _watchSession = null;
      _streamCache.clear();
      _formatCache.clear();
      _formatMissUntil.clear();
      _watchSession = null;
    }
  }

  /// Returns cached size and MIME metadata for a resolved stream URL without network I/O.
  ({int totalBytes, String contentType})? lookupCachedFormatMeta(
    String trackId,
    String url,
  ) {
    final cleanId = trackId.replaceFirst('yt:', '');
    final cached = _formatCache[cleanId];
    if (cached == null || cached.isExpired) return null;
    for (final f in cached.formats) {
      if (f.url == url) {
        return (totalBytes: f.totalBytes, contentType: f.contentType);
      }
    }
    return null;
  }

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
  Future<YtmHomePage> getYtmHomePage({
    String? continuation,
    String? browseParams,
  }) => _innertube.getHomePage(
    continuation: continuation,
    browseParams: browseParams,
  );
  void setRegionSetting(String setting) => _innertube.setRegionSetting(setting);
  Future<YtmHomeShelf?> getRegionalSuggestionsShelf({
    String? regionCode,
    int page = 0,
    int limit = 18,
  }) => _innertube.getRegionalSuggestionsShelf(
    regionCode: regionCode,
    page: page,
    limit: limit,
  );
  Future<YtmHomePage> getRichHomePage({String? moodParams, String? regionCode}) =>
      _innertube.getRichHome(moodParams: moodParams, regionCode: regionCode);
  Future<YtmHomeShelf?> browseHomeShelfMore({
    required String browseId,
    String? params,
    required String title,
  }) => _innertube.browseMore(browseId: browseId, params: params, title: title);

  static const Map<String, List<String>> _moodQueries = {
    'all': [
      'top hits 2026 music',
      'trending viral hits',
      'indie pop gems',
      'electronic dance hits',
      'late night r&b',
    ],
    'upbeat': [
      'upbeat pop dance hits',
      'feel good party songs',
      'workout motivation edm',
      'electro pop anthems',
    ],
    'chill': [
      'chill lofi beats',
      'acoustic chill songs',
      'ambient indie relaxing',
      'sunday morning acoustic',
    ],
    'focus': [
      'deep focus instrumental',
      'ambient study beats',
      'cinematic instrumental',
      'minimal electronic focus',
    ],
    'latenight': [
      'late night drive music',
      'moody r&b slow jams',
      'midnight synthwave',
      'after hours chill',
    ],
    'throwbacks': [
      '2000s classic hits',
      '90s pop rock classics',
      'greatest throwback anthems',
      '80s synthwave classics',
    ],
  };

  Future<Map<String, List<Track>>> getHomeSuggestions({
    List<Track> seeds = const [],
    List<String> artists = const [],
    String mood = 'all',
    int page = 0,
    String? regionCode,
    bool includeRegion = true,
  }) async {
    final out = <String, List<Track>>{};
    final saavn = SaavnService();
    final cleanMood = _moodQueries.containsKey(mood) ? mood : 'all';

    try {
      if (seeds.isNotEmpty && (cleanMood == 'all' || page == 0)) {
        final seed = seeds[page % seeds.length];
        if (seed.cleanId.isNotEmpty && !seed.id.startsWith('saavn:')) {
          final rel =
              await getRadio(
                seed.cleanId,
                title: seed.title,
                artist: seed.artist,
                limit: 12,
              ).timeout(
                const Duration(seconds: 5),
                onTimeout: () => const <Track>[],
              );
          if (rel.isNotEmpty) {
            out['Similar to ${seed.title}'] = rel.take(10).toList();
          }
        }
      }

      if (cleanMood == 'all' && includeRegion) {
        final regionShelf = await _innertube
            .getRegionalSuggestionsShelf(regionCode: regionCode, page: page, limit: 12)
            .timeout(
              const Duration(seconds: 5),
              onTimeout: () => null,
            );
        if (regionShelf != null && regionShelf.songs.isNotEmpty) {
          out[regionShelf.title] = regionShelf.songs;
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

      final res = await Future.wait(
        queries.map((e) async {
          final songs = await saavn
              .search(e.value, limit: 10)
              .catchError((_) => <Track>[]);
          return MapEntry(e.key, songs);
        }),
      );
      for (final entry in res) {
        if (entry.value.isNotEmpty) {
          out[entry.key] = entry.value;
        }
      }
    } catch (_) {}

    if (out.isEmpty) {
      if (cleanMood == 'chill') return {'Chill & Relax': getCuratedChill()};
      if (cleanMood == 'focus') return {'Deep Focus': getCuratedDeepFocus()};
      if (cleanMood == 'latenight')
        return {'Late Night Drive': getCuratedAfterHours()};
      return {'Suggested Mix': getCuratedTopHits()};
    }
    return out;
  }

  /// Builds a small private-to-this-device radio from the newest recent track.
  /// No listening history is uploaded; the seed only goes to the existing radio
  /// endpoint and the same IDs are filtered from the returned picks.
  Future<List<Track>> getPersonalizedRadio({
    required List<Track> recentTracks,
    int limit = 12,
  }) async {
    final seeds = uniqueTracks(recentTracks).where((track) {
      return track.cleanId.isNotEmpty && !track.id.startsWith('saavn:');
    }).toList();
    if (seeds.isEmpty) return const [];
    final seed = seeds.first;

    try {
      final picks = await getRadio(
        seed.cleanId,
        title: seed.title,
        artist: seed.artist,
        recentArtists: recentTracks
            .map((track) => track.artist.trim())
            .where((artist) => artist.isNotEmpty)
            .toSet()
            .toList(),
        excludeIds: uniqueTracks(recentTracks)
            .map(trackIdentity)
            .where((id) => id.isNotEmpty)
            .toSet(),
        limit: limit,
      ).timeout(const Duration(seconds: 7), onTimeout: () => const <Track>[]);
      return uniqueTracks(
        picks,
        excludingIds: uniqueTracks(recentTracks).map(trackIdentity),
      );
    } catch (_) {
      return const [];
    }
  }

  Future<YtmSearchResult> searchYtm(
    String query,
    String filter, {
    String? continuation,
  }) async {
    final res = await _innertube.search(
      query,
      filter,
      continuation: continuation,
    );
    if (continuation == null || continuation.isEmpty) {
      if (filter == 'songs' && res.songs.isEmpty) {
        final fallback = await search(query, filter: 'songs');
        return YtmSearchResult(songs: fallback);
      }
      if (filter == 'videos' && res.videos.isEmpty) {
        final fallback = await search(query, filter: 'videos');
        return YtmSearchResult(videos: fallback);
      }
    }
    return res;
  }

  Future<YtmAlbum?> getAlbum(String id) => _innertube.getAlbum(id);
  Future<YtmArtist?> getArtist(String id) => _innertube.getArtist(id);
  Future<YtmPlaylistRef?> getYtPlaylist(String id) =>
      _innertube.getPlaylist(id);
  Future<String?> resolveArtistThumb(String name, {String? artistId}) =>
      _innertube.resolveArtistThumb(name, artistId: artistId);

  Future<List<Track>> search(String query, {String? filter, int? limit}) async {
    final q = query.trim();
    if (q.isEmpty) return [];

    final f = (filter ?? 'all').toLowerCase();
    // Prefer YT Music Innertube search first: youtube_explode_dart's web search parser
    // throws NoSuchMethodError on some rich search layouts.
    try {
      final ytmFilter = f == 'videos' ? 'videos' : 'songs';
      final ytm = await _innertube
          .search(q, ytmFilter)
          .timeout(const Duration(seconds: 9));
      final list = ytmFilter == 'videos'
          ? ytm.videos
          : [...ytm.songs, ...ytm.videos];
      if (list.isNotEmpty) {
        return limit != null ? list.take(limit).toList() : list;
      }
    } catch (e) {
      debugPrint(
        '[YoutubeService] Innertube search fallback note ($filter): $e',
      );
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
      var searchResults = await _yt.search
          .search(effectiveQuery)
          .timeout(const Duration(seconds: 7));
      final tracks = <Track>[];
      void collectPage(Iterable<dynamic> pageItems) {
        for (final item in pageItems) {
          if (limit != null && tracks.length >= limit) break;
          tracks.add(
            Track(
              id: item.id.value,
              title: item.title,
              artist: item.author,
              durationSec: item.duration?.inSeconds ?? 180,
              thumb: item.thumbnails.highResUrl.isNotEmpty
                  ? item.thumbnails.highResUrl
                  : 'https://i.ytimg.com/vi/${item.id.value}/hqdefault.jpg',
              type: f == 'videos' ? 'video' : 'song',
            ),
          );
        }
      }

      collectPage(searchResults);
      if (limit == null && tracks.length <= 30) {
        try {
          final nextPage = await searchResults.nextPage().timeout(
            const Duration(seconds: 6),
          );
          if (nextPage != null) collectPage(nextPage);
        } catch (_) {}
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
        'https://suggestqueries.google.com/complete/search?client=youtube&ds=yt&q=${Uri.encodeComponent(q)}',
      );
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
        'Trending Now': results[1].isNotEmpty
            ? results[1]
            : getCuratedLateNight(),
        'Discovery Mix': results[2].isNotEmpty
            ? results[2]
            : getCuratedSlowBurn(),
        'Chill & Relax': results[3].isNotEmpty ? results[3] : getCuratedChill(),
        'Late Night': results[4].isNotEmpty
            ? results[4]
            : getCuratedAfterHours(),
        'Workout Energy': results[5].isNotEmpty
            ? results[5]
            : getCuratedDeepFocus(),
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
  }) => [
    ...mp4Muxed.take(2),
    ...otherMuxed.take(1),
    ...mp4Audio.take(2),
    ...otherAudio.take(1),
  ];

  /// Orders format candidates by target quality tier ('low', 'medium', 'high').
  @visibleForTesting
  static List<T> sortFormatsForQuality<T>(
    Iterable<T> formats,
    int Function(T) bitrateOf, {
    String quality = 'high',
  }) {
    final list = formats.toList();
    final clean = quality.trim().toLowerCase();
    if (clean == 'low') {
      // Pick the smallest usable bitrate (>= 40 kbps) first to save bandwidth.
      list.sort((a, b) {
        final ba = bitrateOf(a);
        final bb = bitrateOf(b);
        final aOk = ba >= 40000;
        final bOk = bb >= 40000;
        if (aOk != bOk) return aOk ? -1 : 1;
        return ba.compareTo(bb);
      });
      return list;
    }
    if (clean == 'medium') {
      // Prefer balanced streams closest to ~128-160 kbps without exceeding 192 kbps first.
      list.sort((a, b) {
        final ba = bitrateOf(a);
        final bb = bitrateOf(b);
        final aCap = ba <= 192000;
        final bCap = bb <= 192000;
        if (aCap != bCap) return aCap ? -1 : 1;
        if (aCap && bCap) return bb.compareTo(ba);
        return ba.compareTo(bb);
      });
      return list;
    }
    list.sort((a, b) => bitrateOf(b).compareTo(bitrateOf(a)));
    return list;
  }

  /// Prioritizes direct streams for a given quality tier: 'high' prefers muxed
  /// reliability + max bitrate; 'low'/'medium' put audio-only streams first.
  @visibleForTesting
  static List<T> prioritizeDirectStreamsForQuality<T>({
    required List<T> mp4Muxed,
    required List<T> mp4Audio,
    required List<T> otherMuxed,
    required List<T> otherAudio,
    String quality = 'high',
  }) {
    final clean = quality.trim().toLowerCase();
    if (clean == 'low' || clean == 'medium') {
      return [
        ...mp4Audio.take(3),
        ...otherAudio.take(2),
        ...mp4Muxed.take(1),
        ...otherMuxed.take(1),
      ];
    }
    return prioritizeDirectStreams(
      mp4Muxed: mp4Muxed,
      mp4Audio: mp4Audio,
      otherMuxed: otherMuxed,
      otherAudio: otherAudio,
    );
  }

  static final YoutubeApiClient _visionOsClient = YoutubeApiClient(
    const {
      'context': {
        'client': {
          'clientName': 'VISIONOS',
          'clientVersion': '1.02',
          'deviceMake': 'Apple',
          'deviceModel': 'RealityDevice17,1',
          'userAgent': safariClientUserAgent,
          'osName': 'visionOS',
          'osVersion': '26.5.23O471',
          'hl': 'en',
          'timeZone': 'UTC',
          'utcOffsetMinutes': 0,
        },
      },
      'contentCheckOk': true,
      'racyCheckOk': true,
    },
    'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
    headers: const {
      'X-Youtube-Client-Name': '101',
      'X-Youtube-Client-Version': '1.02',
      'Origin': 'https://www.youtube.com',
    },
  );

  Future<_WatchSession?> _ensureWatchSession(
    String cleanId, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _watchSession != null && !_watchSession!.isExpired) {
      return _watchSession;
    }
    try {
      final watchClient = _preferredYtFamily == InternetAddressType.IPv6
          ? _ipv6Client
          : _probeClient;
      final req = await watchClient
          .getUrl(
            Uri.parse(
              'https://www.youtube.com/watch?v=$cleanId&hl=en&bpctr=9999999999&has_verified=1',
            ),
          )
          .timeout(const Duration(seconds: 5));
      req.headers.set(
        'User-Agent',
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
      );
      req.headers.set('Cookie', 'PREF=hl=en&tz=UTC; SOCS=CAI');
      final resp = await req.close().timeout(const Duration(seconds: 5));
      final body = await utf8.decoder.bind(resp).join();

      final cookies = <String, String>{'PREF': 'hl=en&tz=UTC', 'SOCS': 'CAI'};
      for (final sc
          in resp.headers[HttpHeaders.setCookieHeader] ?? const <String>[]) {
        final pair = sc.split(';').first.trim();
        final eq = pair.indexOf('=');
        if (eq > 0) {
          final k = pair.substring(0, eq).trim();
          final v = pair.substring(eq + 1).trim();
          if (v.isNotEmpty) cookies[k] = v;
        }
      }
      final cookieHeader = cookies.entries
          .map((e) => '${e.key}=${e.value}')
          .join('; ');
      final vd =
          RegExp(r'"VISITOR_DATA"\s*:\s*"([^"]+)"').firstMatch(body)?.group(1) ??
          RegExp(r'"visitorData"\s*:\s*"([^"]+)"').firstMatch(body)?.group(1) ??
          '';
      final stsStr =
          RegExp(r'"STS"\s*:\s*(\d+)').firstMatch(body)?.group(1) ??
          RegExp(r'"signatureTimestamp"\s*:\s*(\d+)')
              .firstMatch(body)
              ?.group(1);
      final session = _WatchSession(
        cookieHeader: cookieHeader,
        visitorData: vd,
        sts: stsStr != null ? int.tryParse(stsStr) : null,
        expiresAt: DateTime.now().add(const Duration(minutes: 15)),
      );
      _watchSession = session;
      return session;
    } catch (e) {
      debugPrint('[YoutubeService] Watch session note ($cleanId): $e');
      return _watchSession;
    }
  }

  Future<({List<_DirectFormat> formats, bool botBlocked, bool networkError})>
  _runInnertubePlayerClient(
    Map<String, dynamic> c,
    String cleanId, {
    HttpClient? client,
  }) async {
    final httpClient = client ?? _probeClient;
    try {
      final req = await httpClient
          .postUrl(
            Uri.parse(
              'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
            ),
          )
          .timeout(const Duration(milliseconds: 3500));
      req.headers.set('Content-Type', 'application/json');
      req.headers.set('User-Agent', c['ua'] as String);
      final extraHeaders = c['headers'] as Map<String, String>;
      extraHeaders.forEach(req.headers.set);
      req.add(utf8.encode(jsonEncode(c['payload'])));
      final resp = await req.close().timeout(
        const Duration(milliseconds: 3500),
      );
      final body = await utf8.decoder.bind(resp).join();
      if (resp.statusCode != 200) {
        return (
          formats: const <_DirectFormat>[],
          botBlocked: false,
          networkError: false,
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        return (
          formats: const <_DirectFormat>[],
          botBlocked: false,
          networkError: false,
        );
      }
      final playStatus =
          decoded['playabilityStatus']?['status']?.toString() ?? '';
      if (playStatus != 'OK') {
        final reason =
            decoded['playabilityStatus']?['reason']?.toString() ?? '';
        final lower = reason.toLowerCase();
        final botBlocked =
            playStatus == 'LOGIN_REQUIRED' || lower.contains('bot');
        return (
          formats: const <_DirectFormat>[],
          botBlocked: botBlocked,
          networkError: false,
        );
      }
      final sd = decoded['streamingData'] as Map<String, dynamic>?;
      if (sd == null) {
        return (
          formats: const <_DirectFormat>[],
          botBlocked: false,
          networkError: false,
        );
      }
      final out = <_DirectFormat>[];
      for (final isMuxed in [true, false]) {
        final rawList =
            (isMuxed ? sd['formats'] : sd['adaptiveFormats']) as List? ?? [];
        for (final f in rawList.whereType<Map>()) {
          final rawUrl = f['url']?.toString() ?? '';
          if (rawUrl.isEmpty) continue;
          final mime = (f['mimeType']?.toString() ?? '').toLowerCase();
          if (!isMuxed && !mime.contains('audio/')) continue;
          final isMp4 = mime.contains('mp4');
          final itag = (f['itag'] as num?)?.toInt() ?? 0;
          final bitrate = (f['bitrate'] as num?)?.toInt() ?? 0;
          final totalBytes =
              int.tryParse(f['contentLength']?.toString() ?? '') ?? 0;
          out.add(
            _DirectFormat(
              url: rawUrl,
              itag: itag,
              isMuxed: isMuxed,
              isMp4: isMp4,
              contentType: mime.split(';').first.trim().isNotEmpty
                  ? mime.split(';').first.trim()
                  : (isMp4 ? 'audio/mp4' : 'audio/webm'),
              bitrate: bitrate,
              totalBytes: totalBytes,
            ),
          );
        }
      }
      return (formats: out, botBlocked: false, networkError: false);
    } catch (e) {
      debugPrint('[YoutubeService] Direct player note ($cleanId): $e');
      return (
        formats: const <_DirectFormat>[],
        botBlocked: false,
        networkError: true,
      );
    }
  }

  Future<({List<_DirectFormat> formats, bool botBlocked})>
  _fetchVisionOsDirectFormats(String cleanId) async {
    final session = await _ensureWatchSession(cleanId);
    final payload = {
      'ua': safariClientUserAgent,
      'headers': <String, String>{
        'X-Youtube-Client-Name': '101',
        'X-Youtube-Client-Version': '1.02',
        'Origin': 'https://www.youtube.com',
        if (session != null && session.visitorData.isNotEmpty)
          'X-Goog-Visitor-Id': session.visitorData,
        if (session != null && session.cookieHeader.isNotEmpty)
          'Cookie': session.cookieHeader,
      },
      'payload': {
        'context': {
          'client': {
            'clientName': 'VISIONOS',
            'clientVersion': '1.02',
            'deviceMake': 'Apple',
            'deviceModel': 'RealityDevice17,1',
            'userAgent': safariClientUserAgent,
            'osName': 'visionOS',
            'osVersion': '26.5.23O471',
            'hl': 'en',
            'timeZone': 'UTC',
            'utcOffsetMinutes': 0,
            if (session != null && session.visitorData.isNotEmpty)
              'visitorData': session.visitorData,
          },
        },
        'videoId': cleanId,
        if (session?.sts != null)
          'playbackContext': {
            'contentPlaybackContext': {
              'html5Preference': 'HTML5_PREF_WANTS',
              'signatureTimestamp': session!.sts,
            },
          },
        'contentCheckOk': true,
        'racyCheckOk': true,
      },
    };
    var sawBotBlock = false;
    for (final fam in playerClientFamilyOrder(_preferredYtFamily)) {
      final famClient = fam == InternetAddressType.IPv6
          ? _ipv6Client
          : _ipv4Client;
      final res = await _runInnertubePlayerClient(
        payload,
        cleanId,
        client: famClient,
      );
      if (res.formats.isNotEmpty) {
        _preferredYtFamily = fam;
        return (formats: res.formats, botBlocked: false);
      }
      if (res.botBlocked) sawBotBlock = true;
    }
    return (formats: const <_DirectFormat>[], botBlocked: sawBotBlock);
  }

  Future<({List<_DirectFormat> formats, bool hitBotBlock})>
  _fetchDirectInnertubeFormats(String cleanId) async {

    // 1. Cookie-free ANDROID and IOS across both IPv4 and IPv6: shared carrier
    // NAT / WARP IPv4 ranges often hit LOGIN_REQUIRED while IPv6 returns OK
    // (and vice versa on IPv6-flagged networks). Remember whichever family wins.
    final fastClients = <Map<String, dynamic>>[
      {
        'ua': androidClientUserAgent,
        'headers': <String, String>{},
        'payload': {
          'context': {
            'client': {
              'clientName': 'ANDROID',
              'clientVersion': '20.10.38',
              'userAgent': androidClientUserAgent,
              'hl': 'en',
              'osName': 'Android',
              'osVersion': '11',
              'timeZone': 'UTC',
              'utcOffsetMinutes': 0,
            },
          },
          'videoId': cleanId,
          'contentCheckOk': true,
          'racyCheckOk': true,
        },
      },
      {
        'ua': iosClientUserAgent,
        'headers': const <String, String>{
          'X-Youtube-Client-Name': '5',
          'X-Youtube-Client-Version': '20.10.4',
        },
        'payload': {
          'context': {
            'client': {
              'clientName': 'IOS',
              'clientVersion': '20.10.4',
              'deviceMake': 'Apple',
              'deviceModel': 'iPhone16,2',
              'osName': 'iPhone',
              'osVersion': '18.3.2.22D82',
              'hl': 'en',
              'gl': 'US',
            },
          },
          'videoId': cleanId,
          'contentCheckOk': true,
          'racyCheckOk': true,
        },
      },
    ];

    int botBlocks = 0;
    int reachableAttempts = 0;
    for (final fam in playerClientFamilyOrder(_preferredYtFamily)) {
      final famClient = fam == InternetAddressType.IPv6
          ? _ipv6Client
          : _ipv4Client;
      for (final c in fastClients) {
        final res = await _runInnertubePlayerClient(
          c,
          cleanId,
          client: famClient,
        );
        if (res.formats.isNotEmpty) {
          _preferredYtFamily = fam;
          return (formats: res.formats, hitBotBlock: false);
        }
        if (res.networkError) {
          // Skip second client on an unreachable address family (e.g. IPv4-only Wi-Fi).
          break;
        }
        reachableAttempts++;
        if (res.botBlocked) botBlocks++;
      }
    }

    // If every reachable cookie-free client across IPv4 and IPv6 returned
    // LOGIN_REQUIRED/bot check, fail over immediately to JioSaavn.
    if (reachableAttempts > 0 && botBlocks >= reachableAttempts) {
      return (formats: const <_DirectFormat>[], hitBotBlock: true);
    }

    // 2. Fallback once to VISIONOS with watch-page session for non-bot misses.
    final visionRes = await _fetchVisionOsDirectFormats(cleanId);
    if (visionRes.formats.isNotEmpty) {
      return (formats: visionRes.formats, hitBotBlock: false);
    }
    return (
      formats: const <_DirectFormat>[],
      hitBotBlock: visionRes.botBlocked && botBlocks > 0,
    );
  }

  Future<List<_DirectFormat>> _resolveAllFormats(String cleanId) async {
    _invalidateOnNetworkChange();
    final cachedEntry = _formatCache[cleanId];
    if (cachedEntry != null) {
      final valid =
          !cachedEntry.isExpired &&
          cachedEntry.formats.isNotEmpty &&
          cachedEntry.formats.every((f) => !isStreamUrlExpiringSoon(f.url));
      if (valid) return cachedEntry.formats;
      _formatCache.remove(cleanId);
    }

    final missUntil = _formatMissUntil[cleanId];
    if (missUntil != null) {
      if (DateTime.now().isBefore(missUntil)) return const [];
      _formatMissUntil.remove(cleanId);
    }

    final existing = _inFlightFormats[cleanId];
    if (existing != null) return existing;

    final future = _fetchAllFormatsUncached(cleanId);
    _inFlightFormats[cleanId] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightFormats[cleanId], future)) {
        _inFlightFormats.remove(cleanId);
      }
    }
  }

  Future<List<_DirectFormat>> _fetchAllFormatsUncached(String cleanId) async {
    // 1. Fast IPv4-first Innertube direct player (cookie-free ANDROID + IOS, then VISIONOS).
    final direct = await _fetchDirectInnertubeFormats(cleanId);
    if (direct.formats.isNotEmpty) {
      _formatMissUntil.remove(cleanId);
      _formatCache[cleanId] = _CachedFormatList(
        formats: direct.formats,
        expiresAt: DateTime.now().add(const Duration(hours: 4)),
      );
      return direct.formats;
    }

    // Avoid stalling 15-25s hammering extra clients when YouTube already bot-blocked us.
    if (direct.hitBotBlock) {
      _formatMissUntil[cleanId] = DateTime.now().add(
        const Duration(seconds: 20),
      );
      return const [];
    }

    // 2. Fallback to YoutubeExplode across modern clients with tight timeouts.
    for (final (client, reqWp) in [
      (YoutubeApiClient.android, false),
      (YoutubeApiClient.ios, false),
      (YoutubeApiClient.androidSdkless, false),
      (_visionOsClient, true),
      (YoutubeApiClient.androidVr, true),
    ]) {
      try {
        final manifest = await _yt.videos.streamsClient
            .getManifest(cleanId, ytClients: [client], requireWatchPage: reqWp)
            .timeout(const Duration(milliseconds: 3500));
        final out = <_DirectFormat>[
          for (final s in manifest.muxed)
            _DirectFormat(
              url: s.url.toString(),
              itag: s.tag,
              isMuxed: true,
              isMp4: s.container.name.toLowerCase() == 'mp4',
              contentType: s.container.name.toLowerCase() == 'mp4'
                  ? 'video/mp4'
                  : 'video/webm',
              bitrate: s.bitrate.bitsPerSecond,
              totalBytes: s.size.totalBytes,
            ),
          for (final s in manifest.audioOnly)
            _DirectFormat(
              url: s.url.toString(),
              itag: s.tag,
              isMuxed: false,
              isMp4: s.container.name.toLowerCase() == 'mp4',
              contentType: s.container.name.toLowerCase() == 'mp4'
                  ? 'audio/mp4'
                  : 'audio/webm',
              bitrate: s.bitrate.bitsPerSecond,
              totalBytes: s.size.totalBytes,
            ),
        ];
        if (out.isNotEmpty) {
          _formatMissUntil.remove(cleanId);
          _formatCache[cleanId] = _CachedFormatList(
            formats: out,
            expiresAt: DateTime.now().add(const Duration(hours: 4)),
          );
          return out;
        }
      } catch (e) {
        debugPrint('[YoutubeService] Manifest fetch note ($cleanId): $e');
      }
    }
    _formatMissUntil[cleanId] = DateTime.now().add(
      const Duration(seconds: 15),
    );
    return const [];
  }

  /// Chooses a byte-range probe well past YouTube's ~1 MB non-PoToken cutoff.
  /// `bytes=1048576-1049599` can still return 206 on capped ANDROID/IOS streams,
  /// whereas 1.5 MB / 2 MB offsets reliably return 403.
  @visibleForTesting
  static String? pastCutoffRangeHeader(
    String url, {
    int knownTotalBytes = 0,
  }) {
    if (!url.contains('googlevideo.com')) return null;
    final clen = knownTotalBytes > 0
        ? knownTotalBytes
        : (int.tryParse(Uri.tryParse(url)?.queryParameters['clen'] ?? '') ?? 0);
    if (clen > 0 && clen <= 1048576) return null;
    if (clen > 2100000) return 'bytes=2097152-2098175';
    if (clen > 1505000 || clen == 0) return 'bytes=1500000-1501023';
    return 'bytes=1048576-1049599';
  }

  /// Orders verified YouTube candidates so streams confirmed readable past the
  /// 1 MB anti-bot threshold come ahead of URLs that only passed byte 0..1023.
  @visibleForTesting
  static List<String> rankVerifiedStreamCandidates({
    required List<String> verified,
    required Set<String> fullRangeVerified,
  }) {
    final healthy = <String>[];
    final limited = <String>[];
    for (final u in verified) {
      if (fullRangeVerified.contains(u)) {
        healthy.add(u);
      } else {
        limited.add(u);
      }
    }
    return [...healthy, ...limited];
  }

  /// Returns a shorter stream-cache TTL when every verified URL is capped at
  /// ~1 MB so retries can obtain a healthy full-range session sooner.
  @visibleForTesting
  static Duration streamCacheTtl({required bool hasFullRangeCandidate}) {
    return hasFullRangeCandidate
        ? const Duration(hours: 4, minutes: 30)
        : const Duration(minutes: 2);
  }

  List<_DirectFormat> _orderFormatsForQuality(
    List<_DirectFormat> formats,
    String cleanQuality,
  ) {
    final mp4Muxed = sortFormatsForQuality<_DirectFormat>(
      formats.where((f) => f.isMuxed && f.isMp4),
      (f) => f.bitrate,
      quality: cleanQuality,
    );
    final mp4Audio = sortFormatsForQuality<_DirectFormat>(
      formats.where((f) => !f.isMuxed && f.isMp4),
      (f) => f.bitrate,
      quality: cleanQuality,
    );
    final otherMuxed = sortFormatsForQuality<_DirectFormat>(
      formats.where((f) => f.isMuxed && !f.isMp4),
      (f) => f.bitrate,
      quality: cleanQuality,
    );
    final otherAudio = sortFormatsForQuality<_DirectFormat>(
      formats.where((f) => !f.isMuxed && !f.isMp4),
      (f) => f.bitrate,
      quality: cleanQuality,
    );
    return prioritizeDirectStreamsForQuality<_DirectFormat>(
      mp4Muxed: mp4Muxed,
      mp4Audio: mp4Audio,
      otherMuxed: otherMuxed,
      otherAudio: otherAudio,
      quality: cleanQuality,
    );
  }

  /// Returns true when [ordered] has a stream > 1 MB whose `1.5 MB`/`2 MB`
  /// probe passed, or when every candidate is <= 1 MB and passed probing.
  @visibleForTesting
  static bool shouldTryVisionOsFallback({
    required bool alreadyVisionOs,
    required bool hasOver1MbFormat,
    required bool hasVerifiedOver1MbCandidate,
    required bool hasAnyFullRangeCandidate,
  }) {
    if (alreadyVisionOs) return false;
    if (hasOver1MbFormat) return !hasVerifiedOver1MbCandidate;
    return !hasAnyFullRangeCandidate;
  }

  Future<({List<String> verified, Set<String> fullRange, Set<String> fullRangeOver1Mb})>
  _probeOrderedFormats(List<_DirectFormat> ordered) async {
    final probeResults = await Future.wait(
      ordered.take(4).map((s) async {
        final cutoffRange = pastCutoffRangeHeader(
          s.url,
          knownTotalBytes: s.totalBytes,
        );
        final checks = await Future.wait([
          _probeStreamUrl(s.url),
          if (cutoffRange != null)
            _probeStreamUrl(s.url, rangeHeader: cutoffRange)
          else
            Future<bool>.value(true),
        ]);
        return (
          url: s.url,
          ok: checks[0],
          fullRange: checks[1],
          checkedOver1Mb: cutoffRange != null,
        );
      }),
    );
    final verified = <String>[];
    final fullRange = <String>{};
    final fullRangeOver1Mb = <String>{};
    for (final r in probeResults) {
      if (!r.ok) continue;
      verified.add(r.url);
      if (r.fullRange) {
        fullRange.add(r.url);
        if (r.checkedOver1Mb) fullRangeOver1Mb.add(r.url);
      }
    }
    return (
      verified: verified,
      fullRange: fullRange,
      fullRangeOver1Mb: fullRangeOver1Mb,
    );
  }

  /// Resolves verified playable stream URLs for a YouTube video ID.
  /// Prioritizes streams according to target quality ('high' prefers muxed mp4
  /// max bitrate; 'low'/'medium' prioritize compact audio-only streams first).
  Future<List<String>> resolveStreamCandidates(
    String trackId, {
    String quality = 'high',
  }) async {
    final cleanId = trackId.replaceFirst('yt:', '');
    if (cleanId.isEmpty || cleanId.startsWith('saavn:')) return const [];
    final cleanQuality = quality.trim().toLowerCase().isEmpty
        ? 'high'
        : quality.trim().toLowerCase();
    _invalidateOnNetworkChange();
    final cacheKey = '$cleanId:$cleanQuality';

    if (_streamCache.containsKey(cacheKey)) {
      final cached = _streamCache[cacheKey]!;
      final fresh =
          !cached.isExpired &&
          cached.urls.isNotEmpty &&
          cached.urls.every((u) => !isStreamUrlExpiringSoon(u));
      if (fresh) {
        return cached.urls;
      }
      _streamCache.remove(cacheKey);
    }

    try {
      final formats = await _resolveAllFormats(cleanId);
      if (formats.isEmpty) return const [];

      final ordered = _orderFormatsForQuality(formats, cleanQuality);
      if (ordered.isEmpty) return const [];

      // Probe top candidates with a start check plus a 1.5 MB / 2 MB check so
      // ANDROID/IOS streams capped around 1 MB are detected reliably.
      final initialProbe = await _probeOrderedFormats(ordered);
      final rawVerified = <String>[...initialProbe.verified];
      final fullRangeVerified = <String>{...initialProbe.fullRange};
      final over1MbFullRange = <String>{...initialProbe.fullRangeOver1Mb};

      final alreadyVisionOs = ordered.any(
        (f) => RegExp(r'[?&]c=VISIONOS(?:&|$)', caseSensitive: false)
            .hasMatch(f.url),
      );
      final hasOver1MbFormat = ordered.take(4).any(
        (f) => pastCutoffRangeHeader(f.url, knownTotalBytes: f.totalBytes) != null,
      );
      // Do not let a <=1 MB low-bitrate stream (e.g. itag=139) mask a 1 MB cutoff
      // on larger streams; still try VISIONOS when no >1 MB stream passed.
      if (shouldTryVisionOsFallback(
        alreadyVisionOs: alreadyVisionOs,
        hasOver1MbFormat: hasOver1MbFormat,
        hasVerifiedOver1MbCandidate: over1MbFullRange.isNotEmpty,
        hasAnyFullRangeCandidate: fullRangeVerified.isNotEmpty,
      )) {
        final visionRes = await _fetchVisionOsDirectFormats(cleanId);
        if (visionRes.formats.isNotEmpty) {
          final visionOrdered = _orderFormatsForQuality(
            visionRes.formats,
            cleanQuality,
          );
          final visionProbe = await _probeOrderedFormats(visionOrdered);
          if (visionProbe.verified.isNotEmpty) {
            // Merge VISIONOS formats into _formatCache so lookupCachedFormatMeta
            // finds exact totalBytes/contentType for LocalAudioProxy.registerBounded.
            final existing = _formatCache[cleanId]?.formats ?? formats;
            _formatCache[cleanId] = _CachedFormatList(
              formats: [...visionRes.formats, ...existing],
              expiresAt: DateTime.now().add(const Duration(hours: 4)),
            );
            for (final u in visionProbe.verified) {
              if (!rawVerified.contains(u)) rawVerified.add(u);
            }
            fullRangeVerified.addAll(visionProbe.fullRange);
            over1MbFullRange.addAll(visionProbe.fullRangeOver1Mb);
          }
        }
      }

      // Rank >1 MB full-range verified URLs first, then remaining fullRange
      // (<=1 MB), then limited URLs so a tiny itag=139 never beats a verified 140.
      final rankedOver1Mb = rankVerifiedStreamCandidates(
        verified: rawVerified,
        fullRangeVerified: over1MbFullRange,
      );
      final verified = hasOver1MbFormat
          ? rankedOver1Mb
          : rankVerifiedStreamCandidates(
              verified: rawVerified,
              fullRangeVerified: fullRangeVerified,
            );
      if (verified.isEmpty) return const [];

      final cacheHealthy = hasOver1MbFormat
          ? over1MbFullRange.isNotEmpty
          : fullRangeVerified.isNotEmpty;
      _streamCache[cacheKey] = _CachedStreamList(
        urls: verified,
        expiresAt: DateTime.now().add(
          streamCacheTtl(hasFullRangeCandidate: cacheHealthy),
        ),
      );
      _pruneCache();
      return verified;
    } catch (e) {
      debugPrint(
        '[YoutubeService] resolveStreamCandidates error for $cleanId: $e',
      );
      return const [];
    }
  }

  /// Resolves an adaptive AAC (`mp4` / `itag=140`/`139`) or WebM audio stream
  /// validated for bounded 512KB byte-range slicing ordered by [quality].
  Future<BoundedAudioCandidate?> resolveBoundedAudioCandidate(
    String trackId, {
    String quality = 'high',
  }) async {
    final cleanId = trackId.replaceFirst('yt:', '');
    if (cleanId.isEmpty || cleanId.startsWith('saavn:')) return null;
    final cleanQuality = quality.trim().toLowerCase().isEmpty
        ? 'high'
        : quality.trim().toLowerCase();

    try {
      final formats = await _resolveAllFormats(cleanId);
      if (formats.isEmpty) return null;

      final audioCandidates = [
        ...sortFormatsForQuality<_DirectFormat>(
          formats.where((f) => !f.isMuxed && f.isMp4),
          (f) => f.bitrate,
          quality: cleanQuality,
        ),
        ...sortFormatsForQuality<_DirectFormat>(
          formats.where((f) => !f.isMuxed && !f.isMp4),
          (f) => f.bitrate,
          quality: cleanQuality,
        ),
        ...sortFormatsForQuality<_DirectFormat>(
          formats.where((f) => f.isMuxed && f.isMp4),
          (f) => f.bitrate,
          quality: cleanQuality,
        ),
      ];

      for (final stream in audioCandidates.take(3)) {
        final probedLen = await _probeBoundedSlice(
          stream.url,
          knownTotal: stream.totalBytes,
        );
        if (probedLen != null && probedLen > 0) {
          return BoundedAudioCandidate(
            url: stream.url,
            totalBytes: probedLen,
            contentType: stream.contentType,
          );
        }
      }
    } catch (e) {
      debugPrint(
        '[YoutubeService] resolveBoundedAudioCandidate error for $cleanId: $e',
      );
    }
    return null;
  }

  Future<int?> _probeBoundedSlice(String url, {int knownTotal = 0}) async {
    try {
      final req = await _probeClient
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 3));
      headersForStreamUrl(url).forEach(req.headers.set);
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
          parsedTotal =
              int.tryParse(contentRange.substring(slash + 1)) ?? parsedTotal;
        }
      }
      if (parsedTotal <= 0 &&
          resp.statusCode == 200 &&
          resp.contentLength > 0) {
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

  Future<bool> _probeStreamUrl(
    String url, {
    String rangeHeader = 'bytes=0-1023',
  }) async {
    // Probe with a short byte-range GET because ANDROID/IOS adaptive streams
    // often return 403 on open GETs while serving 206 ranges cleanly via proxy.
    try {
      final req = await _probeClient
          .getUrl(Uri.parse(url))
          .timeout(const Duration(milliseconds: 3500));
      headersForStreamUrl(url).forEach(req.headers.set);
      req.headers.set('Range', rangeHeader);
      final resp = await req.close().timeout(
        const Duration(milliseconds: 3500),
      );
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
          if (received >= 1 && !completer.isCompleted) {
            completer.complete(true);
            unawaited(sub.cancel().catchError((_) {}));
          }
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete(received > 0);
        },
        onError: (_) {
          if (!completer.isCompleted) completer.complete(false);
        },
        cancelOnError: true,
      );
      return await completer.future.timeout(
        const Duration(milliseconds: 3500),
        onTimeout: () => false,
      );
    } catch (_) {
      return false;
    }
  }

  void clearMissCooldown(String trackId) {
    final cleanId = trackId.replaceFirst('yt:', '');
    _formatMissUntil.remove(cleanId);
  }

  void invalidateStream(String trackId) {
    final cleanId = trackId.replaceFirst('yt:', '');
    _streamCache.removeWhere(
      (k, _) => k == cleanId || k.startsWith('$cleanId:'),
    );
    _formatCache.remove(cleanId);
    _formatMissUntil.remove(cleanId);
  }

  void _pruneCache() {
    _streamCache.removeWhere((_, v) => v.isExpired);
    _formatCache.removeWhere((_, v) => v.isExpired);
    if (_streamCache.length > 50) {
      final keysToRemove = _streamCache.keys
          .take(_streamCache.length - 40)
          .toList();
      for (final k in keysToRemove) {
        _streamCache.remove(k);
      }
    }
    if (_formatCache.length > 50) {
      final keysToRemove = _formatCache.keys
          .take(_formatCache.length - 40)
          .toList();
      for (final k in keysToRemove) {
        _formatCache.remove(k);
      }
    }
  }

  static String normalizeTitleKey(String title) {
    var s = title.toLowerCase();
    s = s.replaceAll(RegExp(r'\s*\|.*$'), '');
    s = s.replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ');
    s = s.replaceAll(
      RegExp(
        r'\s+-\s+(?:remix|live|acoustic|slowed.*|reverb.*|sped up.*|cover.*|instrumental.*|karaoke.*|radio edit.*|version.*)$',
        caseSensitive: false,
      ),
      ' ',
    );
    s = s.replaceAll(
      RegExp(
        r'\b(?:feat|ft|featuring|official|lyrics?|lyric video|audio|video|music video|visualizer|hd|4k|remix|slowed|reverb|sped up|nightcore|cover|live|acoustic|version|edit|radio edit|unplugged|8d|lofi|lo-fi|karaoke|instrumental)\b',
        caseSensitive: false,
      ),
      ' ',
    );
    s = s.replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}\s]', unicode: true), ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static const Set<String> _genericArtists = {
    '',
    'unknown',
    'unknown artist',
    'various artists',
    'va',
    'topic',
  };

  static Set<String> extractArtistKeys(String artist) {
    final keys = <String>{};
    final cleaned = artist
        .replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '')
        .trim();
    if (cleaned.isEmpty) return keys;
    final lowerFull = cleaned.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (!_genericArtists.contains(lowerFull)) {
      keys.add(lowerFull);
    }
    final parts = cleaned.split(
      RegExp(
        r'\s*(?:,|;|•|·|\bfeat\.?\b|\bft\.?\b|\bfeaturing\b|\bwith\b|\s+x\s+|\s+&\s+)\s*',
        caseSensitive: false,
      ),
    );
    for (final raw in parts) {
      final p = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (p.length >= 2 && !_genericArtists.contains(p)) {
        keys.add(p);
      }
    }
    return keys;
  }

  static String primaryArtistKey(String artist) {
    final keys = extractArtistKeys(artist);
    return keys.isEmpty ? '' : keys.first;
  }

  static bool sharesArtist(Track? a, Track? b) {
    if (a == null || b == null) return false;
    if (a.artistId != null &&
        a.artistId!.isNotEmpty &&
        b.artistId != null &&
        b.artistId!.isNotEmpty &&
        a.artistId == b.artistId) {
      return true;
    }
    final keysA = extractArtistKeys(a.artist);
    final keysB = extractArtistKeys(b.artist);
    if (keysA.isEmpty || keysB.isEmpty) return false;
    for (final k in keysA) {
      if (keysB.contains(k)) return true;
    }
    return false;
  }

  static int _findNonCollidingSlot(
    List<Track> result,
    Track item,
    Track? prevTrack,
    math.Random rng,
  ) {
    final validSlots = <int>[];
    for (int k = 0; k <= result.length; k++) {
      final left = k == 0 ? prevTrack : result[k - 1];
      final right = k < result.length ? result[k] : null;
      if (!sharesArtist(left, item) && !sharesArtist(right, item)) {
        validSlots.add(k);
      }
    }
    if (validSlots.isEmpty) return -1;
    return validSlots[rng.nextInt(validSlots.length)];
  }

  /// Randomizes [tracks] and spaces out artists so consecutive songs never
  /// share an artist whenever an alternative artist is available.
  static List<Track> diversifyTracks(
    List<Track> tracks, {
    Track? prevTrack,
    String? prevArtist,
    List<String> recentArtists = const [],
    math.Random? random,
  }) {
    if (tracks.isEmpty) return const [];
    final rng = random ?? math.Random();
    final pool = List<Track>.from(tracks)..shuffle(rng);
    final anchorTrack =
        prevTrack ??
        ((prevArtist != null && prevArtist.trim().isNotEmpty)
            ? Track(
                id: '',
                title: '',
                artist: prevArtist,
                durationSec: 0,
                thumb: '',
              )
            : null);

    final result = <Track>[];
    final artistCount = <String, int>{};
    final lastSeenStep = <String, int>{};

    for (int i = 0; i < recentArtists.length; i++) {
      for (final k in extractArtistKeys(recentArtists[i])) {
        lastSeenStep[k] = i - recentArtists.length - 1;
        artistCount[k] = (artistCount[k] ?? 0) + 1;
      }
    }
    if (anchorTrack != null) {
      for (final k in extractArtistKeys(anchorTrack.artist)) {
        lastSeenStep[k] = -1;
        artistCount[k] = (artistCount[k] ?? 0) + 1;
      }
    }

    int step = 0;
    while (pool.isNotEmpty) {
      final lastPlaced = result.isNotEmpty ? result.last : anchorTrack;
      final nonColliding = <int>[];
      for (int i = 0; i < pool.length; i++) {
        if (!sharesArtist(lastPlaced, pool[i])) {
          nonColliding.add(i);
        }
      }

      if (nonColliding.isNotEmpty) {
        int bestScore = 1 << 30;
        final scored = <({int idx, int score})>[];
        for (final idx in nonColliding) {
          final keys = extractArtistKeys(pool[idx].artist);
          int count = 0;
          int seen = -999;
          for (final k in keys) {
            final c = artistCount[k] ?? 0;
            if (c > count) count = c;
            final s = lastSeenStep[k];
            if (s != null && s > seen) seen = s;
          }
          final recencyPenalty = seen > -999
              ? math.max(0, 6 - (step - seen))
              : 0;
          final score = count * 10 + recencyPenalty;
          if (score < bestScore) bestScore = score;
          scored.add((idx: idx, score: score));
        }

        final topChoices = scored
            .where((s) => s.score <= bestScore + 1)
            .toList();
        final chosen = topChoices[rng.nextInt(topChoices.length)];
        final picked = pool.removeAt(chosen.idx);
        result.add(picked);

        for (final k in extractArtistKeys(picked.artist)) {
          artistCount[k] = (artistCount[k] ?? 0) + 1;
          lastSeenStep[k] = step;
        }
        step++;
      } else {
        final nextItem = pool.removeAt(0);
        final slot = _findNonCollidingSlot(result, nextItem, anchorTrack, rng);
        if (slot >= 0) {
          result.insert(slot, nextItem);
        } else {
          result.add(nextItem);
        }
        for (final k in extractArtistKeys(nextItem.artist)) {
          artistCount[k] = (artistCount[k] ?? 0) + 1;
          lastSeenStep[k] = step;
        }
        step++;
      }
    }

    return result;
  }

  /// Filters out seed/same-title variants and already-excluded IDs, suppresses
  /// Liked Songs when enough unliked alternatives exist, randomizes order, and
  /// prevents same-artist back-to-back playback.
  static List<Track> mixRadioTracks({
    required List<Track> candidates,
    Track? seedTrack,
    String? seedId,
    String? seedTitle,
    String? seedArtist,
    Track? prevTrack,
    List<String> recentArtists = const [],
    Set<String> excludeIds = const {},
    Set<String> excludeTitleKeys = const {},
    Set<String> likedIds = const {},
    Set<String> likedTitleKeys = const {},
    int limit = 25,
    int maxDurationSec = 900,
    math.Random? random,
  }) {
    final effectiveSeedId = (seedId ?? seedTrack?.cleanId ?? '').replaceFirst(
      'yt:',
      '',
    );
    final rawSeedTitle = seedTitle ?? seedTrack?.title ?? '';
    final seedTitleKey = normalizeTitleKey(rawSeedTitle);

    final seenIds = <String>{
      if (effectiveSeedId.isNotEmpty) effectiveSeedId,
      ...excludeIds.map((e) => e.replaceFirst('yt:', '')),
    };
    final seenTitle = <String>{
      if (seedTitleKey.isNotEmpty) seedTitleKey,
      ...excludeTitleKeys.where((k) => k.isNotEmpty),
    };
    final seenTitleArtist = <String>{};

    final fresh = <Track>[];
    final likedFallback = <Track>[];
    final longFallback = <Track>[];

    for (final c in candidates) {
      final cid = c.cleanId;
      if (cid.isEmpty || seenIds.contains(cid)) continue;

      final tKey = normalizeTitleKey(c.title);
      if (tKey.isNotEmpty && seenTitle.contains(tKey)) {
        continue;
      }

      final aKey = primaryArtistKey(c.artist);
      final pairKey =
          '${tKey.isNotEmpty ? tKey : c.title.toLowerCase()}::${aKey.isNotEmpty ? aKey : c.artist.toLowerCase()}';
      if (seenTitleArtist.contains(pairKey)) continue;

      seenIds.add(cid);
      if (tKey.isNotEmpty) seenTitle.add(tKey);
      seenTitleArtist.add(pairKey);

      if (c.durationSec > maxDurationSec) {
        longFallback.add(c);
        continue;
      }

      final isLiked =
          likedIds.contains(cid) ||
          likedIds.contains(c.id) ||
          (tKey.isNotEmpty && likedTitleKeys.contains(tKey));
      if (isLiked) {
        likedFallback.add(c);
      } else {
        fresh.add(c);
      }
    }

    final rng = random ?? math.Random();
    final combined = fresh.length >= 5 ? fresh : [...fresh, ...likedFallback];
    final withLong = combined.length >= 5
        ? combined
        : [...combined, ...longFallback];

    final diversified = diversifyTracks(
      withLong,
      prevTrack: prevTrack ?? seedTrack,
      prevArtist: prevTrack?.artist ?? seedArtist ?? seedTrack?.artist,
      recentArtists: recentArtists,
      random: rng,
    );
    return diversified.take(limit).toList();
  }

  Future<List<Track>> getRadio(
    String videoId, {
    String? title,
    String? artist,
    Track? prevTrack,
    List<String> altSeedIds = const [],
    List<String> recentArtists = const [],
    Set<String> excludeIds = const {},
    Set<String> excludeTitleKeys = const {},
    Set<String> likedIds = const {},
    Set<String> likedTitleKeys = const {},
    int limit = 25,
    math.Random? random,
  }) async {
    final cleanId = videoId.replaceFirst('yt:', '');
    final pool = <Track>[];
    final rng = random ?? math.Random();

    if (cleanId.isNotEmpty && !cleanId.startsWith('saavn:')) {
      final initialBatches = await Future.wait([
        _innertube.getRadioMix(cleanId, limit: 45).catchError((_) => <Track>[]),
        getRelatedTracks(cleanId, limit: limit).catchError((_) => <Track>[]),
      ]);
      for (final b in initialBatches) {
        pool.addAll(b);
      }
    }

    List<Track> runMix(Set<String> ids, Set<String> titleKeys) =>
        mixRadioTracks(
          candidates: pool,
          seedId: cleanId,
          seedTitle: title,
          seedArtist: artist,
          prevTrack: prevTrack,
          recentArtists: recentArtists,
          excludeIds: ids,
          excludeTitleKeys: titleKeys,
          likedIds: likedIds,
          likedTitleKeys: likedTitleKeys,
          limit: limit,
          random: rng,
        );

    int countDistinctArtists(List<Track> list) => list
        .map((t) => primaryArtistKey(t.artist))
        .where((k) => k.isNotEmpty)
        .toSet()
        .length;

    var mixed = runMix(excludeIds, excludeTitleKeys);

    // Branch to secondary queue/pool seeds if primary track's mix overlapped queue or lacked artist variety
    if (mixed.length < math.min(limit, 10) || countDistinctArtists(mixed) < 3) {
      final branchIds = <String>[];
      final seenSeeds = <String>{cleanId};
      for (final sid in altSeedIds) {
        final c = sid.replaceFirst('yt:', '');
        if (c.isNotEmpty && !c.startsWith('saavn:') && !seenSeeds.contains(c)) {
          seenSeeds.add(c);
          branchIds.add(c);
          if (branchIds.length >= 2) break;
        }
      }
      final seedAnchor = artist != null && artist.isNotEmpty
          ? Track(
              id: cleanId,
              title: title ?? '',
              artist: artist,
              durationSec: 0,
              thumb: '',
            )
          : null;
      for (final cand in pool) {
        if (branchIds.length >= 3) break;
        final c = cand.cleanId;
        if (c.isNotEmpty &&
            !c.startsWith('saavn:') &&
            !seenSeeds.contains(c) &&
            !sharesArtist(cand, seedAnchor)) {
          seenSeeds.add(c);
          branchIds.add(c);
        }
      }
      if (branchIds.isNotEmpty) {
        final extraBatches = await Future.wait(
          branchIds.map(
            (sid) => _innertube
                .getRadioMix(sid, limit: 35)
                .catchError((_) => <Track>[]),
          ),
        );
        for (final b in extraBatches) {
          pool.addAll(b);
        }
        mixed = runMix(excludeIds, excludeTitleKeys);
      }
    }

    // Broad multi-artist discovery fallback (evaluated AFTER filtering excludeIds)
    if (mixed.length < math.min(limit, 10) || countDistinctArtists(mixed) < 3) {
      final saavn = SaavnService();
      const discoveryPool = [
        'top english hits 2026',
        'trending viral pop songs',
        'indie electronic chill mix',
        'midnight synthwave r&b',
        'feel good pop hits',
        'late night chill songs',
      ];
      final q1 = discoveryPool[rng.nextInt(discoveryPool.length)];
      final queries = <String>[q1];
      final pArtist = primaryArtistKey(artist ?? '');
      if (pArtist.isNotEmpty && countDistinctArtists(mixed) < 2) {
        queries.add('$pArtist similar artists mix');
      } else {
        final remaining = discoveryPool.where((q) => q != q1).toList();
        queries.add(remaining[rng.nextInt(remaining.length)]);
      }

      try {
        final results = await Future.wait([
          ...queries.map(
            (q) => saavn.search(q, limit: 15).catchError((_) => <Track>[]),
          ),
          ...queries.map(
            (q) => _innertube
                .search(q, 'songs')
                .then((r) => r.songs)
                .catchError((_) => <Track>[]),
          ),
        ]);
        for (final list in results) {
          pool.addAll(list);
        }
      } catch (_) {}
      mixed = runMix(excludeIds, excludeTitleKeys);
    }

    // Marathon session fallback: relax long-session excludeIds to most recent 15 tracks
    if (mixed.isEmpty && pool.isNotEmpty) {
      final shortExcludes = <String>{
        if (cleanId.isNotEmpty) cleanId,
        ...excludeIds.toList().reversed.take(15),
      };
      mixed = runMix(shortExcludes, const {});
    }

    return mixed;
  }

  Future<List<Track>> getRelatedTracks(String videoId, {int limit = 15}) async {
    final cleanId = videoId.replaceFirst('yt:', '');
    try {
      final video = await _yt.videos
          .get(cleanId)
          .timeout(const Duration(seconds: 5));
      final related = await _yt.videos
          .getRelatedVideos(video)
          .timeout(const Duration(seconds: 6));
      if (related != null && related.isNotEmpty) {
        return related
            .take(limit)
            .map(
              (item) => Track(
                id: item.id.value,
                title: item.title,
                artist: item.author,
                durationSec: item.duration?.inSeconds ?? 180,
                thumb: item.thumbnails.highResUrl.isNotEmpty
                    ? item.thumbnails.highResUrl
                    : 'https://i.ytimg.com/vi/${item.id.value}/hqdefault.jpg',
              ),
            )
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<List<Track>> getPlaylistTracks(String playlistIdOrUrl) async {
    try {
      final playlist = await _yt.playlists.get(playlistIdOrUrl);
      final videos = await _yt.playlists
          .getVideos(playlist.id)
          .take(80)
          .toList();
      return videos
          .map(
            (v) => Track(
              id: v.id.value,
              title: v.title,
              artist: v.author,
              durationSec: v.duration?.inSeconds ?? 180,
              thumb: v.thumbnails.highResUrl.isNotEmpty
                  ? v.thumbnails.highResUrl
                  : 'https://i.ytimg.com/vi/${v.id.value}/hqdefault.jpg',
              album: playlist.title,
            ),
          )
          .toList();
    } catch (e) {
      debugPrint('[YoutubeService] getPlaylistTracks error: $e');
      return [];
    }
  }

  void dispose() {
    _probeClient.close(force: true);
    _ipv4Client.close(force: true);
    _ipv6Client.close(force: true);
    _http.close();
    _yt.close();
  }
}
