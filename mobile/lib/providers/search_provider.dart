import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/track.dart';
import '../models/ytm_models.dart';
import '../services/youtube_service.dart';
import '../services/saavn_service.dart';
import '../services/ytm_innertube_service.dart';

class SearchProvider extends ChangeNotifier {
  final YoutubeService _yt = YoutubeService();
  final SaavnService _saavn = SaavnService();

  String _query = '';
  String _activeFilter = 'songs'; // 'songs' | 'videos' | 'albums' | 'artists' | 'playlists'
  YtmSearchResult _ytmResult = const YtmSearchResult();
  final Map<String, YtmSearchResult> _cache = {};
  List<String> _suggestions = [];
  bool _isSearching = false;
  bool _isLoadingMore = false;
  Timer? _debounceTimer;
  int _searchSeq = 0;
  int _suggSeq = 0;

  String get query => _query;
  String get activeFilter => _activeFilter;
  YtmSearchResult get ytmResult => _ytmResult;
  List<Track> get results =>
      _activeFilter == 'videos' ? _ytmResult.videos : _ytmResult.songs;
  List<String> get suggestions => List.unmodifiable(_suggestions);
  bool get isSearching => _isSearching;
  bool get isLoading => _isSearching;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMore => (_ytmResult.continuation ?? '').isNotEmpty;

  Future<void> search(String queryToSearch, {String? filter}) =>
      executeSearch(queryToSearch, filter: filter);

  void setFilter(String filter) {
    final lower = filter.toLowerCase();
    if (_activeFilter != lower) {
      _activeFilter = lower;
      if (_query.trim().isNotEmpty) {
        executeSearch(_query, filter: _activeFilter);
      } else {
        notifyListeners();
      }
    }
  }

  void onQueryChanged(String newQuery) {
    _query = newQuery;
    _debounceTimer?.cancel();
    final seq = ++_suggSeq;

    if (_query.trim().isEmpty) {
      ++_searchSeq;
      _suggestions = [];
      _ytmResult = const YtmSearchResult();
      _isSearching = false;
      notifyListeners();
      return;
    }

    _debounceTimer = Timer(const Duration(milliseconds: 240), () async {
      final sugs = await _yt.getSuggestions(_query);
      if (seq == _suggSeq && _query.trim().isNotEmpty) {
        _suggestions = sugs;
        notifyListeners();
      }
    });
  }

  Future<void> executeSearch(String queryToSearch, {String? filter}) async {
    final q = queryToSearch.trim();
    if (q.isEmpty) return;

    _query = q;
    final targetFilter = (filter ?? _activeFilter).toLowerCase();
    _activeFilter = targetFilter;
    _debounceTimer?.cancel();
    ++_suggSeq;
    _suggestions = [];
    final seq = ++_searchSeq;

    final cacheKey = '$targetFilter:${q.toLowerCase()}';
    if (_cache.containsKey(cacheKey)) {
      _ytmResult = _cache[cacheKey]!;
      _isSearching = false;
      notifyListeners();
      return;
    }

    _isSearching = true;
    _isLoadingMore = false;
    notifyListeners();

    try {
      if (targetFilter == 'songs') {
        final ytmRes = await _yt.searchYtm(q, targetFilter);
        if (seq != _searchSeq) return;

        var mergedSongs = List<Track>.from(ytmRes.songs);
        // Only supplement with filtered Saavn search results when YTM returns few songs
        if (mergedSongs.length < 6) {
          final saavn = await _saavn.search(q, limit: 8).catchError((_) => <Track>[]);
          if (seq != _searchSeq) return;
          for (final s in saavn) {
            final dup = mergedSongs.any((t) =>
                YtmInnertubeService.rankSearchTracks([t, s], q).length < 2 ||
                (t.title.toLowerCase() == s.title.toLowerCase() &&
                    t.artist.toLowerCase() == s.artist.toLowerCase()));
            if (!dup) mergedSongs.add(s);
          }
          mergedSongs = YtmInnertubeService.rankSearchTracks(mergedSongs, q);
        }
        _ytmResult = YtmSearchResult(
          songs: mergedSongs,
          continuation: ytmRes.continuation,
        );
      } else {
        final res = await _yt.searchYtm(q, targetFilter);
        if (seq != _searchSeq) return;
        _ytmResult = res;
      }
      _cache[cacheKey] = _ytmResult;
    } catch (_) {
      if (seq != _searchSeq) return;
      if (targetFilter == 'songs' || targetFilter == 'videos') {
        final fallback = await _yt.search(q, filter: targetFilter);
        if (seq != _searchSeq) return;
        _ytmResult = targetFilter == 'videos'
            ? YtmSearchResult(videos: fallback)
            : YtmSearchResult(songs: fallback);
      } else {
        _ytmResult = const YtmSearchResult();
      }
    }

    if (seq != _searchSeq) return;
    _isSearching = false;
    notifyListeners();
  }

  Future<void> loadMore() async {
    if (_isSearching || _isLoadingMore) return;
    final q = _query.trim();
    if (q.isEmpty) return;
    var cont = _ytmResult.continuation;
    if (cont == null || cont.isEmpty) return;

    final targetFilter = _activeFilter;
    final seq = _searchSeq;
    _isLoadingMore = true;
    notifyListeners();

    try {
      for (int attempt = 0; attempt < 2; attempt++) {
        if (cont == null || cont.isEmpty) break;
        final next = await _yt.searchYtm(q, targetFilter, continuation: cont);
        if (seq != _searchSeq) return;

        cont = next.continuation;
        int added = 0;

        if (targetFilter == 'songs') {
          final seen = _ytmResult.songs.map((t) => t.cleanId).toSet();
          final fresh = next.songs.where((t) => seen.add(t.cleanId)).toList();
          added = fresh.length;
          _ytmResult = YtmSearchResult(
            songs: [..._ytmResult.songs, ...fresh],
            videos: _ytmResult.videos,
            albums: _ytmResult.albums,
            artists: _ytmResult.artists,
            playlists: _ytmResult.playlists,
            continuation: cont,
          );
        } else if (targetFilter == 'videos') {
          final seen = _ytmResult.videos.map((t) => t.cleanId).toSet();
          final fresh = next.videos.where((t) => seen.add(t.cleanId)).toList();
          added = fresh.length;
          _ytmResult = YtmSearchResult(
            songs: _ytmResult.songs,
            videos: [..._ytmResult.videos, ...fresh],
            albums: _ytmResult.albums,
            artists: _ytmResult.artists,
            playlists: _ytmResult.playlists,
            continuation: cont,
          );
        } else if (targetFilter == 'albums') {
          final seen = _ytmResult.albums.map((a) => a.id).toSet();
          final fresh = next.albums.where((a) => seen.add(a.id)).toList();
          added = fresh.length;
          _ytmResult = YtmSearchResult(
            songs: _ytmResult.songs,
            videos: _ytmResult.videos,
            albums: [..._ytmResult.albums, ...fresh],
            artists: _ytmResult.artists,
            playlists: _ytmResult.playlists,
            continuation: cont,
          );
        } else if (targetFilter == 'artists') {
          final seen = _ytmResult.artists.map((a) => a.id).toSet();
          final fresh = next.artists.where((a) => seen.add(a.id)).toList();
          added = fresh.length;
          _ytmResult = YtmSearchResult(
            songs: _ytmResult.songs,
            videos: _ytmResult.videos,
            albums: _ytmResult.albums,
            artists: [..._ytmResult.artists, ...fresh],
            playlists: _ytmResult.playlists,
            continuation: cont,
          );
        } else {
          final seen = _ytmResult.playlists.map((p) => p.id).toSet();
          final fresh = next.playlists.where((p) => seen.add(p.id)).toList();
          added = fresh.length;
          _ytmResult = YtmSearchResult(
            songs: _ytmResult.songs,
            videos: _ytmResult.videos,
            albums: _ytmResult.albums,
            artists: _ytmResult.artists,
            playlists: [..._ytmResult.playlists, ...fresh],
            continuation: cont,
          );
        }

        _cache['$targetFilter:${q.toLowerCase()}'] = _ytmResult;
        if (added > 0 || cont == null || cont.isEmpty) break;
      }
    } catch (_) {
      // Keep already-loaded results if continuation fails transiently
    }

    if (seq != _searchSeq) return;
    _isLoadingMore = false;
    notifyListeners();
  }

  void clear() {
    ++_searchSeq;
    ++_suggSeq;
    _query = '';
    _suggestions = [];
    _ytmResult = const YtmSearchResult();
    _isSearching = false;
    _isLoadingMore = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }
}
