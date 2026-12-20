import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Tracks device connectivity, metered status, download throughput EMA, and
/// recent playback buffer stalls to drive adaptive or manual streaming quality.
class NetworkQualityService extends ChangeNotifier {
  NetworkQualityService._();

  static final NetworkQualityService instance = NetworkQualityService._();
  static const MethodChannel _nativeChannel = MethodChannel(
    'com.induw.mymusic/native',
  );

  static const Set<String> validPreferences = {'auto', 'low', 'medium', 'high'};
  static const Set<String> validTiers = {'low', 'medium', 'high'};

  String _preference = 'auto';
  String _effectiveTier = 'high';
  bool _isConnected = true;
  bool _isMetered = false;
  bool _isCellular = false;
  bool _isWifi = false;
  int _networkEpoch = 0;
  bool _hasPolledOnce = false;
  int? _nativeDownstreamKbps;
  double? _measuredThroughputKbps;
  final List<DateTime> _recentStalls = [];
  DateTime _lastPollAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastUpgradeAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void>? _inFlightPoll;

  String get preference => _preference;
  String get effectiveTier => _effectiveTier;
  bool get isConnected => _isConnected;
  bool get isMetered => _isMetered;
  bool get isCellular => _isCellular;
  bool get isWifi => _isWifi;
  int get networkEpoch => _networkEpoch;
  int? get nativeDownstreamKbps => _nativeDownstreamKbps;
  double? get measuredThroughputKbps => _measuredThroughputKbps;
  int get recentStallCount {
    _pruneOldStalls();
    return _recentStalls.length;
  }

  /// Human-readable short summary of the current network and active quality.
  String get connectionLabel {
    if (!_isConnected) return 'Offline';
    if (_isWifi) return 'Wi-Fi';
    if (_isCellular) return _isMetered ? 'Cellular (Metered)' : 'Cellular';
    return _isMetered ? 'Metered Network' : 'Online';
  }

  /// Normalizes a persisted quality preference to auto/low/medium/high.
  static String normalizePreference(String? value) {
    final clean = (value ?? '').trim().toLowerCase();
    if (validPreferences.contains(clean)) return clean;
    return 'auto';
  }

  /// Normalizes pre-cache track count to 0, 5, or 10.
  static int normalizePreCacheCount(num? value) {
    final n = value?.toInt() ?? 5;
    if (n <= 0) return 0;
    if (n >= 8) return 10;
    return 5;
  }

  /// Caps speculative full-track downloads to protect playback bandwidth.
  static int effectivePreCacheCount({
    required int requested,
    required bool isConnected,
    required bool isMetered,
    required bool isCellular,
    required String qualityTier,
    required int recentStalls,
    required bool playbackBuffering,
  }) {
    if (requested <= 0 || !isConnected || playbackBuffering) return 0;
    if (isMetered || isCellular || recentStalls > 0 || qualityTier == 'low') {
      return 1;
    }
    if (qualityTier == 'medium') return 2;
    return 3;
  }

  /// Computes the adaptive tier ('low', 'medium', or 'high') using bandwidth,
  /// metered state, and recent buffer stalls with hysteresis to prevent flapping.
  @visibleForTesting
  static String computeAdaptiveTier({
    required bool isConnected,
    required bool isMetered,
    required bool isCellular,
    int? nativeDownstreamKbps,
    double? measuredThroughputKbps,
    int recentStalls = 0,
    String currentTier = 'high',
  }) {
    final safeCurrent = validTiers.contains(currentTier) ? currentTier : 'high';
    if (!isConnected) return safeCurrent;

    if (recentStalls >= 2) return 'low';

    double? effectiveKbps;
    if (measuredThroughputKbps != null && measuredThroughputKbps > 0) {
      if (nativeDownstreamKbps != null && nativeDownstreamKbps > 0) {
        effectiveKbps = measuredThroughputKbps < nativeDownstreamKbps
            ? measuredThroughputKbps
            : (measuredThroughputKbps * 0.7 + nativeDownstreamKbps * 0.3);
      } else {
        effectiveKbps = measuredThroughputKbps;
      }
    } else if (nativeDownstreamKbps != null && nativeDownstreamKbps > 0) {
      effectiveKbps = nativeDownstreamKbps.toDouble();
    }

    String candidate;
    if (effectiveKbps != null) {
      final lowDropThreshold = (isMetered && isCellular) ? 650.0 : 380.0;
      final lowRecoverThreshold = (isMetered && isCellular) ? 800.0 : 500.0;
      final highDropThreshold = (isMetered && isCellular) ? 2400.0 : 1200.0;
      final highRecoverThreshold = (isMetered && isCellular) ? 3000.0 : 1550.0;

      if (effectiveKbps <
          (safeCurrent == 'low' ? lowRecoverThreshold : lowDropThreshold)) {
        candidate = 'low';
      } else if (effectiveKbps <
          (safeCurrent == 'high' ? highDropThreshold : highRecoverThreshold)) {
        candidate = 'medium';
      } else {
        candidate = (isMetered && isCellular && effectiveKbps < 2400.0)
            ? 'medium'
            : 'high';
      }
    } else {
      candidate = (isMetered || isCellular) ? 'medium' : 'high';
    }

    if (recentStalls == 1) {
      if (candidate == 'high') return 'medium';
      if (candidate == 'medium' && safeCurrent != 'high') return 'low';
    }
    return candidate;
  }

  /// Resolves the active tier given a preference and adaptive snapshot.
  @visibleForTesting
  static String resolveEffectiveQuality({
    required String preference,
    required String adaptiveTier,
  }) {
    final cleanPref = normalizePreference(preference);
    if (cleanPref != 'auto') return cleanPref;
    return validTiers.contains(adaptiveTier) ? adaptiveTier : 'medium';
  }

  void setPreference(String? pref) {
    final next = normalizePreference(pref);
    final changedPref = _preference != next;
    _preference = next;
    _recompute(notify: changedPref);
  }

  /// Polls native Android connectivity if the previous sample is stale.
  Future<void> refreshNetworkProfile({bool force = false}) async {
    final now = DateTime.now();
    if (!force && now.difference(_lastPollAt) < const Duration(seconds: 15)) {
      return;
    }
    if (_inFlightPoll != null) return _inFlightPoll;

    _inFlightPoll = () async {
      _lastPollAt = DateTime.now();
      try {
        final raw = await _nativeChannel.invokeMapMethod<dynamic, dynamic>(
          'getNetworkProfile',
        );
        if (raw == null) return;
        final nextConnected = raw['isConnected'] as bool? ?? true;
        final nextMetered = raw['isMetered'] as bool? ?? false;
        final nextCellular = raw['isCellular'] as bool? ?? false;
        final nextWifi = raw['isWifi'] as bool? ?? false;
        if (_hasPolledOnce &&
            (nextWifi != _isWifi ||
                nextCellular != _isCellular ||
                (!_isConnected && nextConnected))) {
          _networkEpoch++;
        }
        _hasPolledOnce = true;
        _isConnected = nextConnected;
        _isMetered = nextMetered;
        _isCellular = nextCellular;
        _isWifi = nextWifi;
        final kbps = (raw['downstreamKbps'] as num?)?.toInt();
        if (kbps != null && kbps > 0) {
          _nativeDownstreamKbps = kbps;
        }
        _recompute();
      } on MissingPluginException {
        // Non-Android / unit test environment: rely on observed throughput.
      } on PlatformException {
        // Keep last known network profile if native query fails transiently.
      } finally {
        _inFlightPoll = null;
      }
    }();
    return _inFlightPoll;
  }

  /// Records a completed chunk/stream transfer and updates EMA bandwidth.
  void recordTransferSample({
    required int bytes,
    required Duration elapsed,
  }) {
    if (bytes < 32 * 1024 || elapsed.inMilliseconds < 80) return;
    final kbps = (bytes * 8.0) / elapsed.inMilliseconds;
    if (kbps <= 0 || kbps.isNaN || kbps.isInfinite) return;

    if (_measuredThroughputKbps == null) {
      _measuredThroughputKbps = kbps;
    } else {
      // Drop faster when bandwidth shrinks so stuttering stops promptly.
      final alpha = kbps < _measuredThroughputKbps! ? 0.55 : 0.30;
      _measuredThroughputKbps =
          _measuredThroughputKbps! * (1.0 - alpha) + kbps * alpha;
    }
    _recompute();
  }

  /// Records a playback buffering stall inside the last 2 minutes.
  void recordBufferStall() {
    _pruneOldStalls();
    _recentStalls.add(DateTime.now());
    _recompute(allowImmediateDowngrade: true);
  }

  /// Resets recent stall history when a track plays cleanly or preference changes.
  void clearRecentStalls() {
    if (_recentStalls.isEmpty) return;
    _recentStalls.clear();
    _recompute();
  }

  void _pruneOldStalls() {
    final cutoff = DateTime.now().subtract(const Duration(minutes: 2));
    _recentStalls.removeWhere((t) => t.isBefore(cutoff));
  }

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

  void _recompute({bool notify = true, bool allowImmediateDowngrade = false}) {
    _pruneOldStalls();
    final adaptive = computeAdaptiveTier(
      isConnected: _isConnected,
      isMetered: _isMetered,
      isCellular: _isCellular,
      nativeDownstreamKbps: _nativeDownstreamKbps,
      measuredThroughputKbps: _measuredThroughputKbps,
      recentStalls: _recentStalls.length,
      currentTier: _effectiveTier,
    );
    var next = resolveEffectiveQuality(
      preference: _preference,
      adaptiveTier: adaptive,
    );

    if (_preference == 'auto' &&
        !allowImmediateDowngrade &&
        _tierRank(next) > _tierRank(_effectiveTier)) {
      final sinceUpgrade = DateTime.now().difference(_lastUpgradeAt);
      if (sinceUpgrade < const Duration(seconds: 20)) {
        next = _effectiveTier;
      } else {
        _lastUpgradeAt = DateTime.now();
      }
    } else if (_tierRank(next) > _tierRank(_effectiveTier)) {
      _lastUpgradeAt = DateTime.now();
    }

    if (next != _effectiveTier || notify) {
      _effectiveTier = next;
      notifyListeners();
    }
  }
}
