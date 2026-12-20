import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import '../models/track.dart';
import '../models/lyrics.dart';
import '../services/audio_player_service.dart';
import '../services/audio_precache_service.dart';
import '../services/lyrics_service.dart';
import '../services/network_quality_service.dart';
import '../services/storage_service.dart';
import '../services/youtube_service.dart';
import '../services/auth_sync_service.dart';

class PlayerProvider extends ChangeNotifier {
  final AudioPlayerService _playerService = AudioPlayerService();
  final LyricsService _lyricsService = LyricsService();
  final StorageService _storage = StorageService();

  Track? _currentTrack = YoutubeService.trackVioletHour;
  LyricsData _lyrics = const LyricsData();
  bool _isLoading = false;
  Duration _position = Duration.zero;
  Duration _duration = const Duration(seconds: 222);
  Duration _bufferedPosition = Duration.zero;
  bool _isPlaying = false;
  LoopMode _loopMode = LoopMode.off;
  bool _shuffleEnabled = false;
  int _lyricOffsetMs = 0;
  bool _showRomanization = false;
  bool _showTranslation = false;
  List<String> _translatedLines = const [];

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  final ValueNotifier<Duration> _positionNotifier = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> _bufferedPositionNotifier = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<int> _activeLyricIndexNotifier = ValueNotifier<int>(-1);

  ValueListenable<Duration> get positionListenable => _positionNotifier;
  ValueListenable<Duration> get bufferedPositionListenable => _bufferedPositionNotifier;
  ValueListenable<int> get activeLyricIndexListenable => _activeLyricIndexNotifier;
  ValueListenable<double> get djAzimuthListenable => _playerService.djAzimuthListenable;

  StreamSubscription? _stateSub;
  StreamSubscription? _posSub;
  StreamSubscription? _durSub;
  StreamSubscription? _bufSub;
  StreamSubscription? _trackSub;
  StreamSubscription? _queueSub;
  StreamSubscription? _errSub;
  StreamSubscription? _dspSub;

  PlayerProvider() {
    _init();
  }

  Track? get currentTrack => _currentTrack;
  String get contextTitle => _playerService.contextTitle;
  LyricsData get lyrics => _lyrics;
  bool get isLoading => _isLoading;
  Duration get position => _position;
  Duration get duration => _duration;
  Duration get bufferedPosition => _bufferedPosition;
  bool get isPlaying => _isPlaying;
  LoopMode get loopMode => _loopMode;
  bool get shuffleEnabled => _shuffleEnabled;
  List<Track> get queue => _playerService.queue;
  int get queueVersion => _playerService.queueVersion;
  int get currentIndex => _playerService.currentIndex;
  Track? get upNextTrack => _playerService.upNextTrack;
  int get lyricOffsetMs => _lyricOffsetMs;
  bool get showRomanization => _showRomanization;
  bool get showTranslation => _showTranslation;
  List<String> get translatedLines => _translatedLines;
  ValueListenable<double> get mixProgressListenable => _playerService.mixProgressListenable;
  int get midpointHandoffCount => _playerService.midpointHandoffCount;

  double get volume => _playerService.volume;
  bool get autoMixEnabled => _playerService.autoMixEnabled;
  String get autoMixMode => _playerService.autoMixMode;
  String get autoMixStyle => _playerService.autoMixStyle;
  dynamic get autoMixDuration => _playerService.autoMixDuration;
  int get crossfadeDuration => _playerService.crossfadeDuration;
  bool get radioEnabled => _playerService.radioEnabled;
  bool get isMixing => _playerService.isMixing;
  double get speed => _playerService.speed;
  bool get pitchLock => _playerService.pitchLock;
  List<double> get eqBands => _playerService.eqBands;
  String get eqPreset => _playerService.eqPreset;
  String get dj8DMode => _playerService.dj8DMode;
  double get dj8DIntensity => _playerService.dj8DIntensity;
  double get djStereoWidth => _playerService.djStereoWidth;
  double get djFilter => _playerService.djFilter;
  bool get djBassPunch => _playerService.djBassPunch;
  double get djBassBoost => _playerService.djBassBoost;
  String get djReverbPreset => _playerService.djReverbPreset;
  double get djAzimuthRad => _playerService.djAzimuthRad;
  String get audioQualityPreference => NetworkQualityService.instance.preference;
  String get effectiveAudioQuality => NetworkQualityService.instance.effectiveTier;
  int get preCacheCount => _playerService.preCacheCount;
  String get networkConnectionLabel => NetworkQualityService.instance.connectionLabel;
  int get preCachedTrackCount => AudioPreCacheService.instance.cachedTrackCount;
  int get preCachedBytes => AudioPreCacheService.instance.totalCachedBytes;
  bool get isPreCaching => AudioPreCacheService.instance.isPreCaching;

  int get currentLyricIndex {
    if (_lyrics.synced.isEmpty) return -1;
    final posSec = (_position.inMilliseconds + _lyricOffsetMs) / 1000.0;
    int activeIdx = -1;
    for (int i = 0; i < _lyrics.synced.length; i++) {
      if (_lyrics.synced[i].timeSec <= posSec) {
        activeIdx = i;
      } else {
        break;
      }
    }
    return activeIdx;
  }

  void _init() {
    _playerService.init();
    _shuffleEnabled = _playerService.shuffleEnabled;
    final restored = _playerService.restoreLastSession();
    if (restored != null) {
      _currentTrack = restored.track;
      _syncPositionState(_playerService.pendingResumePosition);
      _duration = _playerService.pendingResumeDuration > Duration.zero
          ? _playerService.pendingResumeDuration
          : Duration(seconds: restored.track.durationSec);
    } else {
      _currentTrack = YoutubeService.trackVioletHour;
      _syncPositionState(Duration.zero);
      _duration = Duration(seconds: YoutubeService.trackVioletHour.durationSec);
      _playerService.setInitialTrack(
        YoutubeService.trackVioletHour,
        YoutubeService.getCuratedAfterHours(),
        initialDuration: _duration,
      );
    }

    _showRomanization = _storage.getSettingsMap()['lyricsRomanization'] == true;
    _showTranslation = _storage.getSettingsMap()['lyricsTranslation'] == true;

    _trackSub = _playerService.currentTrackStream.listen((track) {
      _currentTrack = track;
      _isLoading = _computeIsLoading();
      _lyricOffsetMs = track != null ? _storage.getLyricOffsetMs(track.id) : 0;
      _translatedLines = const [];
      if (track != null) {
        final preloaded = _lyricsService.getCached(track.id);
        if (preloaded != null) {
          _lyrics = preloaded;
          _activeLyricIndexNotifier.value = currentLyricIndex;
          notifyListeners();
          if (_showTranslation) unawaited(_translateCurrentLyrics());
          return;
        }
      }
      unawaited(_fetchLyricsForCurrentTrack());
      notifyListeners();
    });

    _queueSub = _playerService.queueStream.listen((_) => notifyListeners());
    _dspSub = _playerService.dspStateStream.listen((_) {
      _isLoading = _computeIsLoading();
      _shuffleEnabled = _playerService.shuffleEnabled;
      notifyListeners();
    });
    NetworkQualityService.instance.addListener(_onNetworkOrCacheChanged);
    AudioPreCacheService.instance.addListener(_onNetworkOrCacheChanged);

    _stateSub = _playerService.playerStateStream.listen((state) {
      final nextPlaying = state.playing;
      final nextLoading = _playerService.isLoading ||
          state.processingState == ProcessingState.buffering ||
          state.processingState == ProcessingState.loading;
      if (nextPlaying == _isPlaying && nextLoading == _isLoading) return;
      _isPlaying = nextPlaying;
      _isLoading = nextLoading;
      notifyListeners();
    });

    _posSub = _playerService.positionStream.listen((pos) {
      if (_playerService.player.audioSource == null &&
          _playerService.pendingResumePosition > Duration.zero &&
          pos == Duration.zero) {
        return;
      }
      _syncPositionState(pos);
    });

    _durSub = _playerService.durationStream.listen((dur) {
      if (dur == null &&
          _playerService.player.audioSource == null &&
          _currentTrack != null) {
        return;
      }
      final nextDur = dur ?? Duration.zero;
      if (nextDur == _duration) return;
      _duration = nextDur;
      notifyListeners();
    });

    _bufSub = _playerService.bufferedPositionStream.listen((buf) {
      _bufferedPosition = buf;
      if (_bufferedPositionNotifier.value != buf) {
        _bufferedPositionNotifier.value = buf;
      }
    });

    _errSub = _playerService.errorStream.listen((err) {
      _errorMessage = err;
      _isLoading = false;
      notifyListeners();
    });
  }

  bool _computeIsLoading() {
    final state = _playerService.player.playerState;
    return _playerService.isLoading ||
        state.processingState == ProcessingState.buffering ||
        state.processingState == ProcessingState.loading;
  }

  void _syncPositionState(Duration pos) {
    _position = pos;
    if (_positionNotifier.value != pos) {
      _positionNotifier.value = pos;
    }
    final nextLyricIdx = currentLyricIndex;
    if (_activeLyricIndexNotifier.value != nextLyricIdx) {
      _activeLyricIndexNotifier.value = nextLyricIdx;
    }
  }

  void reloadSyncedSettings() {
    _playerService.reloadFromSyncedSettings();
    _shuffleEnabled = _playerService.shuffleEnabled;
    if (_currentTrack != null) {
      _lyricOffsetMs = _storage.getLyricOffsetMs(_currentTrack!.id);
    }
    notifyListeners();
  }

  Future<void> toggleRomanization() async {
    _showRomanization = !_showRomanization;
    await _storage.patchSettings({'lyricsRomanization': _showRomanization});
    notifyListeners();
  }

  Future<void> toggleTranslation() async {
    _showTranslation = !_showTranslation;
    await _storage.patchSettings({'lyricsTranslation': _showTranslation});
    if (_showTranslation && _translatedLines.isEmpty) {
      await _translateCurrentLyrics();
    }
    notifyListeners();
  }

  Future<void> _translateCurrentLyrics() async {
    if (_lyrics.synced.isEmpty) return;
    final lines = _lyrics.synced.map((e) => e.text).toList();
    final res = await _lyricsService.translateLines(lines, targetLang: 'en');
    _translatedLines = res;
    notifyListeners();
  }

  bool stepAutoMixMidpointForTest({
    required double progress,
    required Track incomingTrack,
    required int incomingIndex,
    required bool alreadySwapped,
  }) {
    return _playerService.executeMidpointHandoffStep(
      progress: progress,
      incomingTrack: incomingTrack,
      incomingIndex: incomingIndex,
      alreadySwapped: alreadySwapped,
    );
  }

  Future<void> _fetchLyricsForCurrentTrack() async {
    final track = _currentTrack;
    if (track == null) {
      _lyrics = const LyricsData();
      _activeLyricIndexNotifier.value = -1;
      notifyListeners();
      return;
    }

    _lyrics = await _lyricsService.fetchLyrics(
      trackId: track.id,
      title: track.title,
      artist: track.artist,
      durationSec: track.durationSec,
    );
    _activeLyricIndexNotifier.value = currentLyricIndex;
    if (_showTranslation && _lyrics.synced.isNotEmpty) {
      await _translateCurrentLyrics();
    } else {
      notifyListeners();
    }
  }

  Future<void> adjustLyricOffset(int deltaMs) async {
    final track = _currentTrack;
    if (track == null) return;
    _lyricOffsetMs = (_lyricOffsetMs + deltaMs).clamp(-15000, 15000);
    await _storage.setLyricOffsetMs(track.id, _lyricOffsetMs);
    _playerService.refreshNotificationLyrics();
    AuthSyncService().scheduleAutoPush();
    _activeLyricIndexNotifier.value = currentLyricIndex;
    notifyListeners();
  }

  Future<void> resetLyricOffset() async {
    final track = _currentTrack;
    if (track == null) return;
    _lyricOffsetMs = 0;
    await _storage.setLyricOffsetMs(track.id, 0);
    _playerService.refreshNotificationLyrics();
    AuthSyncService().scheduleAutoPush();
    _activeLyricIndexNotifier.value = currentLyricIndex;
    notifyListeners();
  }

  Future<void> playTrack(
    Track track, {
    List<Track>? queue,
    int? index,
    String? contextTitle,
  }) async {
    _errorMessage = null;
    _syncPositionState(Duration.zero);
    notifyListeners();
    await _playerService.playTrack(
      track,
      newQueue: queue,
      index: index,
      contextTitle: contextTitle,
    );
  }

  Future<void> playFromSearch(
    Track track, {
    List<Track>? searchPool,
    String? contextTitle,
  }) async {
    _errorMessage = null;
    _syncPositionState(Duration.zero);
    notifyListeners();
    await _playerService.playFromSearch(
      track,
      searchPool: searchPool,
      contextTitle: contextTitle,
    );
  }

  void playNextInQueue(Track track) {
    _playerService.playNextInQueue(track);
    notifyListeners();
  }

  void playNextTracksInQueue(List<Track> tracks) {
    _playerService.playNextTracksInQueue(tracks);
    notifyListeners();
  }

  void shuffleRemaining() {
    _playerService.shuffleRemaining();
    notifyListeners();
  }

  Future<void> togglePlay() async {
    if (_isPlaying) {
      await _playerService.pause();
    } else {
      await _playerService.resume();
    }
  }

  Future<void> setVolume(double v) => _playerService.setVolume(v);
  Future<void> next() async => _playerService.next();
  Future<void> previous() async => _playerService.previous();
  Future<void> seek(Duration pos) async {
    if (_playerService.player.audioSource == null && _currentTrack != null) {
      final capped =
          (_duration > Duration.zero && pos > _duration) ? _duration : pos;
      _syncPositionState(capped < Duration.zero ? Duration.zero : capped);
      notifyListeners();
    } else {
      final capped =
          (_duration > Duration.zero && pos > _duration) ? _duration : pos;
      _syncPositionState(capped < Duration.zero ? Duration.zero : capped);
    }
    await _playerService.seek(pos);
  }

  Future<void> cycleLoopMode() async {
    await _playerService.cycleLoopMode();
    _loopMode = _playerService.player.loopMode;
    notifyListeners();
  }

  Future<void> toggleShuffle() async {
    await _playerService.toggleShuffle();
    _shuffleEnabled = _playerService.shuffleEnabled;
    notifyListeners();
  }

  void toggleAutoMix() {
    _playerService.setAutoMix(!_playerService.autoMixEnabled);
    notifyListeners();
  }

  void setAutoMixConfig({
    bool? enabled,
    String? mode,
    String? style,
    dynamic duration,
    int? crossfadeDuration,
  }) {
    _playerService.setAutoMixConfig(
      enabled: enabled,
      mode: mode,
      style: style,
      duration: duration,
      crossfadeDuration: crossfadeDuration,
    );
    notifyListeners();
  }

  void toggleRadio() {
    _playerService.setRadioEnabled(!_playerService.radioEnabled);
    notifyListeners();
  }

  void setPlaybackSpeed(double speed) {
    _playerService.setPlaybackSpeed(speed);
    notifyListeners();
  }

  void togglePitchLock() {
    _playerService.setPitchLock(!_playerService.pitchLock);
    notifyListeners();
  }

  void setEqBand(int index, double gainDb) {
    _playerService.setEqBand(index, gainDb);
    notifyListeners();
  }

  void setEqPreset(String preset, List<double> gains) {
    _playerService.setEqPreset(preset, gains);
    notifyListeners();
  }

  void resetEq() {
    _playerService.resetEq();
    notifyListeners();
  }

  void setDj8DMode(String mode) => _playerService.setDj8DMode(mode);
  void setDj8DIntensity(double val) => _playerService.setDj8DIntensity(val);
  void setDjAzimuthManual(double angle) => _playerService.setDjAzimuthManual(angle);
  void setDjStereoWidth(double w) => _playerService.setDjStereoWidth(w);
  void setDjFilter(double f) => _playerService.setDjFilter(f);
  void setDjBassPunch(bool on) => _playerService.setDjBassPunch(on);
  void setDjBassBoost(double level) => _playerService.setDjBassBoost(level);
  void setDjReverbPreset(String r) => _playerService.setDjReverbPreset(r);
  void resetDjStudio() => _playerService.resetDjStudio();

  void _onNetworkOrCacheChanged() => notifyListeners();

  Future<void> setAudioQuality(String pref) async {
    await _playerService.setAudioQuality(pref);
    notifyListeners();
  }

  Future<void> setPreCacheCount(int count) async {
    await _playerService.setPreCacheCount(count);
    notifyListeners();
  }

  Future<void> clearPreCache() async {
    await _playerService.clearPreCache();
    notifyListeners();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    _playerService.reorderQueue(oldIndex, newIndex);
    notifyListeners();
  }

  void removeFromQueue(int index) {
    _playerService.removeFromQueue(index);
    notifyListeners();
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _bufSub?.cancel();
    _trackSub?.cancel();
    _queueSub?.cancel();
    _errSub?.cancel();
    _dspSub?.cancel();
    NetworkQualityService.instance.removeListener(_onNetworkOrCacheChanged);
    AudioPreCacheService.instance.removeListener(_onNetworkOrCacheChanged);
    _positionNotifier.dispose();
    _bufferedPositionNotifier.dispose();
    _activeLyricIndexNotifier.dispose();
    super.dispose();
  }
}
