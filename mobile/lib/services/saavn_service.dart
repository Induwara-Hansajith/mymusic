import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:dart_des/dart_des.dart';
import '../models/track.dart';

class SaavnStream {
  final String url;
  final int bitrate;

  const SaavnStream({required this.url, required this.bitrate});
}

class SaavnService {
  static final SaavnService _instance = SaavnService._internal();
  factory SaavnService() => _instance;
  SaavnService._internal();

  static const String _baseUrl = 'https://www.jiosaavn.com/api.php';
  static final List<int> _desKey = utf8.encode('38346591');

  final http.Client _http = http.Client();
  final Map<String, SaavnStream> _streamCache = {};

  static const Map<String, String> _headers = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
    'Accept': 'application/json',
    'Accept-Language': 'en-US,en;q=0.9',
  };

  String _decryptUrl(String encryptedUrl) {
    if (encryptedUrl.trim().isEmpty) return '';
    try {
      final des = DES(key: _desKey, mode: DESMode.ECB, paddingType: DESPaddingType.PKCS5);
      final decodedBytes = base64Decode(encryptedUrl);
      final decrypted = des.decrypt(decodedBytes);
      return utf8.decode(decrypted).trim();
    } catch (e) {
      debugPrint('[SaavnService] Decrypt error: $e');
      return '';
    }
  }

  @visibleForTesting
  List<SaavnStream> selectStreamsForUrl(
    String rawUrl,
    bool supports320, {
    String quality = 'high',
  }) {
    if (rawUrl.isEmpty) return const [];

    int bitrate = 96;
    final match = RegExp(
      r'_(48|96|160|320)\.(mp4|aac|mp3)',
      caseSensitive: false,
    ).firstMatch(rawUrl);
    if (match != null) {
      bitrate = int.tryParse(match.group(1) ?? '96') ?? 96;
    }

    String rewriteBitrate(int target) {
      return rawUrl.replaceAllMapped(
        RegExp(r'_(48|96|160|320)\.(mp4|aac|mp3)', caseSensitive: false),
        (m) => '_$target.${m.group(2)}',
      );
    }

    final cleanQuality = quality.trim().toLowerCase();
    final list = <SaavnStream>[];
    final seen = <String>{};
    void addCandidate(String url, int kbps) {
      if (url.isNotEmpty && seen.add(url)) {
        list.add(SaavnStream(url: url, bitrate: kbps));
      }
    }

    if (cleanQuality == 'low') {
      addCandidate(rewriteBitrate(96), 96);
      addCandidate(rewriteBitrate(48), 48);
      addCandidate(rawUrl, bitrate);
      return list;
    }

    if (cleanQuality == 'medium') {
      addCandidate(rewriteBitrate(160), 160);
      addCandidate(rewriteBitrate(96), 96);
      addCandidate(rawUrl, bitrate);
      if (supports320) {
        addCandidate(rewriteBitrate(320), 320);
      }
      return list;
    }

    if (supports320) {
      final url320 = rawUrl.replaceAllMapped(
        RegExp(r'_(48|96|160)\.(mp4|aac|mp3)', caseSensitive: false),
        (m) => '_320.${m.group(2)}',
      );
      if (url320 != rawUrl) {
        addCandidate(url320, 320);
      }
    }
    addCandidate(rawUrl, bitrate);
    return list;
  }

  @visibleForTesting
  List<SaavnStream> candidateStreamsForQuality(
    String encryptedUrl,
    bool supports320, {
    String quality = 'high',
  }) =>
      selectStreamsForUrl(
        _decryptUrl(encryptedUrl),
        supports320,
        quality: quality,
      );

  List<SaavnStream> _candidateStreams(
    String encryptedUrl,
    bool supports320, {
    String quality = 'high',
  }) =>
      candidateStreamsForQuality(encryptedUrl, supports320, quality: quality);

  Future<bool> _probeUrl(String url) async {
    try {
      final res = await _http
          .get(Uri.parse(url), headers: const {'Range': 'bytes=0-1'})
          .timeout(const Duration(seconds: 2));
      return res.statusCode == 200 || res.statusCode == 206;
    } catch (_) {
      return false;
    }
  }

  Future<SaavnStream?> _pickVerifiedStream(List<SaavnStream> candidates) async {
    for (final c in candidates) {
      if (await _probeUrl(c.url)) return c;
    }
    return null;
  }

  static const Set<String> _artistStopWords = {
    'the', 'and', 'for', 'with', 'from', 'feat', 'ft', 'you', 'are', 'was',
    'various', 'artists', 'artist', 'official', 'music', 'topic', 'vevo',
  };

  static Set<String> _tokens(String s, {bool stripStopWords = false}) {
    return _unescapeHtmlStatic(s)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2 && (!stripStopWords || !_artistStopWords.contains(w)))
        .toSet();
  }

  static final RegExp _unwantedModRe = RegExp(
    r'\b(?:nightcore|slowed|reverb|sped\s*up|instrumental|karaoke|bgm|ringtone|8d\s*audio|8d|lofi|lo-fi|unplugged|reprise|emulation|lullaby|originally\s+performed|originally\s+perfomed|guide\s*melody|off\s*vocal|8[-\s]?bit|16[-\s]?bit|piano|violin|flute|saxophone|cello|music\s*box|orchestra|orchestral|techno|hypertechno|hardtekk|mashup|tribute|parody|cover)\b',
    caseSensitive: false,
  );
  static final RegExp _unwantedVersionRe = RegExp(
    r'\b(?:piano|violin|guitar|acoustic|instrumental|karaoke|lullaby|melody|8-?bit|16-?bit|emulation|lofi|lo-fi|techno|orchestral|tribute|cover|club|trap|remix|slowed|reverb)\s+version\b',
    caseSensitive: false,
  );
  static final RegExp _unwantedArtistRe = RegExp(
    r'\b(?:karaoke|instrumental|8-?bit|arcade\s+player|piano\s+guys|atlantic\s+(?:notes|lights)|key\s+by\s+key|capybara\s+piano|lullaby|zzang|lofi|nightcore|tribute)\b',
    caseSensitive: false,
  );

  static bool isAccurateMatch(
    Map<String, dynamic> item,
    String targetTitle,
    String targetArtist, {
    int expectedDurationSec = 0,
  }) {
    final moreInfo = item['more_info'] as Map<String, dynamic>?;
    final candTitle = _unescapeHtmlStatic(item['title']?.toString() ?? '');
    final candAlbum = _unescapeHtmlStatic(moreInfo?['album']?.toString() ?? '');

    if (!_unwantedModRe.hasMatch(targetTitle) &&
        (_unwantedModRe.hasMatch(candTitle) || _unwantedVersionRe.hasMatch(candTitle))) {
      return false;
    }
    if (!_unwantedModRe.hasMatch(targetTitle) &&
        RegExp(
          r'\b(?:instrumental|karaoke|bgm|ringtone|emulation|8-?bit|16-?bit|tribute|cover)\b',
          caseSensitive: false,
        ).hasMatch(candAlbum)) {
      return false;
    }

    final wantTitleTokens = _tokens(_cleanQueryStatic(targetTitle));
    final gotTitleTokens = _tokens(_cleanQueryStatic(candTitle));
    if (wantTitleTokens.isEmpty || gotTitleTokens.isEmpty) return false;

    final titleOverlap = wantTitleTokens.intersection(gotTitleTokens).length;
    if (titleOverlap == 0) return false;
    final minOverlap = wantTitleTokens.length <= 2
        ? wantTitleTokens.length
        : math.max(2, (wantTitleTokens.length * 0.75).ceil());
    if (titleOverlap < minOverlap) return false;
    if (gotTitleTokens.length > wantTitleTokens.length + 3) return false;

    // Verify performing primary artists/singers (never songwriter credits in more_info['music'])
    final paNames = (moreInfo?['artistMap']?['primary_artists'] as List? ?? [])
        .map((a) => (a is Map ? a['name']?.toString() : '') ?? '')
        .where((s) => s.trim().isNotEmpty)
        .toList();
    final singerNames = (moreInfo?['artistMap']?['singers'] as List? ?? [])
        .map((a) => (a is Map ? a['name']?.toString() : '') ?? '')
        .where((s) => s.trim().isNotEmpty)
        .toList();
    final rawPerformers = paNames.isNotEmpty
        ? paNames.join(' ')
        : (singerNames.isNotEmpty
            ? singerNames.join(' ')
            : (item['subtitle']?.toString() ?? '').split(RegExp(r'\s+-\s+')).first);

    if (!_unwantedArtistRe.hasMatch(targetArtist) && _unwantedArtistRe.hasMatch(rawPerformers)) {
      return false;
    }

    final cleanTargetArtist = targetArtist.trim();
    if (cleanTargetArtist.isNotEmpty &&
        !RegExp(r'^unknown(?:\s+artist)?$', caseSensitive: false).hasMatch(cleanTargetArtist)) {
      final candArtistTokens = _tokens(_cleanQueryStatic(rawPerformers), stripStopWords: true);
      final wantArtistTokens = _tokens(_cleanQueryStatic(cleanTargetArtist), stripStopWords: true);
      if (wantArtistTokens.isNotEmpty) {
        if (candArtistTokens.isEmpty || wantArtistTokens.intersection(candArtistTokens).isEmpty) {
          return false;
        }
      }
    }

    if (expectedDurationSec > 20) {
      final candDur = int.tryParse(moreInfo?['duration']?.toString() ?? '') ?? 0;
      if (candDur > 20) {
        final tolerance = math.max(22.0, expectedDurationSec * 0.25);
        if ((candDur - expectedDurationSec).abs() > tolerance) {
          return false;
        }
      }
    }
    return true;
  }

  Future<List<Track>> search(String query, {int limit = 20}) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final wantsMod = _unwantedModRe.hasMatch(q);

    try {
      final uri = Uri.parse(
        '$_baseUrl?__call=search.getResults&_format=json&_marker=0&api_version=4&ctx=web6dot0&q=${Uri.encodeComponent(q)}&p=1&n=$limit',
      );
      final res = await _http.get(uri, headers: _headers).timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return [];

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final results = data['results'] as List<dynamic>?;
      if (results == null || results.isEmpty) return [];

      final tracks = <Track>[];
      for (final item in results) {
        if (item is! Map<String, dynamic>) continue;

        final id = item['id']?.toString() ?? '';
        var title = item['title']?.toString() ?? '';
        title = _unescapeHtml(title);

        final moreInfo = item['more_info'] as Map<String, dynamic>?;
        final artistList = moreInfo?['artistMap']?['primary_artists'] as List<dynamic>?;
        String artist = 'Unknown Artist';
        if (artistList != null && artistList.isNotEmpty) {
          artist = artistList.map((a) => a['name']?.toString() ?? '').where((s) => s.isNotEmpty).join(', ');
        }

        if (!wantsMod &&
            (_unwantedModRe.hasMatch(title) ||
                _unwantedVersionRe.hasMatch(title) ||
                _unwantedArtistRe.hasMatch(artist))) {
          continue;
        }

        var thumb = item['image']?.toString() ?? '';
        thumb = thumb.replaceAll(RegExp(r'150x150|50x50'), '500x500').replaceFirst('http://', 'https://');

        final durStr = moreInfo?['duration']?.toString();
        final durationSec = int.tryParse(durStr ?? '') ?? 180;
        final album = moreInfo?['album']?.toString();

        tracks.add(Track(
          id: 'saavn:$id',
          title: title,
          artist: artist,
          durationSec: durationSec,
          thumb: thumb,
          album: album,
        ));
      }
      return tracks;
    } catch (e) {
      debugPrint('[SaavnService] Search error: $e');
      return [];
    }
  }

  Future<SaavnStream?> resolveStream(
    String title,
    String artist, {
    String? directSongId,
    int expectedDurationSec = 0,
    String quality = 'high',
  }) async {
    final cleanQuality = quality.trim().toLowerCase().isEmpty
        ? 'high'
        : quality.trim().toLowerCase();
    final baseKey = (directSongId != null && directSongId.isNotEmpty)
        ? directSongId
        : '${title.toLowerCase()} - ${artist.toLowerCase()}';
    final cacheKey = '$baseKey:$cleanQuality';
    if (_streamCache.containsKey(cacheKey)) {
      return _streamCache[cacheKey];
    }

    try {
      if (directSongId != null && directSongId.isNotEmpty) {
        final stream = await _getSongDetails(
          directSongId.replaceFirst('saavn:', ''),
          quality: cleanQuality,
        );
        if (stream != null) {
          _streamCache[cacheKey] = stream;
          return stream;
        }
      }

      final cleanTitle = _cleanQuery(title);
      final cleanArtist = _cleanQuery(artist);
      if (cleanTitle.isEmpty) return null;
      final useArtist = cleanArtist.isNotEmpty &&
          !RegExp(r'^unknown(?:\s+artist)?$', caseSensitive: false).hasMatch(cleanArtist);
      final query = useArtist ? '$cleanTitle $cleanArtist' : cleanTitle;

      final uri = Uri.parse(
        '$_baseUrl?__call=search.getResults&_format=json&_marker=0&api_version=4&ctx=web6dot0&q=${Uri.encodeComponent(query)}&p=1&n=8',
      );
      final res = await _http.get(uri, headers: _headers).timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return null;

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final results = data['results'] as List<dynamic>?;
      if (results == null || results.isEmpty) {
        return null;
      }

      for (final rawItem in results.whereType<Map<String, dynamic>>()) {
        if (!isAccurateMatch(
          rawItem,
          title,
          artist,
          expectedDurationSec: expectedDurationSec,
        )) {
          continue;
        }
        final moreInfo = rawItem['more_info'] as Map<String, dynamic>?;
        final encUrl = moreInfo?['encrypted_media_url']?.toString() ?? '';
        final has320 = moreInfo?['320kbps'] == 'true' || moreInfo?['320kbps'] == true;
        final candidates = _candidateStreams(
          encUrl,
          has320,
          quality: cleanQuality,
        );
        final verified = await _pickVerifiedStream(candidates);
        if (verified != null) {
          _streamCache[cacheKey] = verified;
          return verified;
        }
      }
    } catch (e) {
      debugPrint('[SaavnService] resolveStream error: $e');
    }
    return null;
  }

  Future<SaavnStream?> _getSongDetails(
    String songId, {
    String quality = 'high',
  }) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl?__call=song.getDetails&_format=json&_marker=0&api_version=4&ctx=web6dot0&pids=$songId',
      );
      final res = await _http.get(uri, headers: _headers).timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return null;

      final data = jsonDecode(res.body);
      Map<String, dynamic>? songObj;
      if (data is Map<String, dynamic>) {
        if (data['songs'] is List && (data['songs'] as List).isNotEmpty) {
          songObj = (data['songs'] as List).first as Map<String, dynamic>?;
        } else if (data[songId] is Map<String, dynamic>) {
          songObj = data[songId] as Map<String, dynamic>?;
        } else {
          for (final val in data.values) {
            if (val is Map<String, dynamic>) {
              songObj = val;
              break;
            }
          }
        }
      }

      if (songObj == null) return null;
      final moreInfo = songObj['more_info'] as Map<String, dynamic>?;
      final encUrl = moreInfo?['encrypted_media_url']?.toString() ?? '';
      final has320 = moreInfo?['320kbps'] == 'true' || moreInfo?['320kbps'] == true;

      return await _pickVerifiedStream(
        _candidateStreams(encUrl, has320, quality: quality),
      );
    } catch (e) {
      debugPrint('[SaavnService] _getSongDetails error: $e');
      return null;
    }
  }

  static String _cleanQueryStatic(String s) {
    return _unescapeHtmlStatic(s)
        .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), ' ')
        .replaceAll(
          RegExp(
            r'\b(?:feat\.?|ft\.?|official(?:\s+(?:audio|video|music\s+video|lyric(?:s)?\s+video|visualizer))?)\b.*',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _unescapeHtmlStatic(String s) {
    return s
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&#039;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  String _cleanQuery(String s) => _cleanQueryStatic(s);

  String _unescapeHtml(String s) => _unescapeHtmlStatic(s);
}
