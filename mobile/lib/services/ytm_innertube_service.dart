import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/track.dart';
import '../models/ytm_models.dart';
import 'region_service.dart';

class YtmInnertubeService {
  static final YtmInnertubeService _instance = YtmInnertubeService._internal();
  factory YtmInnertubeService() => _instance;
  YtmInnertubeService._internal();

  static const _endpoint = 'https://music.youtube.com/youtubei/v1';
  String _regionSetting = 'auto';

  void setRegionSetting(String setting) {
    _regionSetting = RegionService.normalizeSetting(setting);
  }

  MusicRegion resolveActiveRegion([String? regionCode]) {
    final effective = (regionCode != null && regionCode.trim().isNotEmpty)
        ? regionCode
        : _regionSetting;
    return RegionService.resolveRegion(effective);
  }

  Map<String, dynamic> _buildContext({String? gl}) {
    final activeGl = (gl != null && gl.trim().isNotEmpty)
        ? gl.trim().toUpperCase()
        : resolveActiveRegion().gl;
    return {
      'client': {
        'clientName': 'WEB_REMIX',
        'clientVersion': '1.20241106.01.00',
        'hl': 'en',
        'gl': activeGl,
      },
    };
  }

  static const Map<String, String> _searchParams = {
    'songs': 'EgWKAQIIAWoMEAMQBBAJEAoQBRAV',
    'videos': 'EgWKAQIQAWoMEAMQBBAJEAoQBRAV',
    'albums': 'EgWKAQIYAWoMEAMQBBAJEAoQBRAV',
    'artists': 'EgWKAQIgAWoMEAMQBBAJEAoQBRAV',
    'playlists': 'EgWKAQIoAWoMEAMQBBAJEAoQBRAV',
  };

  final http.Client _http = http.Client();
  final Map<String, YtmAlbum> _albumCache = {};
  final Map<String, YtmArtist> _artistCache = {};
  final Map<String, String> _artistThumbCache = {};

  Future<Map<String, dynamic>?> _post(
    String path,
    Map<String, dynamic> body, {
    String? gl,
  }) async {
    try {
      final resp = await _http
          .post(
            Uri.parse('$_endpoint/$path?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
            },
            body: jsonEncode({'context': _buildContext(gl: gl), ...body}),
          )
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (e) {
      debugPrint('[YtmInnertube] $path error: $e');
    }
    return null;
  }

  static String upgradeThumbUrl(String url, {bool highRes = true}) {
    if (url.isEmpty) return '';
    if (url.contains('googleusercontent.com') || url.contains('ggpht.com')) {
      if (RegExp(r'=w\d+-h\d+', caseSensitive: false).hasMatch(url)) {
        return url.replaceAll(
          RegExp(r'=w\d+-h\d+[^?]*', caseSensitive: false),
          highRes ? '=w720-h720-l90-rj' : '=w360-h360-l90-rj',
        );
      }
      if (RegExp(r'=s\d+', caseSensitive: false).hasMatch(url)) {
        return url.replaceAll(
          RegExp(r'=s\d+[^?]*', caseSensitive: false),
          highRes ? '=s720-l90-rj' : '=s360-l90-rj',
        );
      }
      return url;
    }
    if (url.contains('saavncdn.com')) {
      return url
          .replaceAll(RegExp(r'(?:50x50|150x150|250x250)'), '500x500')
          .replaceFirst('http://', 'https://');
    }
    if (url.contains('ytimg.com') || url.contains('youtube.com/vi')) {
      final clean = url.split('?').first;
      // Use hqdefault as baseline normalized URL for notifications & fallbacks.
      return clean.replaceAll(
        RegExp(
          r'/(?:default|mqdefault|sddefault|maxresdefault)\.jpg$',
          caseSensitive: false,
        ),
        '/hqdefault.jpg',
      );
    }
    return url;
  }

  /// Returns ordered UI thumbnail candidates, preferring a reliably available
  /// image before trying optional high-resolution endpoints that often 404.
  static List<String> hdThumbCandidates(
    String url, {
    bool preferMaxRes = true,
  }) {
    if (url.isEmpty) return const [];
    if (url.contains('ytimg.com') || url.contains('youtube.com/vi')) {
      final clean = url.split('?').first;
      final match = RegExp(r'/vi(?:_webp)?/([A-Za-z0-9_-]{11})/')
          .firstMatch(clean);
      if (match != null) {
        final vid = match.group(1)!;
        final base = 'https://i.ytimg.com/vi/$vid';
        return preferMaxRes
            ? [
                '$base/sddefault.jpg',
                '$base/maxresdefault.jpg',
                '$base/hqdefault.jpg',
                '$base/mqdefault.jpg',
                '$base/default.jpg',
              ]
            : [
                '$base/hqdefault.jpg',
                '$base/mqdefault.jpg',
                '$base/default.jpg',
              ];
      }
    }
    if (url.contains('googleusercontent.com') || url.contains('ggpht.com')) {
      final out = <String>[];
      final primary = upgradeThumbUrl(url, highRes: preferMaxRes);
      if (preferMaxRes &&
          RegExp(r'=w\d+-h\d+', caseSensitive: false).hasMatch(url)) {
        out.add(
          url.replaceAll(
            RegExp(r'=w\d+-h\d+[^?]*', caseSensitive: false),
            '=w1024-h1024-l90-rj',
          ),
        );
      }
      if (!out.contains(primary)) out.add(primary);
      final safe544 = url
          .replaceAll(
            RegExp(r'=w\d+-h\d+[^?]*', caseSensitive: false),
            '=w544-h544-l90-rj',
          )
          .replaceAll(
            RegExp(r'=s\d+[^?]*', caseSensitive: false),
            '=s544-l90-rj',
          );
      if (!out.contains(safe544)) out.add(safe544);
      return out;
    }
    return [upgradeThumbUrl(url, highRes: preferMaxRes)];
  }

  static bool isLetterboxYtThumb(String url) =>
      url.contains('ytimg.com') &&
      (url.endsWith('/sddefault.jpg') ||
          url.endsWith('/hqdefault.jpg') ||
          url.endsWith('/default.jpg'));

  static String _runsText(dynamic obj) {
    if (obj == null) return '';
    if (obj is String) return obj;
    if (obj is Map) {
      if (obj['simpleText'] is String) return obj['simpleText'] as String;
      final runs = obj['runs'];
      if (runs is List) {
        return runs.map((r) => (r is Map ? r['text'] : '') ?? '').join('');
      }
    }
    return '';
  }

  static String _extractThumb(dynamic renderer) {
    if (renderer is! Map) return '';
    for (final key in const ['thumbnail', 'thumbnailRenderer']) {
      final thumbObj = renderer[key];
      List? thumbs;
      if (thumbObj is Map) {
        if (thumbObj['musicThumbnailRenderer'] is Map) {
          thumbs =
              (thumbObj['musicThumbnailRenderer']['thumbnail']
                      as Map?)?['thumbnails']
                  as List?;
        } else if (thumbObj['croppedSquareThumbnailRenderer'] is Map) {
          thumbs =
              (thumbObj['croppedSquareThumbnailRenderer']['thumbnail']
                      as Map?)?['thumbnails']
                  as List?;
        } else if (thumbObj['thumbnails'] is List) {
          thumbs = thumbObj['thumbnails'] as List?;
        }
      }
      if (thumbs != null && thumbs.isNotEmpty) {
        final last = thumbs.last;
        if (last is Map && last['url'] is String) {
          return upgradeThumbUrl(last['url'] as String);
        }
      }
    }
    return '';
  }

  static int _parseDuration(String text) {
    final parts = text.trim().split(':');
    if (parts.length < 2 || parts.length > 3) return 0;
    int total = 0;
    for (final p in parts) {
      final n = int.tryParse(p);
      if (n == null) return 0;
      total = total * 60 + n;
    }
    return total;
  }

  static final _timeRe = RegExp(r'^(?:\d+:)?\d{1,2}:\d{2}$');
  static final _kindRe = RegExp(
    r'^(?:song|video|album|ep|single|playlist|artist|featured on|profile|podcast|episode|top result)$',
    caseSensitive: false,
  );
  static final _metricRe = RegExp(
    r'^\d+(?:[.,]\d+)?\s*[KMB]?\s*(?:plays|views|subscribers|songs|videos)$',
    caseSensitive: false,
  );

  Track? _parseListItemAsTrack(
    Map<String, dynamic> item, {
    String forceType = '',
  }) {
    final playlistItemData = item['playlistItemData'] as Map?;
    final overlayEp =
        ((item['overlay']
                as Map?)?['musicItemThumbnailOverlayRenderer']?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint']
            as Map?);
    final videoId =
        (playlistItemData?['videoId'] as String?) ??
        (overlayEp?['watchEndpoint']?['videoId'] as String?) ??
        (item['navigationEndpoint']?['watchEndpoint']?['videoId'] as String?);
    if (videoId == null || videoId.isEmpty) return null;

    final flexCols = item['flexColumns'] as List? ?? [];
    String title = '';
    if (flexCols.isNotEmpty) {
      title = _runsText(
        (flexCols[0]
            as Map?)?['musicResponsiveListItemFlexColumnRenderer']?['text'],
      );
    }
    if (title.isEmpty) title = 'Unknown title';

    String artist = '';
    String? artistId;
    String album = '';
    String? albumId;
    int dur = 0;

    for (int i = 1; i < flexCols.length; i++) {
      final textObj =
          (flexCols[i]
              as Map?)?['musicResponsiveListItemFlexColumnRenderer']?['text'];
      final runs = (textObj is Map ? textObj['runs'] : null) as List? ?? [];
      for (final r in runs) {
        if (r is! Map) continue;
        final txt = (r['text'] as String? ?? '').trim();
        if (txt.isEmpty ||
            txt == '•' ||
            _kindRe.hasMatch(txt) ||
            _metricRe.hasMatch(txt)) {
          continue;
        }
        if (_timeRe.hasMatch(txt)) {
          dur = _parseDuration(txt);
          continue;
        }
        final browseId =
            (r['navigationEndpoint']?['browseEndpoint']?['browseId']
                as String?);
        final pageType =
            (r['navigationEndpoint']?['browseEndpoint']?['browseEndpointContextSupportedConfigs']?['browseEndpointContextMusicConfig']?['pageType']
                as String?) ??
            '';
        if (browseId != null &&
            (browseId.startsWith('MPRE') || pageType.contains('ALBUM'))) {
          album = txt;
          albumId = browseId;
        } else if (browseId != null &&
            (browseId.startsWith('UC') || pageType.contains('ARTIST'))) {
          artist = artist.isEmpty ? txt : '$artist, $txt';
          artistId ??= browseId;
        } else if (!RegExp(r'^\d{4}$').hasMatch(txt)) {
          if (artist.isEmpty) {
            artist = txt;
          } else if (album.isEmpty && i > 1) {
            album = txt;
          }
        }
      }
    }

    final fixedCols = item['fixedColumns'] as List? ?? [];
    if (dur == 0 && fixedCols.isNotEmpty) {
      final t = _runsText(
        (fixedCols[0]
            as Map?)?['musicResponsiveListItemFixedColumnRenderer']?['text'],
      );
      dur = _parseDuration(t);
    }

    var thumb = _extractThumb(item);
    if (thumb.isEmpty && RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) {
      thumb = 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
    }

    final isVideo = forceType == 'video';
    return Track(
      id: videoId,
      title: title,
      artist: artist.isEmpty ? 'Unknown' : artist,
      artistId: artistId,
      album: album.isEmpty ? null : album,
      albumId: albumId,
      durationSec: dur > 0 ? dur : 180,
      thumb: thumb,
      type: isVideo ? 'video' : 'song',
    );
  }

  YtmAlbum? _parseListItemAsAlbum(Map<String, dynamic> item) {
    final browseId =
        item['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
    if (browseId == null || browseId.isEmpty) return null;
    final flexCols = item['flexColumns'] as List? ?? [];
    final title = flexCols.isNotEmpty
        ? _runsText(
            (flexCols[0]
                as Map?)?['musicResponsiveListItemFlexColumnRenderer']?['text'],
          )
        : 'Album';
    String artist = '';
    String? artistId;
    String year = '';
    for (int i = 1; i < flexCols.length; i++) {
      final runs =
          ((flexCols[i]
                  as Map?)?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'])
              as List? ??
          [];
      for (final r in runs) {
        if (r is! Map) continue;
        final txt = (r['text'] as String? ?? '').trim();
        if (txt.isEmpty || txt == '•' || _kindRe.hasMatch(txt)) continue;
        if (RegExp(r'^\d{4}$').hasMatch(txt)) {
          year = txt;
          continue;
        }
        final bid =
            r['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
        if (artist.isEmpty) {
          artist = txt;
          artistId = bid;
        }
      }
    }
    return YtmAlbum(
      id: browseId,
      title: title.isEmpty ? 'Album' : title,
      artist: artist,
      artistId: artistId,
      year: year,
      thumb: _extractThumb(item),
    );
  }

  YtmArtist? _parseListItemAsArtist(Map<String, dynamic> item) {
    final browseId =
        item['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
    if (browseId == null || browseId.isEmpty) return null;
    final flexCols = item['flexColumns'] as List? ?? [];
    final name = flexCols.isNotEmpty
        ? _runsText(
            (flexCols[0]
                as Map?)?['musicResponsiveListItemFlexColumnRenderer']?['text'],
          )
        : 'Artist';
    return YtmArtist(
      id: browseId,
      name: name.isEmpty ? 'Artist' : name,
      thumb: _extractThumb(item),
    );
  }

  YtmPlaylistRef? _parseListItemAsPlaylist(Map<String, dynamic> item) {
    final browseId =
        item['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
    if (browseId == null || browseId.isEmpty) return null;
    final flexCols = item['flexColumns'] as List? ?? [];
    final title = flexCols.isNotEmpty
        ? _runsText(
            (flexCols[0]
                as Map?)?['musicResponsiveListItemFlexColumnRenderer']?['text'],
          )
        : 'Playlist';
    final owner = flexCols.length > 1
        ? _runsText(
            (flexCols[1]
                as Map?)?['musicResponsiveListItemFlexColumnRenderer']?['text'],
          )
        : '';
    return YtmPlaylistRef(
      id: browseId,
      title: title.isEmpty ? 'Playlist' : title,
      owner: owner,
      thumb: _extractThumb(item),
    );
  }

  dynamic _parseTwoRowItem(Map<String, dynamic> item) {
    final nav = item['navigationEndpoint'] as Map?;
    final browseId = nav?['browseEndpoint']?['browseId'] as String?;
    final videoId = nav?['watchEndpoint']?['videoId'] as String?;
    final pageType =
        (nav?['browseEndpoint']?['browseEndpointContextSupportedConfigs']?['browseEndpointContextMusicConfig']?['pageType']
            as String?) ??
        '';
    final videoType =
        (nav?['watchEndpoint']?['watchEndpointMusicSupportedConfigs']?['watchEndpointMusicConfig']?['musicVideoType']
            as String?) ??
        '';
    final aspect = (item['aspectRatio'] as String?) ?? '';
    final isWideAspect =
        aspect.contains('16_9') || aspect.contains('RECTANGLE');
    final title = _runsText(item['title']);
    final sub = _runsText(item['subtitle']);
    final subParts = sub
        .split('•')
        .map((s) => s.trim())
        .where(
          (s) => s.isNotEmpty && !_kindRe.hasMatch(s) && !_metricRe.hasMatch(s),
        )
        .toList();
    final thumb = _extractThumb(item);

    if (browseId != null &&
        (browseId.startsWith('MPRE') || pageType.contains('ALBUM'))) {
      return YtmAlbum(
        id: browseId,
        title: title,
        artist: subParts.isNotEmpty ? subParts.first : '',
        thumb: thumb,
      );
    }
    if (browseId != null &&
        (browseId.startsWith('UC') || pageType == 'MUSIC_PAGE_TYPE_ARTIST')) {
      return YtmArtist(id: browseId, name: title, thumb: thumb);
    }
    if (browseId != null &&
        (browseId.startsWith('VL') ||
            browseId.startsWith('PL') ||
            pageType.contains('PLAYLIST'))) {
      return YtmPlaylistRef(
        id: browseId,
        title: title,
        owner: subParts.isNotEmpty ? subParts.last : '',
        thumb: thumb,
      );
    }
    if (videoId != null && videoId.isNotEmpty) {
      final isVideo =
          isWideAspect ||
          videoType == 'MUSIC_VIDEO_TYPE_OMV' ||
          videoType == 'MUSIC_VIDEO_TYPE_UGC' ||
          sub.toLowerCase().contains('views');
      return Track(
        id: videoId,
        title: title,
        artist: subParts.isNotEmpty ? subParts.first : 'Unknown',
        durationSec: 180,
        thumb: thumb.isNotEmpty
            ? thumb
            : 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        type: isVideo ? 'video' : 'song',
      );
    }
    return null;
  }

  Track? _parseMultiRowItem(Map<String, dynamic> item) {
    final onTap = item['onTap'] as Map?;
    final overlayEp =
        ((item['overlay']
                as Map?)?['musicItemThumbnailOverlayRenderer']?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint']
            as Map?);
    final videoId =
        (onTap?['watchEndpoint']?['videoId'] as String?) ??
        (overlayEp?['watchEndpoint']?['videoId'] as String?);
    if (videoId == null || videoId.isEmpty) return null;
    final title = _runsText(item['title']);
    final sub = _runsText(item['subtitle']);
    final subParts = sub
        .split('•')
        .map((s) => s.trim())
        .where(
          (s) => s.isNotEmpty && !_kindRe.hasMatch(s) && !_metricRe.hasMatch(s),
        )
        .toList();
    int dur = 0;
    for (final p in subParts) {
      if (_timeRe.hasMatch(p)) dur = _parseDuration(p);
    }
    final thumb = _extractThumb(item);
    return Track(
      id: videoId,
      title: title.isEmpty ? 'Unknown title' : title,
      artist: subParts.isNotEmpty ? subParts.first : 'Unknown',
      durationSec: dur > 0 ? dur : 180,
      thumb: thumb.isNotEmpty
          ? thumb
          : 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
      type: 'song',
    );
  }

  List<YtmHomeChip> _extractChips(Map? sectionList) {
    final raw =
        sectionList?['header']?['chipCloudRenderer']?['chips'] as List? ?? [];
    final out = <YtmHomeChip>[];
    for (final node in raw) {
      if (node is! Map) continue;
      final chip = node['chipCloudChipRenderer'] as Map?;
      if (chip == null) continue;
      final label = _runsText(chip['text']).trim();
      if (label.isEmpty) continue;
      final browseEp = chip['navigationEndpoint']?['browseEndpoint'] as Map?;
      out.add(
        YtmHomeChip(
          id: label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ''),
          label: label,
          browseId: browseEp?['browseId'] as String?,
          params: browseEp?['params'] as String?,
        ),
      );
    }
    return out;
  }

  List<YtmMoodTile> _extractMoodTilesFromSections(List sections) {
    final out = <YtmMoodTile>[];
    final seen = <String>{};
    for (final sec in sections) {
      if (sec is! Map) continue;
      final carousel = sec['musicCarouselShelfRenderer'] as Map?;
      final grid = sec['gridRenderer'] as Map?;
      final items =
          (carousel?['contents'] as List?) ??
          (grid?['items'] as List?) ??
          const [];
      for (final node in items) {
        if (node is! Map) continue;
        final btn = node['musicNavigationButtonRenderer'] as Map?;
        if (btn == null) continue;
        final title = _runsText(btn['buttonText']).trim();
        if (title.isEmpty || !seen.add(title.toLowerCase())) continue;
        final browseEp = btn['clickCommand']?['browseEndpoint'] as Map?;
        out.add(
          YtmMoodTile(
            id: 'mood:${title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}',
            title: title,
            browseId: browseEp?['browseId'] as String?,
            params: browseEp?['params'] as String?,
          ),
        );
      }
    }
    return out;
  }

  String? _extractContinuationToken(Map? sectionList) {
    if (sectionList == null) return null;
    final conts = sectionList['continuations'] as List?;
    if (conts != null && conts.isNotEmpty && conts[0] is Map) {
      final token =
          (conts[0] as Map)['nextContinuationData']?['continuation'] as String?;
      if (token != null && token.isNotEmpty) return token;
    }
    final contents = sectionList['contents'] as List?;
    if (contents != null) {
      for (final item in contents) {
        if (item is Map && item['continuationItemRenderer'] is Map) {
          final token =
              item['continuationItemRenderer']?['continuationEndpoint']?['continuationCommand']?['token']
                  as String?;
          if (token != null && token.isNotEmpty) return token;
        }
      }
    }
    return null;
  }

  @visibleForTesting
  List<YtmHomeShelf> parseHomeSectionsForTest(List sections) =>
      _parseHomeSections(sections);

  List<YtmHomeShelf> _parseHomeSections(List sections) {
    final shelves = <YtmHomeShelf>[];
    for (final sec in sections) {
      if (sec is! Map) continue;
      final carousel = sec['musicCarouselShelfRenderer'] as Map?;
      final listShelf = sec['musicShelfRenderer'] as Map?;
      final gridShelf = sec['gridRenderer'] as Map?;
      final shelf = carousel ?? listShelf ?? gridShelf;
      if (shelf == null) continue;

      final headerRenderer =
          carousel?['header']?['musicCarouselShelfBasicHeaderRenderer'] as Map?;
      final title = carousel != null
          ? _runsText(headerRenderer?['title'])
          : (listShelf != null
                ? _runsText(listShelf['title'])
                : _runsText(
                    gridShelf?['header']?['gridHeaderRenderer']?['title'],
                  ));
      if (RegionService.isBlockedHomeShelfTitle(title)) continue;
      final strapline = _runsText(headerRenderer?['strapline']);
      final moreBrowse =
          (headerRenderer?['moreContentButton']?['buttonRenderer']?['navigationEndpoint']?['browseEndpoint']
              as Map?) ??
          (listShelf?['bottomEndpoint']?['browseEndpoint'] as Map?);
      final moreBrowseId = moreBrowse?['browseId'] as String?;
      final moreParams = moreBrowse?['params'] as String?;
      final numPerCol = (carousel?['numItemsPerColumn'] as num?)?.toInt() ?? 0;

      final contents =
          (shelf['contents'] as List?) ?? (shelf['items'] as List?) ?? [];

      final songs = <Track>[];
      final videos = <Track>[];
      final albums = <YtmAlbum>[];
      final artists = <YtmArtist>[];
      final playlists = <YtmPlaylistRef>[];

      for (final node in contents) {
        if (node is! Map) continue;
        if (node['musicResponsiveListItemRenderer'] is Map) {
          final t = _parseListItemAsTrack(
            Map<String, dynamic>.from(
              node['musicResponsiveListItemRenderer'] as Map,
            ),
          );
          if (t != null) {
            if (t.type == 'video') {
              videos.add(t);
            } else {
              songs.add(t);
            }
          }
        } else if (node['musicMultiRowListItemRenderer'] is Map) {
          final t = _parseMultiRowItem(
            Map<String, dynamic>.from(
              node['musicMultiRowListItemRenderer'] as Map,
            ),
          );
          if (t != null) songs.add(t);
        } else if (node['musicTwoRowItemRenderer'] is Map) {
          final parsed = _parseTwoRowItem(
            Map<String, dynamic>.from(node['musicTwoRowItemRenderer'] as Map),
          );
          if (parsed is Track) {
            if (parsed.type == 'video' ||
                title.toLowerCase().contains('video')) {
              videos.add(parsed.copyWith(type: 'video'));
            } else {
              songs.add(parsed);
            }
          } else if (parsed is YtmAlbum) {
            albums.add(parsed);
          } else if (parsed is YtmArtist) {
            artists.add(parsed);
          } else if (parsed is YtmPlaylistRef) {
            playlists.add(parsed);
          }
        }
      }

      final lowerTitle = title.toLowerCase();
      final isQuickPicks =
          (numPerCol >= 4 ||
          lowerTitle.contains('quick pick') ||
          (songs.length >= 4 &&
              albums.isEmpty &&
              artists.isEmpty &&
              playlists.isEmpty &&
              videos.isEmpty &&
              carousel != null));
      final out = YtmHomeShelf(
        id: 'shelf:${(title.isEmpty ? 'foryou' : title).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}',
        title: title.isEmpty ? 'For you' : title,
        strapline: strapline,
        shelfKind: isQuickPicks ? 'quick_picks' : 'carousel',
        moreBrowseId: moreBrowseId,
        moreParams: moreParams,
        songs: songs,
        videos: videos,
        albums: albums,
        artists: artists,
        playlists: playlists,
      );
      if (!out.isEmpty) shelves.add(out);
    }
    return shelves;
  }

  Future<YtmHomePage> getHomePage({
    String? continuation,
    String? browseParams,
  }) async {
    if (continuation != null && continuation.isNotEmpty) {
      final data = await _post('browse', {'continuation': continuation});
      if (data == null) return const YtmHomePage();
      final sectionList =
          data['continuationContents']?['sectionListContinuation'] as Map?;
      final sections = sectionList?['contents'] as List? ?? [];
      return YtmHomePage(
        shelves: _parseHomeSections(sections),
        continuation: _extractContinuationToken(sectionList),
      );
    }

    final body = <String, dynamic>{'browseId': 'FEmusic_home'};
    if (browseParams != null && browseParams.isNotEmpty) {
      body['params'] = browseParams;
    }
    final data = await _post('browse', body);
    if (data == null) return const YtmHomePage();

    final tabs =
        data['contents']?['singleColumnBrowseResultsRenderer']?['tabs']
            as List? ??
        [];
    if (tabs.isEmpty) return const YtmHomePage();
    final sectionList =
        (tabs[0] as Map?)?['tabRenderer']?['content']?['sectionListRenderer']
            as Map?;
    final sections = sectionList?['contents'] as List? ?? [];
    final chips = _extractChips(sectionList);
    final firstShelves = _parseHomeSections(sections).toList();
    var nextCont = _extractContinuationToken(sectionList);

    // Pull 1 continuation slice on initial fetch so carousels + Quick Picks are rich
    if ((browseParams == null || browseParams.isEmpty) &&
        nextCont != null &&
        nextCont.isNotEmpty) {
      final contPage = await getHomePage(continuation: nextCont);
      for (final sh in contPage.shelves) {
        if (!firstShelves.any(
          (e) => e.title.toLowerCase() == sh.title.toLowerCase(),
        )) {
          firstShelves.add(sh);
        }
      }
      nextCont = contPage.continuation;
    }

    return YtmHomePage(
      chips: chips,
      shelves: firstShelves.take(12).toList(),
      continuation: nextCont,
    );
  }

  Future<Map<String, dynamic>> getExploreAndCharts() async {
    final results = await Future.wait([
      _post('browse', {'browseId': 'FEmusic_explore'}),
      _post('browse', {'browseId': 'FEmusic_charts'}),
    ]);

    final exploreData = results[0];
    final chartsData = results[1];
    final extraShelves = <YtmHomeShelf>[];
    final moodTiles = <YtmMoodTile>[];

    List sectionsOf(Map<String, dynamic>? d) {
      if (d == null) return const [];
      final tabs =
          d['contents']?['singleColumnBrowseResultsRenderer']?['tabs']
              as List? ??
          [];
      if (tabs.isEmpty) return const [];
      final sl =
          (tabs[0] as Map?)?['tabRenderer']?['content']?['sectionListRenderer']
              as Map?;
      return sl?['contents'] as List? ?? const [];
    }

    final exploreSections = sectionsOf(exploreData);
    moodTiles.addAll(_extractMoodTilesFromSections(exploreSections));
    extraShelves.addAll(_parseHomeSections(exploreSections));

    final chartsSections = sectionsOf(chartsData);
    extraShelves.addAll(_parseHomeSections(chartsSections));

    return {'shelves': extraShelves, 'moodTiles': moodTiles};
  }

  Future<YtmHomeShelf?> getRegionalSuggestionsShelf({
    String? regionCode,
    int page = 0,
    int limit = 18,
  }) async {
    final region = resolveActiveRegion(regionCode);
    final query = region.queries[page % region.queries.length];
    final res = await search(query, 'songs', gl: region.gl);
    final songs = res.songs
        .where((t) => t.id.isNotEmpty && t.durationSec <= 900)
        .take(limit)
        .toList();
    if (songs.isEmpty) return null;
    return YtmHomeShelf(
      id: 'region:${region.code.toLowerCase()}',
      title: RegionService.shelfTitleFor(region),
      strapline: region.code == 'GLOBAL' ? 'Region · Global' : 'Region · ${region.code}',
      shelfKind: 'carousel',
      songs: songs,
    );
  }

  Future<YtmHomePage> getRichHome({
    String? moodParams,
    String? regionCode,
  }) async {
    if (moodParams != null && moodParams.isNotEmpty) {
      return getHomePage(browseParams: moodParams);
    }
    final futures = await Future.wait([
      getHomePage(),
      getExploreAndCharts(),
      getRegionalSuggestionsShelf(regionCode: regionCode),
    ]);
    final home = futures[0] as YtmHomePage;
    final exploreMap = futures[1] as Map<String, dynamic>;
    final regionShelf = futures[2] as YtmHomeShelf?;
    final extraShelves =
        (exploreMap['shelves'] as List<YtmHomeShelf>?) ?? const [];
    final moodTiles =
        (exploreMap['moodTiles'] as List<YtmMoodTile>?) ?? const [];

    final merged = <YtmHomeShelf>[];
    final seenTitles = <String>{};
    void addShelf(YtmHomeShelf sh) {
      if (RegionService.isBlockedHomeShelfTitle(sh.title)) return;
      if (seenTitles.add(sh.title.toLowerCase())) {
        merged.add(sh);
      }
    }

    for (final sh in home.shelves) {
      addShelf(sh);
    }
    if (regionShelf != null && !regionShelf.isEmpty) {
      final qpIdx = merged.indexWhere((s) => s.shelfKind == 'quick_picks');
      final insertAt = qpIdx >= 0 ? qpIdx + 1 : 0;
      if (seenTitles.add(regionShelf.title.toLowerCase())) {
        merged.insert(insertAt, regionShelf);
      }
    }
    for (final sh in extraShelves) {
      addShelf(sh);
    }

    return YtmHomePage(
      chips: home.chips,
      shelves: merged.take(15).toList(),
      moodTiles: moodTiles,
      continuation: home.continuation,
    );
  }

  Future<YtmHomeShelf?> browseMore({
    required String browseId,
    String? params,
    required String title,
  }) async {
    final body = <String, dynamic>{'browseId': browseId};
    if (params != null && params.isNotEmpty) body['params'] = params;
    final data = await _post('browse', body);
    if (data != null) {
      final tabs =
          data['contents']?['singleColumnBrowseResultsRenderer']?['tabs']
              as List? ??
          [];
      if (tabs.isNotEmpty) {
        final sl =
            (tabs[0]
                    as Map?)?['tabRenderer']?['content']?['sectionListRenderer']
                as Map?;
        final sections = sl?['contents'] as List? ?? [];
        final parsed = _parseHomeSections(sections);
        if (parsed.isNotEmpty) {
          final songs = <Track>[];
          final videos = <Track>[];
          final albums = <YtmAlbum>[];
          final artists = <YtmArtist>[];
          final playlists = <YtmPlaylistRef>[];
          for (final sh in parsed) {
            songs.addAll(sh.songs);
            videos.addAll(sh.videos);
            albums.addAll(sh.albums);
            artists.addAll(sh.artists);
            playlists.addAll(sh.playlists);
          }
          return YtmHomeShelf(
            title: title,
            songs: songs,
            videos: videos,
            albums: albums,
            artists: artists,
            playlists: playlists,
          );
        }
      }
    }
    return null;
  }

  Future<List<YtmHomeShelf>> getHomeShelves() async {
    final page = await getHomePage();
    return page.shelves;
  }

  /// Fetches YouTube Music's real Up Next radio queue (`RDAMVM<id>`) for [videoId].
  Future<List<Track>> getRadioMix(String videoId, {int limit = 35}) async {
    final cleanId = videoId.replaceFirst('yt:', '');
    if (cleanId.isEmpty || cleanId.startsWith('saavn:')) return const [];

    final data = await _post('next', {
      'videoId': cleanId,
      'playlistId': 'RDAMVM$cleanId',
      'isAudioOnly': true,
    });
    if (data == null) return const [];

    final tabs =
        data['contents']?['singleColumnMusicWatchNextResultsRenderer']?['tabbedRenderer']?['watchNextTabbedResultsRenderer']?['tabs']
            as List?;
    if (tabs == null || tabs.isEmpty) return const [];

    final panelContents =
        (tabs[0]
                as Map?)?['tabRenderer']?['content']?['musicQueueRenderer']?['content']?['playlistPanelRenderer']?['contents']
            as List?;
    if (panelContents == null || panelContents.isEmpty) return const [];

    final out = <Track>[];
    final seenIds = <String>{cleanId};
    for (final node in panelContents) {
      if (node is! Map) continue;
      final Map<String, dynamic>? raw =
          node['playlistPanelVideoRenderer'] is Map
          ? Map<String, dynamic>.from(node['playlistPanelVideoRenderer'] as Map)
          : (node['playlistPanelVideoWrapperRenderer']?['primaryRenderer']?['playlistPanelVideoRenderer']
                    is Map
                ? Map<String, dynamic>.from(
                    node['playlistPanelVideoWrapperRenderer']['primaryRenderer']['playlistPanelVideoRenderer']
                        as Map,
                  )
                : null);
      if (raw == null) continue;

      final vid = raw['videoId'] as String? ?? '';
      if (vid.isEmpty || seenIds.contains(vid)) continue;
      final title = _runsText(raw['title']).trim();
      if (title.isEmpty) continue;

      String artist = '';
      String? artistId;
      String? album;
      String? albumId;

      final longRuns = (raw['longBylineText'] as Map?)?['runs'] as List? ?? [];
      final artistParts = <String>[];
      bool pastArtistSection = false;
      for (final run in longRuns) {
        if (run is! Map) continue;
        final txt = (run['text'] as String? ?? '').trim();
        if (txt.isEmpty) continue;
        if (txt == '•') {
          pastArtistSection = true;
          continue;
        }
        final browseId =
            run['navigationEndpoint']?['browseEndpoint']?['browseId']
                as String?;
        if (browseId != null && browseId.startsWith('UC')) {
          artistId ??= browseId;
          artistParts.add(txt);
        } else if (browseId != null && browseId.startsWith('MPRE')) {
          albumId ??= browseId;
          album ??= txt;
        } else if (!pastArtistSection && txt != '&' && txt != ',') {
          artistParts.add(txt);
        }
      }
      if (artistParts.isNotEmpty) {
        artist = artistParts.join(', ');
      } else {
        artist = _runsText(raw['shortBylineText']).trim();
      }
      if (artist.isEmpty) artist = 'Unknown Artist';

      final dur = _parseDuration(_runsText(raw['lengthText']));
      final thumb = _extractThumb(raw);

      seenIds.add(vid);
      out.add(
        Track(
          id: vid,
          title: title,
          artist: artist,
          artistId: artistId,
          durationSec: dur > 0 ? dur : 180,
          thumb: thumb.isNotEmpty
              ? thumb
              : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg',
          album: album,
          albumId: albumId,
        ),
      );
      if (out.length >= limit) break;
    }
    return out;
  }

  static final RegExp _searchModRe = RegExp(
    r'\b(?:slowed|reverb|nightcore|sped\s*up|instrumental|karaoke|bgm|piano|violin|flute|cover|8d|lofi|lo-fi|hardtekk|phonk|parody|lullaby|music\s*box|guide\s*melody|off\s*vocal|original\s*music|originally\s+performed|8-?bit|16-?bit|emulation)\b',
    caseSensitive: false,
  );
  static final RegExp _searchLongMixRe = RegExp(
    r'\b(?:mix|jukebox|nonstop|non-stop|collection|playlist|mashup|medley|\d+\s*hours?)\b',
    caseSensitive: false,
  );
  static final RegExp _searchKnockoffRe = RegExp(
    r'(?:\+\d+\s*key|-\d+\s*key|原曲歌手|zzang\s*karaoke|piano\s*guys|chilled\s*pig|yeah\s*bert|rock\s*a\s*bye|arcade\s*player|8d\s*labs|\b(?:quintet|quartet|ensemble|philharmonic|symphony|string\s+tribute)\b)',
    caseSensitive: false,
  );

  /// Deduplicates tracks by [Track.cleanId] and demotes unrequested karaoke,
  /// instrumental covers, nightcore/slowed knockoffs, and multi-hour nonstop mixes.
  static List<Track> rankSearchTracks(List<Track> tracks, String query) {
    if (tracks.length <= 1 || query.trim().isEmpty) return tracks;
    final q = query.trim().toLowerCase();
    final wantsMod = _searchModRe.hasMatch(q);
    final wantsMix = _searchLongMixRe.hasMatch(q);
    final qTokens = q
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2)
        .toList();

    final seen = <String>{};
    final unique = <Track>[];
    for (final t in tracks) {
      if (t.cleanId.isNotEmpty && seen.add(t.cleanId)) {
        unique.add(t);
      }
    }

    final scored = <({Track track, int idx, double score})>[];
    for (int i = 0; i < unique.length; i++) {
      final t = unique[i];
      double score = (40 - i).clamp(0, 40) * 0.9;
      final tl = t.title.toLowerCase();
      final al = t.artist.toLowerCase();
      final combined = '$tl $al';

      if (qTokens.isNotEmpty) {
        int combinedHits = 0;
        int extraArtistHits = 0;
        for (final tok in qTokens) {
          final inTitle = tl.contains(tok);
          final inArtist = al.contains(tok);
          if (inTitle || inArtist) combinedHits++;
          if (inArtist && !inTitle) extraArtistHits++;
        }
        score +=
            (combinedHits / qTokens.length) * 14.0 +
            (extraArtistHits > 2 ? 2 : extraArtistHits) * 8.0;
        if (tl.trim() == q) score += 10.0;
      }

      if (!wantsMod &&
          (_searchModRe.hasMatch(combined) ||
              _searchKnockoffRe.hasMatch(combined))) {
        score -= 42.0;
      }
      if (!wantsMix && (t.durationSec > 900 || _searchLongMixRe.hasMatch(tl))) {
        score -= 28.0;
      }
      if (t.type == 'song') score += 6.0;

      scored.add((track: t, idx: i, score: score));
    }

    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      return cmp != 0 ? cmp : a.idx.compareTo(b.idx);
    });
    return scored.map((e) => e.track).toList();
  }

  String? _extractShelfContinuation(Map? shelf) {
    if (shelf == null) return null;
    final conts = shelf['continuations'] as List?;
    if (conts != null) {
      for (final c in conts) {
        if (c is! Map) continue;
        final tok =
            (c['nextContinuationData']?['continuation'] as String?) ??
            (c['reloadContinuationData']?['continuation'] as String?);
        if (tok != null && tok.isNotEmpty) return tok;
      }
    }
    return _extractContinuationToken(shelf);
  }

  void _collectSearchItems(
    List contents,
    String filter,
    List<Track> songs,
    List<Track> videos,
    List<YtmAlbum> albums,
    List<YtmArtist> artists,
    List<YtmPlaylistRef> playlists,
  ) {
    for (final node in contents) {
      if (node is! Map || node['musicResponsiveListItemRenderer'] is! Map)
        continue;
      final item = Map<String, dynamic>.from(
        node['musicResponsiveListItemRenderer'] as Map,
      );
      if (filter == 'albums') {
        final a = _parseListItemAsAlbum(item);
        if (a != null) albums.add(a);
      } else if (filter == 'artists') {
        final a = _parseListItemAsArtist(item);
        if (a != null) artists.add(a);
      } else if (filter == 'playlists') {
        final p = _parseListItemAsPlaylist(item);
        if (p != null) playlists.add(p);
      } else if (filter == 'videos') {
        final v = _parseListItemAsTrack(item, forceType: 'video');
        if (v != null) videos.add(v);
      } else {
        final t = _parseListItemAsTrack(item);
        if (t != null) songs.add(t);
      }
    }
  }

  Future<YtmSearchResult> search(
    String query,
    String filter, {
    String? continuation,
    String? gl,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const YtmSearchResult();

    final f = filter.toLowerCase();
    final songs = <Track>[];
    final videos = <Track>[];
    final albums = <YtmAlbum>[];
    final artists = <YtmArtist>[];
    final playlists = <YtmPlaylistRef>[];
    String? nextContinuation;

    if (continuation != null && continuation.isNotEmpty) {
      final data = await _post('search', {'continuation': continuation}, gl: gl);
      if (data == null) return const YtmSearchResult();
      final contShelf =
          (data['continuationContents']?['musicShelfContinuation'] as Map?) ??
          (data['continuationContents']?['sectionListContinuation'] as Map?);
      if (contShelf != null) {
        final contents = contShelf['contents'] as List? ?? [];
        _collectSearchItems(
          contents,
          f,
          songs,
          videos,
          albums,
          artists,
          playlists,
        );
        nextContinuation = _extractShelfContinuation(contShelf);
      }
      return YtmSearchResult(
        songs: rankSearchTracks(songs, q),
        videos: rankSearchTracks(videos, q),
        albums: albums,
        artists: artists,
        playlists: playlists,
        continuation: nextContinuation,
      );
    }

    final params = _searchParams[f];
    final body = <String, dynamic>{'query': q};
    if (params != null) body['params'] = params;

    final data = await _post('search', body, gl: gl);
    if (data == null) return const YtmSearchResult();

    final tabs =
        data['contents']?['tabbedSearchResultsRenderer']?['tabs'] as List? ??
        [];
    if (tabs.isEmpty) return const YtmSearchResult();
    final sectionList =
        (tabs[0] as Map?)?['tabRenderer']?['content']?['sectionListRenderer']
            as Map?;
    final sections = sectionList?['contents'] as List? ?? [];

    for (final sec in sections) {
      if (sec is! Map) continue;

      // Also parse YouTube Music's Top Result hero card if present
      final cardShelf = sec['musicCardShelfRenderer'] as Map?;
      if (cardShelf != null) {
        final onTapVid =
            (cardShelf['onTap']?['watchEndpoint']?['videoId'] as String?) ??
            (cardShelf['title']?['runs']?[0]?['navigationEndpoint']?['watchEndpoint']?['videoId']
                as String?);
        final cardTitle = _runsText(cardShelf['title']).trim();
        final subRuns = (cardShelf['subtitle']?['runs'] as List? ?? []);
        final subParts = subRuns
            .map((r) => (r is Map ? (r['text'] as String? ?? '').trim() : ''))
            .where(
              (s) =>
                  s.isNotEmpty &&
                  s != '•' &&
                  !_kindRe.hasMatch(s) &&
                  !_metricRe.hasMatch(s),
            )
            .toList();
        int cardDur = 0;
        final artistTexts = <String>[];
        for (final p in subParts) {
          if (_timeRe.hasMatch(p)) {
            cardDur = _parseDuration(p);
          } else if (!RegExp(r'^\d{4}$').hasMatch(p)) {
            artistTexts.add(p);
          }
        }
        final cardThumb = _extractThumb(cardShelf);
        if (onTapVid != null &&
            onTapVid.isNotEmpty &&
            (f == 'songs' || f == 'videos' || f == 'all')) {
          final isVid = f == 'videos';
          final t = Track(
            id: onTapVid,
            title: cardTitle.isNotEmpty ? cardTitle : q,
            artist: artistTexts.isNotEmpty ? artistTexts.first : 'Unknown',
            durationSec: cardDur > 0 ? cardDur : 180,
            thumb: cardThumb.isNotEmpty
                ? cardThumb
                : 'https://i.ytimg.com/vi/$onTapVid/hqdefault.jpg',
            type: isVid ? 'video' : 'song',
          );
          if (isVid) {
            videos.add(t);
          } else {
            songs.add(t);
          }
        }
        _collectSearchItems(
          cardShelf['contents'] as List? ?? [],
          f,
          songs,
          videos,
          albums,
          artists,
          playlists,
        );
      }

      final shelf = sec['musicShelfRenderer'] as Map?;
      if (shelf == null) continue;
      _collectSearchItems(
        shelf['contents'] as List? ?? [],
        f,
        songs,
        videos,
        albums,
        artists,
        playlists,
      );
      nextContinuation ??= _extractShelfContinuation(shelf);
    }
    nextContinuation ??= _extractContinuationToken(sectionList);

    int activeCount() => switch (f) {
      'videos' => videos.length,
      'albums' => albums.length,
      'artists' => artists.length,
      'playlists' => playlists.length,
      _ => songs.length,
    };

    // Pull a second page automatically so initial search surpasses 30 results right away
    if (nextContinuation != null &&
        nextContinuation.isNotEmpty &&
        activeCount() <= 30) {
      try {
        final contData = await _post('search', {
          'continuation': nextContinuation,
        });
        final contShelf =
            (contData?['continuationContents']?['musicShelfContinuation']
                as Map?) ??
            (contData?['continuationContents']?['sectionListContinuation']
                as Map?);
        if (contShelf != null) {
          _collectSearchItems(
            contShelf['contents'] as List? ?? [],
            f,
            songs,
            videos,
            albums,
            artists,
            playlists,
          );
          nextContinuation = _extractShelfContinuation(contShelf);
        } else {
          nextContinuation = null;
        }
      } catch (_) {}
    }

    return YtmSearchResult(
      songs: rankSearchTracks(songs, q),
      videos: rankSearchTracks(videos, q),
      albums: albums,
      artists: artists,
      playlists: playlists,
      continuation: nextContinuation,
    );
  }

  Future<YtmAlbum?> getAlbum(String id) async {
    if (id.isEmpty) return null;
    if (_albumCache.containsKey(id)) return _albumCache[id];
    final data = await _post('browse', {'browseId': id});
    if (data == null) return null;

    final twoCol = data['contents']?['twoColumnBrowseResultsRenderer'] as Map?;
    final header =
        twoCol?['tabs']?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents']?[0]?['musicResponsiveHeaderRenderer']
            as Map?;
    final title = _runsText(header?['title']);
    final sub = _runsText(header?['subtitle']);
    final thumb = _extractThumb(header);
    final parts = sub
        .split('•')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && !_kindRe.hasMatch(s))
        .toList();
    final yearMatch = RegExp(r'\d{4}').firstMatch(sub);
    final albumArtist = _runsText(header?['straplineTextOne']);

    final tracksShelf =
        twoCol?['secondaryContents']?['sectionListRenderer']?['contents']?[0]?['musicShelfRenderer']?['contents']
            as List? ??
        [];
    final tracks = <Track>[];
    for (final node in tracksShelf) {
      if (node is! Map || node['musicResponsiveListItemRenderer'] is! Map)
        continue;
      final t = _parseListItemAsTrack(
        Map<String, dynamic>.from(
          node['musicResponsiveListItemRenderer'] as Map,
        ),
      );
      if (t != null) {
        tracks.add(
          t.copyWith(
            thumb:
                t.thumb.isEmpty ||
                    t.thumb.contains('hqdefault') && thumb.isNotEmpty
                ? (thumb.isNotEmpty ? thumb : t.thumb)
                : t.thumb,
            album: t.album ?? (title.isNotEmpty ? title : 'Album'),
            albumId: t.albumId ?? id,
            artist: (t.artist == 'Unknown' && albumArtist.isNotEmpty)
                ? albumArtist
                : t.artist,
          ),
        );
      }
    }

    final result = YtmAlbum(
      id: id,
      title: title.isNotEmpty ? title : 'Album',
      artist: albumArtist.isNotEmpty
          ? albumArtist
          : (parts.isNotEmpty ? parts.first : ''),
      year: yearMatch?.group(0) ?? '',
      thumb: thumb,
      tracks: tracks,
    );
    _albumCache[id] = result;
    return result;
  }

  Future<YtmPlaylistRef?> getPlaylist(String id) async {
    if (id.isEmpty) return null;
    final browseId = id.startsWith('VL') || id.startsWith('PL')
        ? (id.startsWith('PL') ? 'VL$id' : id)
        : id;
    final data = await _post('browse', {'browseId': browseId});
    if (data == null) return null;

    final twoCol = data['contents']?['twoColumnBrowseResultsRenderer'] as Map?;
    final header =
        twoCol?['tabs']?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents']?[0]?['musicResponsiveHeaderRenderer']
            as Map?;
    final title = _runsText(header?['title']);
    final sub = _runsText(header?['subtitle']);
    final owner = _runsText(header?['straplineTextOne']);
    final thumb = _extractThumb(header);

    final secList =
        twoCol?['secondaryContents']?['sectionListRenderer']?['contents']
            as List? ??
        [];
    final plShelf = secList.isNotEmpty
        ? ((secList[0] as Map?)?['musicPlaylistShelfRenderer']?['contents'] ??
                      (secList[0] as Map?)?['musicShelfRenderer']?['contents'])
                  as List? ??
              []
        : [];
    final tracks = <Track>[];
    for (final node in plShelf) {
      if (node is! Map || node['musicResponsiveListItemRenderer'] is! Map)
        continue;
      final t = _parseListItemAsTrack(
        Map<String, dynamic>.from(
          node['musicResponsiveListItemRenderer'] as Map,
        ),
      );
      if (t != null) tracks.add(t);
    }

    return YtmPlaylistRef(
      id: id,
      title: title.isNotEmpty ? title : 'Playlist',
      owner: owner.isNotEmpty ? owner : sub,
      thumb: thumb,
      tracks: tracks,
    );
  }

  Future<YtmArtist?> getArtist(String id) async {
    if (id.isEmpty) return null;
    if (_artistCache.containsKey(id)) return _artistCache[id];
    final data = await _post('browse', {'browseId': id});
    if (data == null) return null;

    final header =
        data['header']?['musicImmersiveHeaderRenderer'] as Map? ??
        data['header']?['musicVisualHeaderRenderer'] as Map?;
    final name = _runsText(header?['title']);
    final thumb = _extractThumb(header);

    final tabs =
        data['contents']?['singleColumnBrowseResultsRenderer']?['tabs']
            as List? ??
        [];
    final sections = tabs.isNotEmpty
        ? ((tabs[0] as Map?)?['tabRenderer']?['content']?['sectionListRenderer']?['contents']
                  as List? ??
              [])
        : [];

    final songs = <Track>[];
    final albums = <YtmAlbum>[];
    final singles = <YtmAlbum>[];
    final videos = <Track>[];
    final playlists = <YtmPlaylistRef>[];

    for (final sec in sections) {
      if (sec is! Map) continue;
      final shelf = sec['musicShelfRenderer'] as Map?;
      final carousel = sec['musicCarouselShelfRenderer'] as Map?;
      final shelfTitle = carousel != null
          ? _runsText(
              carousel['header']?['musicCarouselShelfBasicHeaderRenderer']?['title'],
            ).toLowerCase()
          : _runsText(shelf?['title']).toLowerCase();
      final contents = (carousel ?? shelf)?['contents'] as List? ?? [];

      for (final node in contents) {
        if (node is! Map) continue;
        if (node['musicResponsiveListItemRenderer'] is Map) {
          final t = _parseListItemAsTrack(
            Map<String, dynamic>.from(
              node['musicResponsiveListItemRenderer'] as Map,
            ),
          );
          if (t != null) songs.add(t);
        } else if (node['musicTwoRowItemRenderer'] is Map) {
          final parsed = _parseTwoRowItem(
            Map<String, dynamic>.from(node['musicTwoRowItemRenderer'] as Map),
          );
          if (parsed is YtmAlbum) {
            if (shelfTitle.contains('single')) {
              singles.add(parsed);
            } else {
              albums.add(parsed);
            }
          } else if (parsed is YtmPlaylistRef) {
            playlists.add(parsed);
          } else if (parsed is Track) {
            videos.add(parsed);
          }
        }
      }
    }

    final result = YtmArtist(
      id: id,
      name: name.isNotEmpty ? name : 'Artist',
      thumb: thumb,
      songs: songs.take(10).toList(),
      albums: albums.take(12).toList(),
      singles: singles.take(12).toList(),
      videos: videos.take(12).toList(),
      playlists: playlists.take(6).toList(),
    );
    _artistCache[id] = result;
    return result;
  }

  Future<String?> resolveArtistThumb(
    String artistName, {
    String? artistId,
  }) async {
    final key = (artistId ?? artistName).trim().toLowerCase();
    if (key.isEmpty) return null;
    if (_artistThumbCache.containsKey(key)) return _artistThumbCache[key];

    if (artistId != null && artistId.startsWith('UC')) {
      final a = await getArtist(artistId);
      if (a != null && a.thumb.isNotEmpty) {
        _artistThumbCache[key] = a.thumb;
        return a.thumb;
      }
    }
    if (artistName.isNotEmpty) {
      final res = await search(artistName, 'artists');
      if (res.artists.isNotEmpty && res.artists.first.thumb.isNotEmpty) {
        _artistThumbCache[key] = res.artists.first.thumb;
        return res.artists.first.thumb;
      }
    }
    return null;
  }
}
