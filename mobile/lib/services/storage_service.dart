import 'dart:convert';
import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track.dart';
import '../models/playlist.dart';
import '../models/ytm_models.dart';
import 'dynamic_lyrics_config.dart';
import 'region_service.dart';

class PlaybackSession {
  final Track track;
  final List<Track> queue;
  final int currentIndex;
  final String contextTitle;
  final int positionMs;
  final int durationMs;
  final int savedAtMs;

  const PlaybackSession({
    required this.track,
    required this.queue,
    required this.currentIndex,
    required this.contextTitle,
    required this.positionMs,
    this.durationMs = 0,
    this.savedAtMs = 0,
  });

  Map<String, dynamic> toJson() {
    final start = math.max(0, currentIndex - 10);
    final end = math.min(queue.length, start + 40);
    final bounded = queue.isEmpty ? <Track>[track] : queue.sublist(start, end);
    final boundedIdx = bounded.indexWhere((t) => t.id == track.id);
    return {
      'track': track.toJson(),
      'queue': bounded.map((t) => t.toJson()).toList(),
      'currentIndex': boundedIdx >= 0 ? boundedIdx : 0,
      'contextTitle': contextTitle,
      'positionMs': positionMs < 0 ? 0 : positionMs,
      'durationMs': durationMs < 0 ? 0 : durationMs,
      'savedAtMs': savedAtMs > 0 ? savedAtMs : DateTime.now().millisecondsSinceEpoch,
    };
  }

  static PlaybackSession? fromJson(Map<String, dynamic> json) {
    final trackRaw = json['track'];
    if (trackRaw is! Map) return null;
    final track = Track.fromJson(Map<String, dynamic>.from(trackRaw));
    if (track.id.isEmpty) return null;

    final queueList = (json['queue'] as List? ?? [])
        .whereType<Map>()
        .map((m) => Track.fromJson(Map<String, dynamic>.from(m)))
        .where((t) => t.id.isNotEmpty)
        .toList();
    if (queueList.isEmpty) queueList.add(track);

    final rawIdx = (json['currentIndex'] as num?)?.toInt() ?? 0;
    final idx = rawIdx.clamp(0, queueList.length - 1);
    final rawPos = (json['positionMs'] as num?)?.toInt() ?? 0;
    final rawDur = (json['durationMs'] as num?)?.toInt() ?? 0;
    final durMs = rawDur > 0 ? rawDur : track.durationSec * 1000;
    final clampedPos = (durMs > 2000 && rawPos >= durMs - 2000)
        ? 0
        : (rawPos < 0 ? 0 : rawPos);

    return PlaybackSession(
      track: track,
      queue: queueList,
      currentIndex: idx,
      contextTitle: (json['contextTitle'] as String?)?.trim().isNotEmpty == true
          ? json['contextTitle'] as String
          : 'Queue',
      positionMs: clampedPos,
      durationMs: durMs,
      savedAtMs: (json['savedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class StorageService {
  static final StorageService _instance = StorageService._internal();
  factory StorageService() => _instance;
  StorageService._internal();

  SharedPreferences? _prefs;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  SharedPreferences get prefs {
    if (_prefs == null) {
      throw StateError('StorageService not initialized. Call init() first.');
    }
    return _prefs!;
  }

  // ---------------- Favorites ----------------
  List<Track> getFavorites() {
    final list = prefs.getStringList('mymusic_favorites') ?? [];
    return list
        .map((str) {
          try {
            return Track.fromJson(jsonDecode(str) as Map<String, dynamic>);
          } catch (_) {
            return null;
          }
        })
        .whereType<Track>()
        .toList();
  }

  Future<void> saveFavorites(List<Track> tracks) async {
    final list = tracks.map((t) => jsonEncode(t.toJson())).toList();
    await prefs.setStringList('mymusic_favorites', list);
  }

  bool isFavorite(String trackId) => getFavorites().any((t) => t.id == trackId);

  Future<bool> toggleFavorite(Track track) async {
    final list = getFavorites();
    final index = list.indexWhere((t) => t.id == track.id);
    bool isNowFav;
    if (index >= 0) {
      list.removeAt(index);
      isNowFav = false;
    } else {
      list.insert(0, track);
      isNowFav = true;
    }
    await saveFavorites(list);
    return isNowFav;
  }

  // ---------------- Recents ----------------
  List<Track> getRecents() {
    final list = prefs.getStringList('mymusic_recent') ?? [];
    return list
        .map((str) {
          try {
            return Track.fromJson(jsonDecode(str) as Map<String, dynamic>);
          } catch (_) {
            return null;
          }
        })
        .whereType<Track>()
        .toList();
  }

  Future<void> addRecent(Track track) async {
    final list = getRecents();
    list.removeWhere((t) => t.id == track.id);
    list.insert(0, track);
    if (list.length > 80) list.removeRange(80, list.length);
    await prefs.setStringList(
      'mymusic_recent',
      list.map((t) => jsonEncode(t.toJson())).toList(),
    );
  }

  Future<void> clearRecents() async {
    await prefs.remove('mymusic_recent');
  }

  // ---------------- Playlists ----------------
  List<Playlist> getPlaylists() {
    final list = prefs.getStringList('mymusic_playlists') ?? [];
    return list
        .map((str) {
          try {
            return Playlist.fromJson(jsonDecode(str) as Map<String, dynamic>);
          } catch (_) {
            return null;
          }
        })
        .whereType<Playlist>()
        .toList();
  }

  Future<void> savePlaylists(List<Playlist> playlists) async {
    final list = playlists.map((p) => jsonEncode(p.toJson())).toList();
    await prefs.setStringList('mymusic_playlists', list);
  }

  Future<Playlist> createPlaylist(String name) async {
    final list = getPlaylists();
    final newPl = Playlist(
      id: 'pl_${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim().isEmpty ? 'My Playlist' : name.trim(),
      tracks: [],
      createdAt: DateTime.now(),
    );
    list.insert(0, newPl);
    await savePlaylists(list);
    return newPl;
  }

  Future<void> renamePlaylist(String id, String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty) return;
    final list = getPlaylists();
    final idx = list.indexWhere((p) => p.id == id);
    if (idx != -1) {
      final old = list[idx];
      list[idx] = Playlist(
        id: old.id,
        name: clean,
        tracks: old.tracks,
        createdAt: old.createdAt,
      );
      await savePlaylists(list);
    }
  }

  Future<void> deletePlaylist(String id) async {
    final list = getPlaylists();
    list.removeWhere((p) => p.id == id);
    await savePlaylists(list);
  }

  Future<void> addTrackToPlaylist(String playlistId, Track track) async {
    final list = getPlaylists();
    final idx = list.indexWhere((p) => p.id == playlistId);
    if (idx != -1) {
      final pl = list[idx];
      if (!pl.tracks.any((t) => t.id == track.id)) {
        pl.tracks.add(track);
        await savePlaylists(list);
      }
    }
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    final list = getPlaylists();
    final idx = list.indexWhere((p) => p.id == playlistId);
    if (idx != -1) {
      list[idx].tracks.removeWhere((t) => t.id == trackId);
      await savePlaylists(list);
    }
  }

  // ---------------- Downloads / Offline ----------------
  List<Track> getDownloaded() {
    final list = prefs.getStringList('mymusic_downloaded') ?? [];
    return list
        .map((str) {
          try {
            return Track.fromJson(jsonDecode(str) as Map<String, dynamic>);
          } catch (_) {
            return null;
          }
        })
        .whereType<Track>()
        .toList();
  }

  Future<void> saveDownloaded(List<Track> tracks) async {
    final list = tracks.map((t) => jsonEncode(t.toJson())).toList();
    await prefs.setStringList('mymusic_downloaded', list);
  }

  bool isDownloaded(String trackId) => getDownloaded().any((t) => t.id == trackId);

  String? getDownloadedPath(String trackId) {
    final match = getDownloaded().where((t) => t.id == trackId);
    if (match.isNotEmpty) return match.first.localPath;
    return null;
  }

  Future<void> addDownloaded(Track track) async {
    final list = getDownloaded();
    list.removeWhere((t) => t.id == track.id);
    list.insert(0, track);
    await saveDownloaded(list);
    await addCloudSavedTrack(track);
  }

  List<Track> getCloudSavedTracks() {
    final raw = getSettingsMap()['cloudSavedTracks'];
    if (raw is! List) return const [];
    final seen = <String>{};
    final out = <Track>[];
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        final t = Track.fromJson(Map<String, dynamic>.from(item));
        if (t.id.isNotEmpty && seen.add(t.id)) {
          out.add(t);
        }
      } catch (_) {}
    }
    return out;
  }

  Future<void> saveCloudSavedTracks(List<Track> tracks) async {
    final seen = <String>{};
    final cleaned = <Map<String, dynamic>>[];
    for (final t in tracks) {
      if (t.id.isEmpty || !seen.add(t.id)) continue;
      final json = Track(
        id: t.id,
        title: t.title,
        artist: t.artist,
        album: t.album,
        thumb: t.thumb,
        durationSec: t.durationSec,
        artistId: t.artistId,
      ).toJson();
      json['savedAt'] = DateTime.now().millisecondsSinceEpoch;
      cleaned.add(json);
      if (cleaned.length >= 250) break;
    }
    await patchSettings({'cloudSavedTracks': cleaned});
  }

  Future<void> addCloudSavedTrack(Track track) async {
    if (track.id.isEmpty) return;
    final current = getCloudSavedTracks().where((t) => t.id != track.id).toList();
    current.insert(0, track);
    await saveCloudSavedTracks(current);
  }

  Future<void> removeDownloaded(String trackId) async {
    final list = getDownloaded();
    list.removeWhere((t) => t.id == trackId);
    await saveDownloaded(list);
  }

  // ---------------- Play Stats ----------------
  Map<String, dynamic> getPlayStats() {
    final raw = prefs.getString('mymusic_play_stats');
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          return {
            'totalPlays': decoded['totalPlays'] ?? 0,
            'totalSeconds': decoded['totalSeconds'] ?? 0,
            'tracks': Map<String, dynamic>.from(decoded['tracks'] as Map? ?? {}),
            'artists': Map<String, dynamic>.from(decoded['artists'] as Map? ?? {}),
          };
        }
      } catch (_) {}
    }
    return {
      'totalPlays': 0,
      'totalSeconds': 0,
      'tracks': <String, dynamic>{},
      'artists': <String, dynamic>{},
    };
  }

  Future<void> savePlayStats(Map<String, dynamic> stats) async {
    await prefs.setString('mymusic_play_stats', jsonEncode(stats));
  }

  Future<void> recordListening(Track t, {int seconds = 30}) async {
    if (t.id.isEmpty) return;
    final stats = getPlayStats();
    stats['totalPlays'] = ((stats['totalPlays'] as num?)?.toInt() ?? 0) + 1;
    stats['totalSeconds'] = ((stats['totalSeconds'] as num?)?.toInt() ?? 0) + seconds;

    final tracks = Map<String, dynamic>.from(stats['tracks'] as Map? ?? {});
    final existingTrack = tracks[t.id] is Map
        ? Map<String, dynamic>.from(tracks[t.id] as Map)
        : <String, dynamic>{
            'id': t.id,
            'title': t.title,
            'artist': t.artist,
            if (t.artistId != null) 'artistId': t.artistId,
            'thumb': t.thumb,
            'duration': t.durationSec,
            'plays': 0,
          };
    existingTrack['plays'] = ((existingTrack['plays'] as num?)?.toInt() ?? 0) + 1;
    if (t.artistId != null && existingTrack['artistId'] == null) {
      existingTrack['artistId'] = t.artistId;
    }
    tracks[t.id] = existingTrack;
    stats['tracks'] = tracks;

    if (t.artist.isNotEmpty) {
      final artists = Map<String, dynamic>.from(stats['artists'] as Map? ?? {});
      final existingArtist = artists[t.artist] is Map
          ? Map<String, dynamic>.from(artists[t.artist] as Map)
          : <String, dynamic>{
              'name': t.artist,
              'plays': 0,
              'seconds': 0,
              if (t.artistId != null) 'id': t.artistId,
            };
      existingArtist['plays'] = ((existingArtist['plays'] as num?)?.toInt() ?? 0) + 1;
      existingArtist['seconds'] =
          ((existingArtist['seconds'] as num?)?.toInt() ?? 0) + seconds;
      if (t.artistId != null && existingArtist['id'] == null) {
        existingArtist['id'] = t.artistId;
      }
      artists[t.artist] = existingArtist;
      stats['artists'] = artists;
    }

    await savePlayStats(stats);
  }

  // ---------------- Lyrics Offsets ----------------
  Map<String, int> getLyricsOffsets() {
    final raw = prefs.getString('mymusic_lyrics_offsets');
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        return decoded.map((k, v) => MapEntry(k, (v as num).toInt()));
      } catch (_) {}
    }
    return {};
  }

  Future<void> saveLyricsOffsets(Map<String, int> offsets) async {
    await prefs.setString('mymusic_lyrics_offsets', jsonEncode(offsets));
  }

  int getLyricOffsetMs(String trackId) => getLyricsOffsets()[trackId] ?? 0;

  Future<void> setLyricOffsetMs(String trackId, int offsetMs) async {
    final map = getLyricsOffsets();
    if (offsetMs == 0) {
      map.remove(trackId);
    } else {
      map[trackId] = offsetMs;
    }
    await saveLyricsOffsets(map);
  }

  // ---------------- Desktop-Parity Settings ----------------
  Map<String, dynamic> getSettingsMap() {
    final raw = prefs.getString('mymusic_settings_map');
    Map<String, dynamic> map = {};
    if (raw != null && raw.isNotEmpty) {
      try {
        map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {}
    }
    return {
      'volume': (map['volume'] as num?)?.toDouble() ?? 1.0,
      'repeat': map['repeat'] as String? ?? 'off',
      'shuffle': map['shuffle'] as bool? ?? false,
      'viz': map['viz'] as String? ?? 'liquid',
      'fsViz': map['fsViz'] as String? ?? 'stardust',
      'radio': map['radio'] as bool? ?? true,
      'speed': (map['speed'] as num?)?.toDouble() ??
          (prefs.getDouble('setting_speed') ?? 1.0),
      'pitchLock': map['pitchLock'] as bool? ?? true,
      'eq': (map['eq'] as List?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
      'eqPreset': map['eqPreset'] as String? ?? 'flat',
      'wallpaper': map['wallpaper'] as String? ?? '',
      'wallpaperDim': (map['wallpaperDim'] as num?)?.toDouble() ?? 60.0,
      'accentHue': map['accentHue'] ?? 'auto',
      'ambientColors': map['ambientColors'] as bool? ?? true,
      'automix': map['automix'] as bool? ?? true,
      'automixMode': map['automixMode'] as String? ?? 'smart',
      'automixDuration': map['automixDuration'] ?? 'auto',
      'crossfadeDuration': (map['crossfadeDuration'] as num?)?.toInt() ?? 6,
      'lyricsStyle': DynamicLyricsConfig.allValidLyricStyles.contains(map['lyricsStyle'])
          ? map['lyricsStyle'] as String
          : 'random',
      'dynamicLyricsConfig': DynamicLyricsConfig.fromJson(map['dynamicLyricsConfig']).toJson(),
      'notifLyrics': map['notifLyrics'] as bool? ?? true,
      'notifViz': map['notifViz'] as String? ?? 'random',
      'dj8DMode': map['dj8DMode'] as String? ?? 'off',
      'audioQuality': map['audioQuality'] as String? ?? 'auto',
      'preCacheCount': (map['preCacheCount'] as num?)?.toInt() ?? 5,
      'djStereoWidth': (map['djStereoWidth'] as num?)?.toDouble() ?? 1.0,
      'djFilter': (map['djFilter'] as num?)?.toDouble() ?? 0.0,
      'djBassPunch': map['djBassPunch'] as bool? ?? false,
      'djReverbPreset': map['djReverbPreset'] as String? ?? 'off',
      'lowResourceMode': map['lowResourceMode'] as bool? ??
          (prefs.getBool('setting_low_resource') ?? false),
      'legacyMode': map['legacyMode'] as bool? ?? false,
      'discordPresence': map['discordPresence'] as bool? ?? true,
      'discordAppId': DynamicLyricsConfig.sanitizeDiscordAppId(map['discordAppId']),
      'discordShowTimestamps': map['discordShowTimestamps'] as bool? ?? true,
      'discordShowWhenPaused': map['discordShowWhenPaused'] as bool? ?? false,
      'discordShowButtons': map['discordShowButtons'] as bool? ?? true,
      'autoUpdate': map['autoUpdate'] as bool? ?? true,
      'contentRegion': RegionService.normalizeSetting(map['contentRegion']),
      'updateDeferredVersion': map['updateDeferredVersion'] as String? ?? '',
      'outputDeviceName':
          map['outputDeviceName'] as String? ?? 'Default output · Auto-route',
      'cloudSavedTracks': (map['cloudSavedTracks'] is List)
          ? List<dynamic>.from(map['cloudSavedTracks'] as List)
          : <dynamic>[],
      'speedDialPins': (map['speedDialPins'] is List)
          ? List<dynamic>.from(map['speedDialPins'] as List)
          : <dynamic>[],
      'homeHiddenIds': (map['homeHiddenIds'] is List)
          ? (map['homeHiddenIds'] as List).map((e) => e.toString()).toList()
          : <String>[],
      'homeShelfPrefs': (map['homeShelfPrefs'] is Map)
          ? <String, dynamic>{
              'order': ((map['homeShelfPrefs'] as Map)['order'] is List)
                  ? ((map['homeShelfPrefs'] as Map)['order'] as List)
                      .map((e) => e.toString())
                      .toList()
                  : <String>[],
              'hidden': ((map['homeShelfPrefs'] as Map)['hidden'] is List)
                  ? ((map['homeShelfPrefs'] as Map)['hidden'] as List)
                      .map((e) => e.toString())
                      .toList()
                  : <String>[],
            }
          : <String, dynamic>{'order': <String>[], 'hidden': <String>[]},
    };
  }

  Future<void> patchSettings(Map<String, dynamic> patch) async {
    final cur = getSettingsMap();
    final safePatch = Map<String, dynamic>.from(patch);
    if (safePatch.containsKey('legacyMode')) {
      safePatch['legacyMode'] = safePatch['legacyMode'] == true;
    }
    if (safePatch.containsKey('contentRegion')) {
      safePatch['contentRegion'] = RegionService.normalizeSetting(safePatch['contentRegion']);
    }
    if (safePatch.containsKey('lyricsStyle')) {
      final st = safePatch['lyricsStyle']?.toString() ?? '';
      if (!DynamicLyricsConfig.allValidLyricStyles.contains(st)) {
        safePatch.remove('lyricsStyle');
      }
    }
    if (safePatch.containsKey('dynamicLyricsConfig')) {
      safePatch['dynamicLyricsConfig'] =
          DynamicLyricsConfig.fromJson(safePatch['dynamicLyricsConfig']).toJson();
    }
    if (safePatch['cloudSavedTracks'] is List) {
      final seen = <String>{};
      final normSaved = <Map<String, dynamic>>[];
      for (final item in (safePatch['cloudSavedTracks'] as List)) {
        if (item is! Map) continue;
        final id = (item['id'] ?? '').toString().trim();
        if (id.isEmpty || !seen.add(id)) continue;
        normSaved.add(Map<String, dynamic>.from(item));
        if (normSaved.length >= 250) break;
      }
      safePatch['cloudSavedTracks'] = normSaved;
    }
    if (safePatch.containsKey('discordAppId')) {
      final rawId = (safePatch['discordAppId'] ?? '').toString().replaceAll(RegExp(r'\s+'), '');
      if (rawId.isEmpty) {
        safePatch['discordAppId'] = '';
      } else {
        final clean = DynamicLyricsConfig.sanitizeDiscordAppId(rawId);
        if (clean.isEmpty) {
          safePatch.remove('discordAppId');
        } else {
          safePatch['discordAppId'] = clean;
        }
      }
    }
    if (safePatch['speedDialPins'] is List) {
      final seenPins = <String>{};
      final normPins = <Map<String, dynamic>>[];
      for (final item in (safePatch['speedDialPins'] as List)) {
        if (item is! Map) continue;
        final id = (item['id'] ?? '').toString().trim();
        if (id.isEmpty || !seenPins.add(id)) continue;
        normPins.add(Map<String, dynamic>.from(item));
        if (normPins.length >= 30) break;
      }
      safePatch['speedDialPins'] = normPins;
    }
    if (safePatch['homeHiddenIds'] is List) {
      safePatch['homeHiddenIds'] = (safePatch['homeHiddenIds'] as List)
          .map((e) => e.toString())
          .where((s) => s.isNotEmpty)
          .toSet()
          .take(200)
          .toList();
    }
    if (safePatch['homeShelfPrefs'] is Map) {
      final p = safePatch['homeShelfPrefs'] as Map;
      safePatch['homeShelfPrefs'] = {
        'order': (p['order'] is List)
            ? (p['order'] as List).map((e) => e.toString()).where((s) => s.isNotEmpty).take(60).toList()
            : <String>[],
        'hidden': (p['hidden'] is List)
            ? (p['hidden'] as List).map((e) => e.toString()).where((s) => s.isNotEmpty).take(60).toList()
            : <String>[],
      };
    }
    cur.addAll(safePatch);
    await prefs.setString('mymusic_settings_map', jsonEncode(cur));
    if (safePatch.containsKey('lowResourceMode')) {
      await prefs.setBool(
        'setting_low_resource',
        safePatch['lowResourceMode'] == true,
      );
    }
    if (safePatch.containsKey('speed')) {
      await prefs.setDouble(
        'setting_speed',
        (safePatch['speed'] as num?)?.toDouble() ?? 1.0,
      );
    }
  }

  bool get lowResourceMode => getSettingsMap()['lowResourceMode'] == true;
  Future<void> setLowResourceMode(bool value) =>
      patchSettings({'lowResourceMode': value});

  double get playbackSpeed => (getSettingsMap()['speed'] as num).toDouble();
  Future<void> setPlaybackSpeed(double value) =>
      patchSettings({'speed': value});

  // ---------------- Sync Export / Import ----------------
  Map<String, dynamic> exportAllForSync() {
    final s = getSettingsMap();
    // Normalize wallpaperDim to desktop store schema (0..0.95) on push if stored 0..90
    final rawDim = (s['wallpaperDim'] as num?)?.toDouble() ?? 60.0;
    final normDim = rawDim > 1.0 ? (rawDim / 100.0).clamp(0.0, 0.95) : rawDim;
    s['wallpaperDim'] = normDim;

    return {
      'favorites': getFavorites().map((t) => t.toJson()).toList(),
      'playlists': getPlaylists().map((p) => p.toJson()).toList(),
      'settings': s,
      'playStats': getPlayStats(),
      'lyricsOffsets': getLyricsOffsets(),
    };
  }

  Future<void> applySyncedData(Map<String, dynamic> merged) async {
    if (merged['favorites'] is List) {
      final favs = (merged['favorites'] as List)
          .whereType<Map>()
          .map((m) => Track.fromJson(Map<String, dynamic>.from(m)))
          .where((t) => t.id.isNotEmpty)
          .toList();
      await saveFavorites(favs);
    }
    if (merged['playlists'] is List) {
      final pls = (merged['playlists'] as List)
          .whereType<Map>()
          .map((m) => Playlist.fromJson(Map<String, dynamic>.from(m)))
          .where((p) => p.id.isNotEmpty)
          .toList();
      await savePlaylists(pls);
    }
    if (merged['settings'] is Map) {
      final s = Map<String, dynamic>.from(merged['settings'] as Map);
      if (s['wallpaperDim'] is num) {
        final d = (s['wallpaperDim'] as num).toDouble();
        s['wallpaperDim'] = d <= 1.0 ? (d * 100.0).roundToDouble() : d;
      }
      await patchSettings(s);
    }
    if (merged['playStats'] is Map) {
      await savePlayStats(
        Map<String, dynamic>.from(merged['playStats'] as Map),
      );
    }
    if (merged['lyricsOffsets'] is Map) {
      final rawOff = Map<String, dynamic>.from(merged['lyricsOffsets'] as Map);
      await saveLyricsOffsets(
        rawOff.map((k, v) => MapEntry(k, (v as num?)?.toInt() ?? 0)),
      );
    }
  }

  // ---------------- Home Shelves Disk Cache (instant cold start) ----------------
  List<YtmHomeShelf> getCachedHomeShelves() {
    if (_prefs == null) return const [];
    final rich = getCachedRichHome();
    if (rich != null && rich.shelves.isNotEmpty) return rich.shelves;
    final raw = prefs.getString('mymusic_home_shelves_cache');
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map>()
            .map((m) => YtmHomeShelf.fromJson(Map<String, dynamic>.from(m)))
            .where((s) => !s.isEmpty && !RegionService.isBlockedHomeShelfTitle(s.title))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  YtmHomePage? getCachedRichHome() {
    if (_prefs == null) return null;
    final raw = prefs.getString('mymusic_home_rich_cache_v2');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final page = YtmHomePage.fromJson(Map<String, dynamic>.from(decoded));
        final cleanShelves = page.shelves
            .where((s) => !RegionService.isBlockedHomeShelfTitle(s.title))
            .toList();
        if (cleanShelves.isNotEmpty) {
          return YtmHomePage(
            chips: page.chips,
            shelves: cleanShelves,
            moodTiles: page.moodTiles,
            continuation: page.continuation,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveCachedRichHome(YtmHomePage page) async {
    if (_prefs == null || page.shelves.isEmpty) return;
    final cleanShelves = page.shelves
        .where((s) => !RegionService.isBlockedHomeShelfTitle(s.title))
        .toList();
    if (cleanShelves.isEmpty) return;
    final cleanPage = YtmHomePage(
      chips: page.chips,
      shelves: cleanShelves,
      moodTiles: page.moodTiles,
      continuation: page.continuation,
    );
    try {
      await prefs.setString('mymusic_home_rich_cache_v2', jsonEncode(cleanPage.toJson()));
    } catch (_) {}
  }

  Future<void> saveCachedHomeShelves(List<YtmHomeShelf> shelves) async {
    if (_prefs == null || shelves.isEmpty) return;
    final cleanShelves = shelves
        .where((s) => !RegionService.isBlockedHomeShelfTitle(s.title))
        .toList();
    if (cleanShelves.isEmpty) return;
    try {
      await prefs.setString(
        'mymusic_home_shelves_cache',
        jsonEncode(cleanShelves.map((s) => s.toJson()).toList()),
      );
    } catch (_) {}
  }

  // ---------------- Home Song Feed Disk Cache ----------------
  Map<String, List<Track>> getCachedHomeFeed() {
    if (_prefs == null) return const {};
    final raw = prefs.getString('mymusic_home_feed_cache');
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final out = <String, List<Track>>{};
        for (final entry in decoded.entries) {
          if (entry.value is List) {
            final tracks = (entry.value as List)
                .whereType<Map>()
                .map((m) => Track.fromJson(Map<String, dynamic>.from(m)))
                .where((t) => t.id.isNotEmpty)
                .toList();
            if (tracks.isNotEmpty) {
              out[entry.key.toString()] = tracks;
            }
          }
        }
        return out;
      }
    } catch (_) {}
    return const {};
  }

  Future<void> saveCachedHomeFeed(Map<String, List<Track>> feed) async {
    if (_prefs == null || feed.isEmpty) return;
    try {
      final payload = feed.map(
        (key, list) => MapEntry(key, list.map((t) => t.toJson()).toList()),
      );
      await prefs.setString('mymusic_home_feed_cache', jsonEncode(payload));
    } catch (_) {}
  }

  // ---------------- Last Playback Session (resume where user left off) ----------------
  PlaybackSession? getPlaybackSession() {
    if (_prefs == null) return null;
    final raw = prefs.getString('mymusic_last_playback');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return PlaybackSession.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return null;
  }

  Future<void> savePlaybackSession(PlaybackSession session) async {
    if (_prefs == null || session.track.id.isEmpty) return;
    try {
      await prefs.setString(
        'mymusic_last_playback',
        jsonEncode(session.toJson()),
      );
    } catch (_) {}
  }

  Future<void> clearPlaybackSession() async {
    if (_prefs == null) return;
    await prefs.remove('mymusic_last_playback');
  }
}
