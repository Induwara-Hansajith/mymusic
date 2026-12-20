import 'dart:io';
import 'package:flutter/foundation.dart';
import '../models/track.dart';
import '../models/playlist.dart';
import '../models/ytm_models.dart';
import '../services/storage_service.dart';
import '../services/auth_sync_service.dart';
import '../services/audio_player_service.dart';
import '../services/region_service.dart';
import '../services/youtube_service.dart';

class LibraryProvider extends ChangeNotifier {
  final StorageService _storage = StorageService();

  List<Track> _favorites = [];
  List<Track> _recents = [];
  List<Playlist> _playlists = [];
  List<Track> _downloaded = [];
  List<Track> _cloudSavedTracks = [];
  List<SpeedDialItem> _speedDialPins = [];
  Set<String> _homeHiddenIds = {};
  List<String> _homeShelfOrder = [];
  Set<String> _homeShelfHidden = {};
  Map<String, dynamic> _playStats = {};
  bool _lowResourceMode = false;
  String _contentFilter = 'music';
  String _contentRegion = 'auto';

  LibraryProvider() {
    load();
  }

  List<Track> get favorites => List.unmodifiable(_favorites);
  List<Track> get recents => List.unmodifiable(_recents);
  List<Track> get recentTracks => List.unmodifiable(_recents);
  List<Playlist> get playlists => List.unmodifiable(_playlists);
  List<Track> get downloaded => List.unmodifiable(_downloaded);
  List<Track> get cloudSavedTracks => List.unmodifiable(_cloudSavedTracks);
  List<SpeedDialItem> get speedDialPins => List.unmodifiable(_speedDialPins);
  Set<String> get homeHiddenIds => Set.unmodifiable(_homeHiddenIds);
  List<String> get homeShelfOrder => List.unmodifiable(_homeShelfOrder);
  Set<String> get homeShelfHidden => Set.unmodifiable(_homeShelfHidden);
  Map<String, dynamic> get playStats => _playStats;
  bool get lowResourceMode => _lowResourceMode;
  String get contentFilter => _contentFilter;
  bool get isOfflineFilter => _contentFilter == 'offline';
  String get contentRegion => _contentRegion;
  MusicRegion get resolvedRegion => RegionService.resolveRegion(_contentRegion);

  int get totalOfflineBytes {
    int sum = 0;
    for (final t in _downloaded) {
      final p = t.localPath;
      if (p != null && p.isNotEmpty) {
        try {
          final f = File(p);
          if (f.existsSync()) sum += f.lengthSync();
        } catch (_) {}
      }
    }
    return sum;
  }

  void load() {
    _favorites = _storage.getFavorites();
    _recents = _storage.getRecents();
    _playlists = _storage.getPlaylists();
    _downloaded = _storage.getDownloaded();
    _cloudSavedTracks = _storage.getCloudSavedTracks();
    _playStats = _storage.getPlayStats();
    _lowResourceMode = _storage.lowResourceMode;
    final settings = _storage.getSettingsMap();
    final cf = settings['contentFilter'];
    _contentFilter = cf == 'offline' ? 'offline' : 'music';
    _contentRegion = RegionService.normalizeSetting(settings['contentRegion']);
    YoutubeService().setRegionSetting(_contentRegion);
    _speedDialPins = (settings['speedDialPins'] as List? ?? [])
        .whereType<Map>()
        .map((m) => SpeedDialItem.fromJson(Map<String, dynamic>.from(m)))
        .where((p) => p.id.isNotEmpty)
        .toList();
    _homeHiddenIds = (settings['homeHiddenIds'] as List? ?? [])
        .map((e) => e.toString())
        .where((s) => s.isNotEmpty)
        .toSet();
    final prefsMap = settings['homeShelfPrefs'];
    if (prefsMap is Map) {
      _homeShelfOrder = (prefsMap['order'] as List? ?? [])
          .map((e) => e.toString())
          .where((s) => s.isNotEmpty)
          .toList();
      _homeShelfHidden = (prefsMap['hidden'] as List? ?? [])
          .map((e) => e.toString())
          .where((s) => s.isNotEmpty)
          .toSet();
    } else {
      _homeShelfOrder = [];
      _homeShelfHidden = {};
    }
    notifyListeners();
  }

  bool isSpeedDialPinned(String id) => _speedDialPins.any((p) => p.id == id);

  Future<bool> toggleSpeedDialPin(SpeedDialItem item) async {
    if (item.id.isEmpty) return false;
    final wasPinned = isSpeedDialPinned(item.id);
    if (wasPinned) {
      _speedDialPins = _speedDialPins.where((p) => p.id != item.id).toList();
    } else {
      _speedDialPins = [item, ..._speedDialPins.where((p) => p.id != item.id)].take(30).toList();
    }
    await _storage.patchSettings({
      'speedDialPins': _speedDialPins.map((p) => p.toJson()).toList(),
    });
    notifyListeners();
    AuthSyncService().scheduleAutoPush();
    return !wasPinned;
  }

  Future<void> hideFromHome(String id) async {
    if (id.isEmpty) return;
    _homeHiddenIds = {..._homeHiddenIds, id};
    _speedDialPins = _speedDialPins.where((p) => p.id != id).toList();
    await _storage.patchSettings({
      'homeHiddenIds': _homeHiddenIds.toList(),
      'speedDialPins': _speedDialPins.map((p) => p.toJson()).toList(),
    });
    notifyListeners();
  }

  Future<void> saveHomeShelfPrefs({
    required List<String> order,
    required Set<String> hidden,
  }) async {
    _homeShelfOrder = List<String>.from(order);
    _homeShelfHidden = Set<String>.from(hidden);
    await _storage.patchSettings({
      'homeShelfPrefs': {
        'order': _homeShelfOrder,
        'hidden': _homeShelfHidden.toList(),
      },
    });
    notifyListeners();
  }

  void refreshDownloaded() {
    _downloaded = _storage.getDownloaded();
    _cloudSavedTracks = _storage.getCloudSavedTracks();
    notifyListeners();
  }

  Future<bool> syncFromCloud({bool force = false}) async {
    final svc = AuthSyncService();
    final ok = force ? await svc.syncNow() : await svc.syncNowIfDue();
    load();
    return ok;
  }

  void refreshRecents() {
    _recents = _storage.getRecents();
    _playStats = _storage.getPlayStats();
    notifyListeners();
  }

  void refreshFavorites() {
    _favorites = _storage.getFavorites();
    notifyListeners();
  }

  bool isDownloaded(String trackId) => _storage.isDownloaded(trackId);

  bool isFavorite(dynamic trackOrId) {
    if (trackOrId is Track) return _favorites.any((t) => t.id == trackOrId.id);
    if (trackOrId is String) return _favorites.any((t) => t.id == trackOrId);
    return false;
  }

  Future<void> clearHistory() async {
    await _storage.clearRecents();
    _recents = [];
    notifyListeners();
  }

  Future<void> toggleFavorite(Track track) async {
    await _storage.toggleFavorite(track);
    _favorites = _storage.getFavorites();
    notifyListeners();
    AudioPlayerService().refreshNotificationState();
    AuthSyncService().scheduleAutoPush();
  }

  Future<Playlist> createPlaylist(String name) async {
    final pl = await _storage.createPlaylist(name);
    _playlists = _storage.getPlaylists();
    notifyListeners();
    AuthSyncService().scheduleAutoPush();
    return pl;
  }

  Future<void> renamePlaylist(String id, String newName) async {
    await _storage.renamePlaylist(id, newName);
    _playlists = _storage.getPlaylists();
    notifyListeners();
    AuthSyncService().scheduleAutoPush();
  }

  Future<void> deletePlaylist(String id) async {
    await _storage.deletePlaylist(id);
    _playlists = _storage.getPlaylists();
    notifyListeners();
    AuthSyncService().scheduleAutoPush();
  }

  Future<void> addTrackToPlaylist(String playlistId, Track track) async {
    await _storage.addTrackToPlaylist(playlistId, track);
    _playlists = _storage.getPlaylists();
    notifyListeners();
    AuthSyncService().scheduleAutoPush();
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    await _storage.removeTrackFromPlaylist(playlistId, trackId);
    _playlists = _storage.getPlaylists();
    notifyListeners();
    AuthSyncService().scheduleAutoPush();
  }

  Future<void> setContentFilter(String filter) async {
    final next = filter == 'offline' ? 'offline' : 'music';
    if (_contentFilter == next) return;
    _contentFilter = next;
    await _storage.patchSettings({'contentFilter': next});
    notifyListeners();
  }

  Future<void> setContentRegion(String region) async {
    final next = RegionService.normalizeSetting(region);
    if (_contentRegion == next) return;
    _contentRegion = next;
    YoutubeService().setRegionSetting(next);
    await _storage.patchSettings({'contentRegion': next});
    notifyListeners();
    AuthSyncService().scheduleAutoPush();
  }

  Future<void> setLowResourceMode(bool value) async {
    _lowResourceMode = value;
    await _storage.setLowResourceMode(value);
    notifyListeners();
  }
}
