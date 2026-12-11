import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/track.dart';
import 'network_quality_service.dart';
import 'youtube_service.dart';

class _PreCacheEntry {
  _PreCacheEntry({
    required this.key,
    required this.trackId,
    required this.quality,
    required this.fileName,
    required this.bytes,
    required this.lastAccessMs,
  });

  final String key;
  final String trackId;
  final String quality;
  final String fileName;
  final int bytes;
  int lastAccessMs;

  Map<String, dynamic> toJson() => {
    'key': key,
    'trackId': trackId,
    'quality': quality,
    'fileName': fileName,
    'bytes': bytes,
    'lastAccessMs': lastAccessMs,
  };

  static _PreCacheEntry? fromJson(Map<String, dynamic> map) {
    final key = map['key'] as String? ?? '';
    final trackId = map['trackId'] as String? ?? '';
    final quality = map['quality'] as String? ?? '';
    final fileName = map['fileName'] as String? ?? '';
    final bytes = (map['bytes'] as num?)?.toInt() ?? 0;
    final lastAccessMs = (map['lastAccessMs'] as num?)?.toInt() ?? 0;
    if (key.isEmpty || trackId.isEmpty || fileName.isEmpty || bytes <= 0) {
      return null;
    }
    return _PreCacheEntry(
      key: key,
      trackId: trackId,
      quality: quality,
      fileName: fileName,
      bytes: bytes,
      lastAccessMs: lastAccessMs,
    );
  }
}

/// Bounded temporary LRU audio pre-cache for upcoming queue tracks (5 or 10).
class AudioPreCacheService extends ChangeNotifier {
  AudioPreCacheService._();

  static final AudioPreCacheService instance = AudioPreCacheService._();

  static const int _normalMaxBytes = 200 * 1024 * 1024; // 200 MB
  static const int _lowBandwidthMaxBytes = 90 * 1024 * 1024; // 90 MB
  static const int _minValidBytes = 4 * 1024;

  final Map<String, _PreCacheEntry> _entries = {};
  final Set<String> _activeDownloads = {};
  Directory? _overrideDir;
  Directory? _resolvedDir;
  bool _initialized = false;
  bool _isPreCaching = false;
  int _generation = 0;

  bool get isPreCaching => _isPreCaching;
  int get cachedTrackCount => _entries.values.map((e) => e.trackId).toSet().length;
  int get cachedFileCount => _entries.length;
  int get totalCachedBytes =>
      _entries.values.fold<int>(0, (sum, e) => sum + e.bytes);

  @visibleForTesting
  Future<void> configureForTesting(Directory dir) async {
    _generation++;
    _overrideDir = dir;
    _resolvedDir = dir;
    _entries.clear();
    _activeDownloads.clear();
    _initialized = false;
    await _ensureInit();
  }

  /// Picks up to [count] upcoming playable tracks after [currentIndex].
  @visibleForTesting
  static List<Track> selectUpcomingTracks({
    required List<Track> queue,
    required int currentIndex,
    required int count,
    Set<String> downloadedIds = const {},
  }) {
    if (count <= 0 || queue.isEmpty || currentIndex < 0) return const [];
    final picked = <Track>[];
    final seenIds = <String>{};
    if (currentIndex < queue.length) {
      seenIds.add(queue[currentIndex].id);
    }
    for (int i = currentIndex + 1; i < queue.length && picked.length < count; i++) {
      final track = queue[i];
      if (track.localPath != null && track.localPath!.isNotEmpty) continue;
      if (downloadedIds.contains(track.id)) continue;
      if (!seenIds.add(track.id)) continue;
      picked.add(track);
    }
    return picked;
  }

  static String cacheKey(String trackId, String tier) => '${trackId}_$tier';

  int _tierRank(String tier) {
    switch (tier) {
      case 'low':
        return 0;
      case 'medium':
        return 1;
      case 'high':
      default:
        return 2;
    }
  }

  Future<Directory> _getDir() async {
    if (_overrideDir != null) {
      if (!await _overrideDir!.exists()) {
        await _overrideDir!.create(recursive: true);
      }
      return _overrideDir!;
    }
    if (_resolvedDir != null) return _resolvedDir!;
    Directory base;
    try {
      base = await getTemporaryDirectory();
    } catch (_) {
      base = Directory.systemTemp;
    }
    final dir = Directory('${base.path}${Platform.pathSeparator}audio_precache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _resolvedDir = dir;
    return dir;
  }

  Future<void> _ensureInit() async {
    if (_initialized) return;
    _initialized = true;
    final dir = await _getDir();
    final indexFile = File('${dir.path}${Platform.pathSeparator}index.json');
    if (await indexFile.exists()) {
      try {
        final raw = jsonDecode(await indexFile.readAsString());
        if (raw is List) {
          for (final item in raw) {
            if (item is Map) {
              final entry = _PreCacheEntry.fromJson(
                Map<String, dynamic>.from(item),
              );
              if (entry != null) {
                final file = File(
                  '${dir.path}${Platform.pathSeparator}${entry.fileName}',
                );
                if (await file.exists() && await file.length() >= _minValidBytes) {
                  _entries[entry.key] = entry;
                }
              }
            }
          }
        }
      } catch (_) {
        _entries.clear();
      }
    }
    // Remove orphaned .part files left by interrupted runs.
    try {
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.part')) {
          await entity.delete();
        }
      }
    } catch (_) {}
  }

  Future<void> _saveIndex() async {
    final dir = await _getDir();
    final indexFile = File('${dir.path}${Platform.pathSeparator}index.json');
    final tmpFile = File('${dir.path}${Platform.pathSeparator}index.json.tmp');
    final payload = jsonEncode(_entries.values.map((e) => e.toJson()).toList());
    await tmpFile.writeAsString(payload, flush: true);
    if (await indexFile.exists()) {
      await indexFile.delete();
    }
    await tmpFile.rename(indexFile.path);
  }

  /// Returns a valid local pre-cached file for [trackId], if present.
  /// When [allowAnyCachedTier] is true, any already-cached tier is reused so
  /// playback consumes zero additional bandwidth.
  Future<File?> getCachedFile(
    String trackId,
    String desiredTier, {
    bool allowAnyCachedTier = false,
  }) async {
    await _ensureInit();
    final dir = await _getDir();
    final cleanDesired = NetworkQualityService.validTiers.contains(desiredTier)
        ? desiredTier
        : 'medium';

    final exact = _entries[cacheKey(trackId, cleanDesired)];
    if (exact != null) {
      final f = File('${dir.path}${Platform.pathSeparator}${exact.fileName}');
      if (await f.exists() && await f.length() >= _minValidBytes) {
        exact.lastAccessMs = DateTime.now().millisecondsSinceEpoch;
        return f;
      }
      _entries.remove(exact.key);
    }

    // Look for another cached tier for this track.
    final candidates = _entries.values
        .where((e) => e.trackId == trackId)
        .toList()
      ..sort((a, b) => _tierRank(b.quality).compareTo(_tierRank(a.quality)));

    for (final entry in candidates) {
      if (!allowAnyCachedTier &&
          _tierRank(entry.quality) < _tierRank(cleanDesired)) {
        continue;
      }
      final f = File('${dir.path}${Platform.pathSeparator}${entry.fileName}');
      if (await f.exists() && await f.length() >= _minValidBytes) {
        entry.lastAccessMs = DateTime.now().millisecondsSinceEpoch;
        return f;
      }
      _entries.remove(entry.key);
    }
    return null;
  }

  /// Sequentially resolves and caches upcoming [tracks] for [qualityTier].
  Future<void> scheduleQueuePreCache({
    required List<Track> queue,
    required int currentIndex,
    required int count,
    required String qualityTier,
    required Set<String> downloadedIds,
    required Future<List<String>> Function(Track track, String tier)
        resolveUrls,
  }) async {
    await _ensureInit();
    final gen = ++_generation;
    final cleanCount = NetworkQualityService.normalizePreCacheCount(count);
    if (cleanCount <= 0) {
      _isPreCaching = false;
      notifyListeners();
      return;
    }

    final targets = selectUpcomingTracks(
      queue: queue,
      currentIndex: currentIndex,
      count: cleanCount,
      downloadedIds: downloadedIds,
    );
    if (targets.isEmpty) {
      _isPreCaching = false;
      notifyListeners();
      return;
    }

    _isPreCaching = true;
    notifyListeners();
    final currentTrackId =
        (currentIndex >= 0 && currentIndex < queue.length)
            ? queue[currentIndex].id
            : null;

    try {
      for (final track in targets) {
        if (gen != _generation) return;
        await preCacheTrack(
          track: track,
          qualityTier: qualityTier,
          resolveUrls: () => resolveUrls(track, qualityTier),
          shouldCancel: () => gen != _generation,
          protectedTrackId: currentTrackId,
        );
      }
    } finally {
      if (gen == _generation) {
        _isPreCaching = false;
        notifyListeners();
      }
    }
  }

  /// Cancels any active sequential pre-cache loop.
  void cancelScheduled() {
    _generation++;
    if (_isPreCaching) {
      _isPreCaching = false;
      notifyListeners();
    }
  }

  /// Downloads one track cleanly via atomic `.part` -> final file rename.
  Future<File?> preCacheTrack({
    required Track track,
    required String qualityTier,
    required Future<List<String>> Function() resolveUrls,
    bool Function()? shouldCancel,
    String? protectedTrackId,
    int? maxBytesOverride,
  }) async {
    await _ensureInit();
    final cleanTier = NetworkQualityService.validTiers.contains(qualityTier)
        ? qualityTier
        : 'medium';
    final key = cacheKey(track.id, cleanTier);
    final existing = await getCachedFile(track.id, cleanTier);
    if (existing != null) return existing;

    if (_activeDownloads.contains(key)) return null;
    _activeDownloads.add(key);

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);

    try {
      final urls = await resolveUrls();
      if (urls.isEmpty || (shouldCancel?.call() ?? false)) return null;

      final dir = await _getDir();
      final safeId = track.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final fileName = '${safeId}_$cleanTier.audio';
      final finalFile = File('${dir.path}${Platform.pathSeparator}$fileName');
      final partFile = File('${dir.path}${Platform.pathSeparator}$fileName.part');

      for (final rawUrl in urls.take(3)) {
        if (shouldCancel?.call() ?? false) break;
        final uri = Uri.tryParse(rawUrl);
        if (uri == null || !uri.hasScheme) continue;

        try {
          final req = await client.getUrl(uri);
          if (rawUrl.contains('googlevideo.com')) {
            YoutubeService.headersForStreamUrl(rawUrl).forEach(req.headers.set);
          } else {
            req.headers.set(
              HttpHeaders.userAgentHeader,
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            );
          }
          final res = await req.close().timeout(const Duration(seconds: 15));
          if (res.statusCode < 200 || res.statusCode >= 300) {
            await res.drain<void>();
            continue;
          }

          if (await partFile.exists()) {
            await partFile.delete();
          }
          final sink = partFile.openWrite();
          final sw = Stopwatch()..start();
          int totalBytes = 0;
          bool aborted = false;

          try {
            await for (final chunk in res) {
              if (shouldCancel?.call() ?? false) {
                aborted = true;
                break;
              }
              sink.add(chunk);
              totalBytes += chunk.length;
            }
            await sink.flush();
          } finally {
            await sink.close();
          }
          sw.stop();

          if (aborted || totalBytes < _minValidBytes) {
            if (await partFile.exists()) await partFile.delete();
            if (aborted) return null;
            continue;
          }

          // Report real remote download throughput (skip local proxy double-count).
          if (uri.host != '127.0.0.1' && uri.host != 'localhost') {
            NetworkQualityService.instance.recordTransferSample(
              bytes: totalBytes,
              elapsed: sw.elapsed,
            );
          }

          if (await finalFile.exists()) {
            await finalFile.delete();
          }
          await partFile.rename(finalFile.path);

          _entries[key] = _PreCacheEntry(
            key: key,
            trackId: track.id,
            quality: cleanTier,
            fileName: fileName,
            bytes: totalBytes,
            lastAccessMs: DateTime.now().millisecondsSinceEpoch,
          );

          final limit = maxBytesOverride ??
              (cleanTier == 'low' ? _lowBandwidthMaxBytes : _normalMaxBytes);
          await _evictToLimit(
            maxBytes: limit,
            protectedTrackId: protectedTrackId,
            justAddedKey: key,
          );
          await _saveIndex();
          notifyListeners();
          return finalFile;
        } catch (_) {
          if (await partFile.exists()) {
            try {
              await partFile.delete();
            } catch (_) {}
          }
        }
      }
      return null;
    } finally {
      client.close(force: true);
      _activeDownloads.remove(key);
    }
  }

  Future<void> _evictToLimit({
    required int maxBytes,
    String? protectedTrackId,
    String? justAddedKey,
  }) async {
    int total = totalCachedBytes;
    if (total <= maxBytes) return;

    final dir = await _getDir();
    final ordered = _entries.values.toList()
      ..sort((a, b) => a.lastAccessMs.compareTo(b.lastAccessMs));

    for (final entry in ordered) {
      if (total <= maxBytes) break;
      if (entry.key == justAddedKey) continue;
      if (protectedTrackId != null && entry.trackId == protectedTrackId) {
        continue;
      }
      _entries.remove(entry.key);
      total -= entry.bytes;
      final file = File('${dir.path}${Platform.pathSeparator}${entry.fileName}');
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> clear() async {
    _generation++;
    await _ensureInit();
    final dir = await _getDir();
    _entries.clear();
    if (await dir.exists()) {
      await for (final entity in dir.list()) {
        if (entity is File) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    }
    _isPreCaching = false;
    notifyListeners();
  }
}
