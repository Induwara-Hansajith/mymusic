import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:audio_session/audio_session.dart';
import '../models/track.dart';
import '../models/lyrics.dart';
import 'media_handler.dart';
import 'lyrics_service.dart';
import 'local_audio_proxy.dart';
import 'network_quality_service.dart';
import 'audio_precache_service.dart';
import 'notification_visualizer_service.dart';
import 'youtube_service.dart';
import 'saavn_service.dart';
import 'storage_service.dart';
import 'auth_sync_service.dart';

enum InterruptionAction {
  ignore,
  duck,
  restoreVolume,
  pauseForInterruption,
  resumeFromInterruption,
}

class AudioPlayerService {
  static final AudioPlayerService _instance = AudioPlayerService._internal();
  factory AudioPlayerService() => _instance;

  static const MethodChannel _nativeChannel = MethodChannel('com.induw.mymusic/native');

  /// Decides how audio focus changes should affect active playback so transient
  /// notifications duck smoothly and resume properly even on `unknown` end events.
  @visibleForTesting
  static InterruptionAction decideAudioInterruption({
    required bool begin,
    required AudioInterruptionType type,
    required bool isPlaying,
    required bool pausedByInterruption,
  }) {
    if (begin) {
      switch (type) {
        case AudioInterruptionType.duck:
          return isPlaying ? InterruptionAction.duck : InterruptionAction.ignore;
        case AudioInterruptionType.pause:
        case AudioInterruptionType.unknown:
          return isPlaying
              ? InterruptionAction.pauseForInterruption
              : InterruptionAction.ignore;
      }
    }
    switch (type) {
      case AudioInterruptionType.duck:
        return InterruptionAction.restoreVolume;
      case AudioInterruptionType.pause:
      case AudioInterruptionType.unknown:
        return pausedByInterruption
            ? InterruptionAction.resumeFromInterruption
            : InterruptionAction.restoreVolume;
    }
  }

  /// Detects unexpected mid-song EOF (truncated stream) vs normal track completion.
  @visibleForTesting
  static bool isPrematureCompletion({
    required Duration position,
    required Duration? duration,
    required bool isMixing,
  }) {
    if (isMixing || duration == null || duration.inSeconds <= 15) return false;
    return position.inSeconds > 3 && position.inSeconds < duration.inSeconds - 8;
  }

  /// Preserves the last known mid-song timestamp if ExoPlayer transitioned to
  /// idle (`Duration.zero`) before an error, stall, or EOF listener read it.
  @visibleForTesting
  static Duration resolveRecoveryPosition({
    required Duration deckPosition,
    required Duration lastKnownPosition,
    required bool sameTrack,
  }) {
    if (deckPosition.inSeconds >= 3) return deckPosition;
    if (sameTrack && lastKnownPosition.inSeconds >= 3) return lastKnownPosition;
    return deckPosition;
  }

  /// Rejects a recovered candidate stream that ignored `initialPosition` and
  /// snapped back to the beginning of the song.
  @visibleForTesting
  static bool shouldRejectRecoveryReset({
    required bool isRecovery,
    required Duration? requestedPosition,
    required Duration actualPosition,
  }) {
    if (!isRecovery || requestedPosition == null) return false;
    return requestedPosition.inSeconds >= 5 && actualPosition.inSeconds < 2;
  }

  /// Allows recovery retries to reset only after sustained forward progress
  /// past the recovered point, avoiding infinite loops on a 1 MB cutoff.
  @visibleForTesting
  static bool shouldResetRecoveryCount({
    required Duration currentPosition,
    required Duration? recoveryAnchorPosition,
  }) {
    if (recoveryAnchorPosition == null) return false;
    return (currentPosition - recoveryAnchorPosition).inSeconds >= 15;
  }

  /// Never trigger a premature fade-out fallback while the active song is still
  /// playing cleanly and the standby deck has not finished buffering.
  @visibleForTesting
  static bool shouldStartAutoMixFadeFallback({
    required bool standbyReady,
    required bool outDeckEnded,
  }) {
    return outDeckEnded && !standbyReady;
  }

  /// A failed recovery, manually queued "Play Next" song, or AutoMix fallback
  /// must not silently skip past the requested song.
  @visibleForTesting
  static bool shouldAutoSkipFailedPlayback({
    required bool isAutoAdvance,
    required bool isRecovery,
    bool isManuallyQueued = false,
    bool fromMixFallback = false,
  }) {
    return isAutoAdvance && !isRecovery && !isManuallyQueued && !fromMixFallback;
  }

  /// Returns true when a dual-deck mix should abort back to the currently playing
  /// track (keeping it uninterrupted until natural EOF) instead of skipping.
  @visibleForTesting
  static bool shouldAbortMixToCurrentTrack({
    required bool inDeckFailed,
    required bool inDeckIdle,
    required bool inDeckReady,
    required double progress,
    required bool outDeckActive,
    required Duration? outDuration,
    required Duration outPosition,
  }) {
    final unhealthyInDeck = inDeckFailed || inDeckIdle || !inDeckReady;
    if (!unhealthyInDeck || !outDeckActive) return false;
    if (outDuration == null || outDuration <= Duration.zero) return true;
    return (outDuration - outPosition) > const Duration(milliseconds: 1000);
  }

  /// Computes where to insert a manually queued "Play Next" song without
  /// clobbering an active AutoMix target slot.
  @visibleForTesting
  static int computePlayNextInsertIndex({
    required int currentIndex,
    required int queueLength,
    required bool isMixing,
  }) {
    final offset = isMixing ? 2 : 1;
    return (currentIndex + offset).clamp(0, queueLength);
  }

  final AndroidEqualizer _equalizerA = AndroidEqualizer();
  final AndroidLoudnessEnhancer _loudnessA = AndroidLoudnessEnhancer();
  final AndroidEqualizer _equalizerB = AndroidEqualizer();
  final AndroidLoudnessEnhancer _loudnessB = AndroidLoudnessEnhancer();
  late final AudioPlayer _playerA;
  late final AudioPlayer _playerB;
  bool _usingDeckA = true;

  AudioPlayer get _player => _usingDeckA ? _playerA : _playerB;
  AudioPlayer get _standbyPlayer => _usingDeckA ? _playerB : _playerA;
  AndroidEqualizer get _equalizer => _usingDeckA ? _equalizerA : _equalizerB;
  AndroidLoudnessEnhancer get _loudness => _usingDeckA ? _loudnessA : _loudnessB;

  static const AudioLoadConfiguration _loadConfig = AudioLoadConfiguration(
    androidLoadControl: AndroidLoadControl(
      minBufferDuration: Duration(seconds: 60),
      maxBufferDuration: Duration(seconds: 150),
      bufferForPlaybackDuration: Duration(milliseconds: 1200),
      bufferForPlaybackAfterRebufferDuration: Duration(milliseconds: 2500),
      prioritizeTimeOverSizeThresholds: true,
      backBufferDuration: Duration(seconds: 15),
    ),
  );

  AudioPlayerService._internal() {
    _playerA = AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
      useProxyForRequestHeaders: false,
      audioLoadConfiguration: _loadConfig,
      audioPipeline: AudioPipeline(
        androidAudioEffects: [_equalizerA, _loudnessA],
      ),
    );
    _playerB = AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
      useProxyForRequestHeaders: false,
      audioLoadConfiguration: _loadConfig,
      audioPipeline: AudioPipeline(
        androidAudioEffects: [_equalizerB, _loudnessB],
      ),
    );
  }

  /// Returns true only for local filesystem paths and `file://` URIs.
  /// Network URLs (`http://`, `https://`) must never match `:/` as a drive path.
  @visibleForTesting
  static bool isLocalAudioPath(String source) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      return false;
    }
    if (uri != null && uri.scheme == 'file') {
      return true;
    }
    return trimmed.startsWith('/') ||
        RegExp(r'^[A-Za-z]:[/\\]').hasMatch(trimmed);
  }

  /// Builds the appropriate [AudioSource] for a local file path or network stream URL.
  @visibleForTesting
  static AudioSource buildAudioSource(String streamUrl, MediaItem mediaItem) {
    if (isLocalAudioPath(streamUrl)) {
      final parsed = Uri.tryParse(streamUrl.trim());
      if (parsed != null && parsed.scheme == 'file') {
        return AudioSource.uri(parsed, tag: mediaItem);
      }
      return AudioSource.file(streamUrl.trim(), tag: mediaItem);
    }
    final Map<String, String>? headers = streamUrl.contains('googlevideo.com')
        ? YoutubeService.headersForStreamUrl(streamUrl)
        : null;
    return AudioSource.uri(
      Uri.parse(streamUrl),
      headers: headers,
      tag: mediaItem,
    );
  }

  final YoutubeService _yt = YoutubeService();
  final SaavnService _saavn = SaavnService();
  final StorageService _storage = StorageService();

  static const List<double> eqFreqs = [
    31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000
  ];

  static const Map<String, List<double>> eqPresets = {
    'flat': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    'warm': [4, 6, 3, -1, -3, 0, 3, 5, 4, 2],
    'bass': [2.5, 5.2, 6.0, 2.4, -1.4, 0, 0.4, 0.8, 1.2, 1.4],
    'treble': [0, 0, 0, 0, 0, 1, 2.5, 4, 5, 6],
    'pop': [-1, 1, 3, 4, 3, 0, -1, -1, 1, 2],
    'rock': [4, 3, 1.5, -1, -2, 0, 2, 3.5, 4, 4],
    'vocal': [-2, -2, -1, 1, 3, 4, 3, 1, 0, -1],
    'acoustic': [0, 1.5, 1, 1, 1, 1, 2, 2, 2.5, 2.5],
    'electronic': [0, 2.2, 3.8, 1.2, -1.2, 1.0, 1.5, 2.5, 3.0, 3.0],
    'club': [2.0, 4.2, 5.0, 2.0, -1.2, 0, 1.2, 1.8, 2.2, 2.4],
    'classical': [0, 2.5, 2, 1.5, -1, -1, 0, 2, 2.5, 2.5],
  };

  List<Track> _queue = [];
  int _queueVersion = 0;
  int _currentIndex = -1;
  Track? _currentTrack;
  String _contextTitle = 'Queue';
  bool _isLoading = false;
  String? _lastError;
  double _volume = 1.0;

  // AutoMix & Transition settings (parity with desktop)
  bool _autoMixEnabled = true;
  String _autoMixMode = 'smart'; // 'smart' | 'crossfade'
  String _autoMixStyle = 'smart'; // 'smart' | 'club' | 'echo' | 'quick'
  dynamic _autoMixDuration = 'auto'; // 'auto' | int (1..15)
  int _crossfadeDuration = 6;
  bool _radioEnabled = true;
  bool _shuffleEnabled = false;
  int _pinnedPlayNextCount = 0;
  int _pinnedPlayNextCountAfterMix = 0;
  Future<bool>? _radioFetchFuture;
  String _lastRadioFetchKey = '';
  DateTime _lastRadioFetchAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _isMixing = false;
  bool _autoMixTriggeredForTrack = false;
  String? _autoMixFailedForTrackId;
  String? _standbyAttemptsForTrackId;
  int _standbyAttemptCount = 0;
  DateTime _lastStandbyAttemptAt = DateTime.fromMillisecondsSinceEpoch(0);
  final ValueNotifier<double> _mixProgressNotifier = ValueNotifier<double>(0.0);
  int _midpointHandoffCount = 0;
  int _mixGeneration = 0;
  Timer? _mixTimer;
  bool _standbyPreloading = false;
  Track? _standbyTrack;

  // Speed & Pitch Lock
  double _speed = 1.0;
  bool _pitchLock = true;
  int _consecutiveErrors = 0;

  // EQ & Live DJ Studio state
  List<double> _eqBands = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  String _eqPreset = 'flat';
  String _dj8DMode = 'off'; // 'off' | 'ear2ear' | 'slow' | 'club' | 'fast' | 'manual'
  double _dj8DIntensity = 1.0; // 0.4..1.6
  double _djStereoWidth = 1.0; // 0..2.5
  double _djFilter = 0.0; // -1..1
  bool _djBassPunch = false;
  double _djBassBoost = 0.0; // 0..1
  String _djReverbPreset = 'off'; // 'off' | 'studio' | 'club' | 'arena'
  double _djAzimuthRad = 0.0;
  final ValueNotifier<double> _djAzimuthNotifier = ValueNotifier<double>(0.0);
  Timer? _orbitTimer;

  // Listening stats recording per track play
  String? _statsRecordedForTrackId;
  bool _initialized = false;
  bool _tryingPlaybackCandidates = false;
  Duration? _lastNotifiedDuration;
  Duration _pendingResumePosition = Duration.zero;
  Duration _pendingResumeDuration = Duration.zero;
  DateTime _lastSessionSaveAt = DateTime.fromMillisecondsSinceEpoch(0);
  final List<String> _recentAutoPlayedIds = [];
  VoidCallback? onFavoritesChanged;
  final LyricsService _lyricsService = LyricsService();
  final NotificationVisualizerService _notifViz = NotificationVisualizerService();
  LyricsData _notifLyrics = const LyricsData();
  String? _notifTrackId;
  int _lastNotifLyricIdx = -99;
  String? _lastNotifLyricText;
  String? _lastNotifNextLyricText;
  Uri? _lastNotifArtUri;
  bool _notifLyricsEnabled = true;
  String _notifVizMode = 'random';
  Timer? _notifVizTimer;
  bool _notifFrameBusy = false;

  // Bandwidth optimization & pre-cache state
  int _preCacheCount = 5;
  Timer? _preCacheDebounce;
  bool _wasBuffering = false;
  DateTime? _bufferingStartedAt;
  Timer? _bufferingStallWatch;
  bool _pausedByInterruption = false;
  bool _userManuallyPaused = false;
  Timer? _duckRestoreWatch;
  Timer? _interruptionResumeWatch;
  int _midTrackRecoveryCount = 0;
  String? _recoveringTrackId;
  bool _isRecoveringPlayback = false;
  String? _lastKnownTrackId;
  Duration _lastKnownTrackPosition = Duration.zero;
  Duration? _recoveryAnchorPosition;
  bool _autoAdvancePending = false;
  bool _isAppForeground = true;
  Timer? _playbackHeartbeatTimer;
  Duration _lastHeartbeatPos = Duration.zero;
  DateTime _lastHeartbeatMovedAt = DateTime.fromMillisecondsSinceEpoch(0);

  final _trackChangeController = StreamController<Track?>.broadcast();
  Stream<Track?> get currentTrackStream => _trackChangeController.stream;

  final _queueChangeController = StreamController<List<Track>>.broadcast();
  Stream<List<Track>> get queueStream => _queueChangeController.stream;

  final _errorController = StreamController<String?>.broadcast();
  Stream<String?> get errorStream => _errorController.stream;

  final _dspStateController = StreamController<void>.broadcast();
  Stream<void> get dspStateStream => _dspStateController.stream;

  final _playerStateRelay = StreamController<PlayerState>.broadcast();
  Stream<PlayerState> get playerStateStream => _playerStateRelay.stream;

  final _positionRelay = StreamController<Duration>.broadcast();
  Stream<Duration> get positionStream => _positionRelay.stream;

  final _durationRelay = StreamController<Duration?>.broadcast();
  Stream<Duration?> get durationStream => _durationRelay.stream;

  final _bufferedRelay = StreamController<Duration>.broadcast();
  Stream<Duration> get bufferedPositionStream => _bufferedRelay.stream;

  AudioPlayer get player => _player;
  Track? get currentTrack => _currentTrack;
  String get contextTitle => _contextTitle;
  List<Track> get queue => List.unmodifiable(_queue);
  int get queueVersion => _queueVersion;
  int get currentIndex => _currentIndex;
  Track? get upNextTrack {
    if (_queue.isEmpty) return null;
    if (_currentIndex >= 0 && _currentIndex + 1 < _queue.length) {
      return _queue[_currentIndex + 1];
    }
    if (_player.loopMode == LoopMode.all && _queue.length > 1) {
      return _queue.first;
    }
    return null;
  }
  void _emitQueueChanged() {
    _queueVersion++;
    _queueChangeController.add(_queue);
  }
  void _resetStandbyRetries() {
    _standbyTrack = null;
    _standbyAttemptsForTrackId = null;
    _standbyAttemptCount = 0;
    _lastStandbyAttemptAt = DateTime.fromMillisecondsSinceEpoch(0);
    _autoMixFailedForTrackId = null;
  }
  Duration get pendingResumePosition => _pendingResumePosition;
  Duration get pendingResumeDuration => _pendingResumeDuration;
  bool get isLoading => _isLoading;
  String? get lastError => _lastError;
  double get volume => _volume;
  bool get autoMixEnabled => _autoMixEnabled;
  String get autoMixMode => _autoMixMode;
  String get autoMixStyle => _autoMixStyle;
  dynamic get autoMixDuration => _autoMixDuration;
  int get crossfadeDuration => _crossfadeDuration;
  bool get radioEnabled => _radioEnabled;
  bool get shuffleEnabled => _shuffleEnabled;
  bool get isMixing => _isMixing;
  ValueListenable<double> get mixProgressListenable => _mixProgressNotifier;
  double get mixProgress => _mixProgressNotifier.value;
  int get midpointHandoffCount => _midpointHandoffCount;
  double get speed => _speed;
  bool get pitchLock => _pitchLock;
  List<double> get eqBands => List.unmodifiable(_eqBands);
  String get eqPreset => _eqPreset;
  String get dj8DMode => _dj8DMode;
  double get dj8DIntensity => _dj8DIntensity;
  double get djStereoWidth => _djStereoWidth;
  double get djFilter => _djFilter;
  bool get djBassPunch => _djBassPunch;
  double get djBassBoost => _djBassBoost;
  String get djReverbPreset => _djReverbPreset;
  double get djAzimuthRad => _djAzimuthRad;
  ValueListenable<double> get djAzimuthListenable => _djAzimuthNotifier;
  String get audioQualityPreference => NetworkQualityService.instance.preference;
  String get effectiveAudioQuality => NetworkQualityService.instance.effectiveTier;
  int get preCacheCount => _preCacheCount;
  String get networkConnectionLabel => NetworkQualityService.instance.connectionLabel;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _loadSettingsFromStorage();

    MediaNotificationBridge.onPlay = () => unawaited(resume());
    MediaNotificationBridge.onPause = () => unawaited(pause());
    MediaNotificationBridge.onStop = () => unawaited(stopFromNotification());
    MediaNotificationBridge.onSeek = (pos) => unawaited(seek(pos));
    MediaNotificationBridge.onSkipToNext = () => unawaited(next());
    MediaNotificationBridge.onSkipToPrevious = () => unawaited(previous());
    MediaNotificationBridge.onToggleLike = () => unawaited(toggleCurrentTrackFavorite());
    MediaNotificationBridge.onSkipToQueueItem = (idx) => unawaited(playQueueIndex(idx));
    MediaNotificationBridge.shouldSurviveTaskRemoval = () =>
        _isLoading ||
        _tryingPlaybackCandidates ||
        _isRecoveringPlayback ||
        _autoAdvancePending ||
        _pausedByInterruption ||
        _isMixing ||
        _player.playing;
    MediaNotificationBridge.onSetRepeatMode = (mode) async {
      final mapped = mode == AudioServiceRepeatMode.one
          ? LoopMode.one
          : (mode == AudioServiceRepeatMode.all ? LoopMode.all : LoopMode.off);
      await _player.setLoopMode(mapped);
      await _storage.patchSettings({
        'repeat': mapped == LoopMode.all ? 'all' : (mapped == LoopMode.one ? 'one' : 'off'),
      });
      _syncNotificationState();
    };
    MediaNotificationBridge.onSetShuffleMode = (mode) async {
      final enabled = mode != AudioServiceShuffleMode.none;
      _shuffleEnabled = enabled;
      await _player.setShuffleModeEnabled(enabled);
      await _storage.patchSettings({'shuffle': enabled});
      if (enabled) {
        shuffleRemaining();
      }
      _syncNotificationState();
      _dspStateController.add(null);
    };

    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      session.becomingNoisyEventStream.listen((_) {
        _pausedByInterruption = false;
        _userManuallyPaused = true;
        _interruptionResumeWatch?.cancel();
        unawaited(_player.pause());
      });
      session.interruptionEventStream.listen((event) {
        final action = decideAudioInterruption(
          begin: event.begin,
          type: event.type,
          isPlaying: _player.playing,
          pausedByInterruption: _pausedByInterruption,
        );
        switch (action) {
          case InterruptionAction.duck:
            _duckRestoreWatch?.cancel();
            unawaited(
              _player.setVolume((_volume * 0.35).clamp(0.0, 1.0)).catchError((_) {}),
            );
            if (_isMixing) {
              unawaited(
                _standbyPlayer
                    .setVolume((_volume * 0.35).clamp(0.0, 1.0))
                    .catchError((_) {}),
              );
            }
            _duckRestoreWatch = Timer(const Duration(seconds: 5), () {
              unawaited(_player.setVolume(_volume).catchError((_) {}));
            });
            break;
          case InterruptionAction.restoreVolume:
            _duckRestoreWatch?.cancel();
            if (!_isMixing) {
              unawaited(_player.setVolume(_volume).catchError((_) {}));
            }
            break;
          case InterruptionAction.pauseForInterruption:
            _pausedByInterruption = true;
            _userManuallyPaused = false;
            unawaited(_player.pause().catchError((_) {}));
            _scheduleInterruptionResumeCheck(0);
            break;
          case InterruptionAction.resumeFromInterruption:
            _pausedByInterruption = false;
            _interruptionResumeWatch?.cancel();
            if (!_userManuallyPaused) {
              unawaited(_resumeFromInterruption());
            }
            break;
          case InterruptionAction.ignore:
            break;
        }
      });
    } catch (e) {
      debugPrint('[AudioPlayerService] AudioSession init warning: $e');
    }

    try {
      await _player.setVolume(_volume);
      if (_speed != 1.0 || !_pitchLock) {
        await _applySpeedAndPitch();
      }
    } catch (e) {
      debugPrint('[AudioPlayerService] Initial player setup warning: $e');
    }

    _startOrbitLoopIfNeeded();

    void bindDeckListeners(AudioPlayer deck, bool isDeckA) {
      deck.positionStream.listen((pos) {
        if (_usingDeckA != isDeckA) return;
        _positionRelay.add(pos);
        _handlePositionTick(pos);
      });

      deck.playerStateStream.listen((state) {
        if (_usingDeckA != isDeckA) return;
        _playerStateRelay.add(state);
        _syncNotificationState();
        _syncNotifVisualizerTimer();
        _syncPlaybackHeartbeatTimer();

        if (state.processingState == ProcessingState.buffering && state.playing) {
          if (!_wasBuffering) {
            _wasBuffering = true;
            _bufferingStartedAt = DateTime.now();
            _preCacheDebounce?.cancel();
            AudioPreCacheService.instance.cancelScheduled();
          }
          if (!_tryingPlaybackCandidates &&
              _bufferingStallWatch == null &&
              _currentTrack != null) {
            final stallTrackId = _currentTrack!.id;
            final stallReqId = _playRequestId;
            final stallWait = deck.position.inMilliseconds > 1500
                ? const Duration(seconds: 9)
                : const Duration(seconds: 12);
            _bufferingStallWatch = Timer(stallWait, () {
              _bufferingStallWatch = null;
              if (_usingDeckA != isDeckA ||
                  _playRequestId != stallReqId ||
                  _currentTrack?.id != stallTrackId ||
                  _tryingPlaybackCandidates ||
                  !_player.playing) {
                return;
              }
              if (_player.processingState == ProcessingState.buffering) {
                final resumePos = resolveRecoveryPosition(
                  deckPosition: deck.position,
                  lastKnownPosition: _lastKnownTrackPosition,
                  sameTrack: _lastKnownTrackId == _currentTrack?.id,
                );
                _recoverMidTrackPlayback(resumePos, reason: 'Hung mid-track buffer');
              }
            });
          }
        } else if (state.processingState == ProcessingState.ready) {
          _bufferingStallWatch?.cancel();
          _bufferingStallWatch = null;
          if (_wasBuffering) {
            final startedAt = _bufferingStartedAt;
            if (startedAt != null &&
                DateTime.now().difference(startedAt).inMilliseconds >= 2800 &&
                deck.position.inMilliseconds > 1500) {
              NetworkQualityService.instance.recordBufferStall();
            }
            _wasBuffering = false;
            _bufferingStartedAt = null;
            _scheduleQueuePreCache();
          }
        } else if (state.processingState == ProcessingState.idle) {
          _bufferingStallWatch?.cancel();
          _bufferingStallWatch = null;
          _wasBuffering = false;
          _bufferingStartedAt = null;
        }
        if (state.playing &&
            !_isLoading &&
            _notifVizMode != 'off' &&
            _lastNotifArtUri == null &&
            _currentTrack != null) {
          unawaited(_renderAndPushNotifVizFrame());
        }
        if (state.processingState == ProcessingState.completed && !_isMixing) {
          _bufferingStallWatch?.cancel();
          _bufferingStallWatch = null;
          final pos = resolveRecoveryPosition(
            deckPosition: deck.position,
            lastKnownPosition: _lastKnownTrackPosition,
            sameTrack: _lastKnownTrackId == _currentTrack?.id,
          );
          final fallbackDur = (_currentTrack != null && _currentTrack!.durationSec > 0)
              ? Duration(seconds: _currentTrack!.durationSec)
              : null;
          final dur = (deck.duration != null && deck.duration! > Duration.zero)
              ? deck.duration
              : fallbackDur;
          if (!_tryingPlaybackCandidates &&
              isPrematureCompletion(
                position: pos,
                duration: dur,
                isMixing: _isMixing,
              ) &&
              _midTrackRecoveryCount < 2) {
            _recoverMidTrackPlayback(pos, reason: 'Premature stream EOF');
          } else if (dur != null &&
              dur.inSeconds > 5 &&
              pos.inSeconds >= dur.inSeconds - 3) {
            _autoAdvancePending = true;
            _syncNotificationState();
            next(auto: true);
          } else if (dur != null && dur.inSeconds > 15 && pos.inSeconds > 3) {
            _autoAdvancePending = true;
            _syncNotificationState();
            next(auto: true);
          } else if (dur == null && pos.inSeconds > 5) {
            _autoAdvancePending = true;
            _syncNotificationState();
            next(auto: true);
          }
        }
      });

      deck.durationStream.listen((dur) {
        if (_usingDeckA != isDeckA) return;
        _durationRelay.add(dur);
        final t = _currentTrack;
        if (t != null && dur != null && dur > Duration.zero && dur != _lastNotifiedDuration) {
          _lastNotifiedDuration = dur;
          _pushCurrentTrackMediaItem(duration: dur);
        }
      });

      deck.bufferedPositionStream.listen((buf) {
        if (_usingDeckA != isDeckA) return;
        _bufferedRelay.add(buf);
      });

      deck.loopModeStream.listen((_) {
        if (_usingDeckA != isDeckA) return;
        _syncNotificationState();
      });
      deck.shuffleModeEnabledStream.listen((_) {
        if (_usingDeckA != isDeckA) return;
        _syncNotificationState();
      });

      deck.playbackEventStream.listen(
        (_) {
          if (_usingDeckA == isDeckA) _syncNotificationState();
        },
        onError: (Object e, StackTrace st) {
          if (_usingDeckA != isDeckA) return;
          debugPrint('[AudioPlayerService] Playback event error: $e');
          if (_tryingPlaybackCandidates) return;
          final pos = resolveRecoveryPosition(
            deckPosition: deck.position,
            lastKnownPosition: _lastKnownTrackPosition,
            sameTrack: _lastKnownTrackId == _currentTrack?.id,
          );
          if (_currentTrack != null &&
              pos.inSeconds >= 3 &&
              _midTrackRecoveryCount < 2) {
            _isRecoveringPlayback = true;
            _syncNotificationState();
            _recoverMidTrackPlayback(pos, reason: 'Mid-track stream error');
            return;
          }
          _lastError = 'Playback error: $e';
          _errorController.add(_lastError);
          _isLoading = false;
          _syncNotificationState();
        },
      );
    }

    bindDeckListeners(_playerA, true);
    bindDeckListeners(_playerB, false);
    unawaited(_syncNativeDsp());
  }

  void refreshNotificationState() {
    _syncNotificationState();
  }

  void refreshNotificationLyrics() {
    _syncNotificationLyricState(_player.position, forcePush: true);
  }

  @visibleForTesting
  void setNotificationLyricsForTest(String trackId, LyricsData data) {
    _notifTrackId = trackId;
    _notifLyrics = data;
    _lastNotifLyricIdx = -99;
    _syncNotificationLyricState(_pendingResumePosition, forcePush: true);
  }

  void _resetNotifLyricsAndVizState(Track track) {
    _notifTrackId = track.id;
    _notifLyrics = const LyricsData();
    _lastNotifLyricIdx = -99;
    _lastNotifLyricText = null;
    _lastNotifNextLyricText = null;
    _lastNotifArtUri = null;
  }

  void _resetAndLoadNotifLyricsAndViz(Track track) {
    _resetNotifLyricsAndVizState(track);
    unawaited(_prepareNotifTrackAssets(track));
  }

  Future<void> _prepareNotifTrackAssets(Track track) async {
    try {
      await Future.wait([
        _lyricsService
            .fetchLyrics(
              trackId: track.id,
              title: track.title,
              artist: track.artist,
              durationSec: track.durationSec,
            )
            .then((data) {
          if (_currentTrack?.id == track.id) {
            _notifLyrics = data;
          }
        }),
        _notifViz.prepareTrack(track),
      ]);
      if (_currentTrack?.id != track.id) return;
      _syncNotificationLyricState(_player.position, forcePush: true);
      if (_notifVizMode != 'off' && _player.playing) {
        await _renderAndPushNotifVizFrame();
      }
    } catch (_) {}
  }

  void _pushCurrentTrackMediaItem({Duration? duration}) {
    final track = _currentTrack;
    if (track == null || track.id.isEmpty) return;
    final effectiveDur = duration ??
        ((_player.duration != null && _player.duration! > Duration.zero)
            ? _player.duration
            : (_pendingResumeDuration > Duration.zero ? _pendingResumeDuration : null));
    final item = MediaNotificationBridge.toMediaItem(
      track,
      contextTitle: _contextTitle,
      duration: effectiveDur,
      lyricLine: _notifLyricsEnabled ? _lastNotifLyricText : null,
      nextLyricLine: _notifLyricsEnabled ? _lastNotifNextLyricText : null,
      overrideArtUri: _notifVizMode != 'off' ? _lastNotifArtUri : null,
    );
    MediaNotificationBridge.updateActiveMediaItem(item);
  }

  void _syncNotificationLyricState(Duration pos, {bool forcePush = false}) {
    final track = _currentTrack;
    if (track == null || _notifTrackId != track.id) return;
    if (!_notifLyricsEnabled || _notifLyrics.synced.isEmpty) {
      final hadText = _lastNotifLyricText != null;
      _lastNotifLyricIdx = -99;
      _lastNotifLyricText = null;
      _lastNotifNextLyricText = null;
      if (hadText || forcePush) {
        _pushCurrentTrackMediaItem();
      }
      return;
    }

    int offsetMs = 0;
    try {
      offsetMs = _storage.getLyricOffsetMs(track.id);
    } catch (_) {}
    final posSec = (pos.inMilliseconds + offsetMs) / 1000.0;
    final lines = _notifLyrics.synced;
    int low = 0;
    int high = lines.length - 1;
    int activeIdx = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].timeSec <= posSec) {
        activeIdx = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }

    final nextText = (activeIdx >= 0 && activeIdx + 1 < lines.length)
        ? lines[activeIdx + 1].text
        : null;
    final curText = activeIdx >= 0 ? lines[activeIdx].text : null;

    if (!forcePush &&
        activeIdx == _lastNotifLyricIdx &&
        curText == _lastNotifLyricText) {
      return;
    }
    _lastNotifLyricIdx = activeIdx;
    _lastNotifLyricText = curText;
    _lastNotifNextLyricText = nextText;
    _pushCurrentTrackMediaItem();
  }

  void _syncNotifVisualizerTimer() {
    final shouldRun =
        _player.playing && !_isLoading && _notifVizMode != 'off' && _currentTrack != null;
    if (!shouldRun) {
      _notifVizTimer?.cancel();
      _notifVizTimer = null;
      return;
    }
    if (_notifVizTimer != null && _notifVizTimer!.isActive) return;
    _notifVizTimer = Timer.periodic(const Duration(milliseconds: 2600), (_) {
      unawaited(_renderAndPushNotifVizFrame());
    });
  }

  Future<void> _renderAndPushNotifVizFrame() async {
    final track = _currentTrack;
    if (track == null ||
        !_player.playing ||
        _isLoading ||
        _notifVizMode == 'off' ||
        _tryingPlaybackCandidates ||
        _notifFrameBusy) {
      return;
    }
    _notifFrameBusy = true;
    try {
      bool screenInteractive = _isAppForeground;
      if (!screenInteractive) {
        try {
          screenInteractive =
              await _nativeChannel.invokeMethod<bool>('isScreenInteractive') ?? true;
        } on MissingPluginException {
          screenInteractive = true;
        } catch (_) {
          screenInteractive = true;
        }
      }
      if (!screenInteractive) return;
      final posSec = _player.position.inMilliseconds / 1000.0;
      final uri = await _notifViz.renderToFileUri(
        track: track,
        configuredMode: _notifVizMode,
        positionSec: posSec,
        hasActiveLyric: _notifLyricsEnabled &&
            _lastNotifLyricText != null &&
            _lastNotifLyricText!.isNotEmpty,
      );
      if (uri == null || _currentTrack?.id != track.id || _notifVizMode == 'off') {
        return;
      }
      _lastNotifArtUri = uri;
      _pushCurrentTrackMediaItem();
    } catch (_) {
    } finally {
      _notifFrameBusy = false;
    }
  }

  Future<void> toggleCurrentTrackFavorite() async {
    final track = _currentTrack;
    if (track == null || track.id.isEmpty) return;
    try {
      await _storage.toggleFavorite(track);
    } catch (_) {
      return;
    }
    _syncNotificationState();
    onFavoritesChanged?.call();
    AuthSyncService().scheduleAutoPush();
  }

  void _syncNotificationState({bool forceIdle = false}) {
    final effectivePosition =
        _player.audioSource != null ? _player.position : _pendingResumePosition;
    bool isLiked = false;
    try {
      final track = _currentTrack;
      if (track != null && track.id.isNotEmpty) {
        isLiked = _storage.isFavorite(track.id);
      }
    } catch (_) {}
    final keepAlive = !forceIdle &&
        (_isLoading ||
            _tryingPlaybackCandidates ||
            _isRecoveringPlayback ||
            _autoAdvancePending ||
            _isMixing);
    MediaNotificationBridge.updatePlaybackState(
      playing: (_isLoading || _isRecoveringPlayback || _autoAdvancePending)
          ? true
          : _player.playing,
      processingState: _player.processingState,
      isLoading: _isLoading,
      position: effectivePosition,
      bufferedPosition: _player.bufferedPosition,
      speed: _speed,
      loopMode: _player.loopMode,
      shuffleEnabled: _shuffleEnabled || _player.shuffleModeEnabled,
      queueIndex: _currentIndex >= 0 ? _currentIndex : null,
      forceIdle: forceIdle,
      keepForegroundAlive: keepAlive,
      isLiked: isLiked,
    );
  }

  void _scheduleInterruptionResumeCheck(int attempt) {
    _interruptionResumeWatch?.cancel();
    if (!_pausedByInterruption || _userManuallyPaused || _player.playing) {
      return;
    }
    if (attempt >= 4) {
      _pausedByInterruption = false;
      return;
    }
    final delayMs = attempt == 0 ? 2800 : 4000;
    _interruptionResumeWatch = Timer(Duration(milliseconds: delayMs), () async {
      if (!_pausedByInterruption || _userManuallyPaused || _player.playing) {
        return;
      }
      try {
        final env = await _nativeChannel
            .invokeMapMethod<String, dynamic>('getAudioEnvironment');
        final otherMusic = env?['isMusicActive'] == true;
        final inCall = env?['isInCall'] == true;
        if (!otherMusic && !inCall && _pausedByInterruption && !_userManuallyPaused) {
          _pausedByInterruption = false;
          await _resumeFromInterruption();
          return;
        }
      } catch (_) {}
      if (_pausedByInterruption && !_userManuallyPaused && !_player.playing) {
        _scheduleInterruptionResumeCheck(attempt + 1);
      }
    });
  }

  void _syncPlaybackHeartbeatTimer() {
    final shouldRun = _player.playing &&
        !_isLoading &&
        !_tryingPlaybackCandidates &&
        !_isRecoveringPlayback &&
        !_isMixing &&
        _currentTrack != null;
    if (!shouldRun) {
      _playbackHeartbeatTimer?.cancel();
      _playbackHeartbeatTimer = null;
      return;
    }
    if (_playbackHeartbeatTimer != null && _playbackHeartbeatTimer!.isActive) return;
    _lastHeartbeatPos = _player.position;
    _lastHeartbeatMovedAt = DateTime.now();
    _playbackHeartbeatTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!_player.playing ||
          _isLoading ||
          _tryingPlaybackCandidates ||
          _isRecoveringPlayback ||
          _isMixing ||
          _currentTrack == null) {
        return;
      }
      final pos = _player.position;
      if (pos != _lastHeartbeatPos) {
        _lastHeartbeatPos = pos;
        _lastHeartbeatMovedAt = DateTime.now();
        return;
      }
      final stalledForMs =
          DateTime.now().difference(_lastHeartbeatMovedAt).inMilliseconds;
      if (stalledForMs >= 12000 && _midTrackRecoveryCount < 2) {
        _lastHeartbeatMovedAt = DateTime.now();
        final resumePos = resolveRecoveryPosition(
          deckPosition: pos,
          lastKnownPosition: _lastKnownTrackPosition,
          sameTrack: _lastKnownTrackId == _currentTrack?.id,
        );
        unawaited(_recoverMidTrackPlayback(resumePos, reason: 'Frozen playback heartbeat'));
      }
    });
  }

  void setAppForeground(bool inForeground) {
    _isAppForeground = inForeground;
    if (inForeground) {
      unawaited(NetworkQualityService.instance.refreshNetworkProfile(force: true));
      if (_player.playing && !_isLoading && _notifVizMode != 'off') {
        unawaited(_renderAndPushNotifVizFrame());
      }
      if (_player.playing &&
          _player.processingState == ProcessingState.buffering &&
          _bufferingStallWatch == null &&
          !_tryingPlaybackCandidates &&
          !_isRecoveringPlayback) {
        final resumePos = resolveRecoveryPosition(
          deckPosition: _player.position,
          lastKnownPosition: _lastKnownTrackPosition,
          sameTrack: _lastKnownTrackId == _currentTrack?.id,
        );
        unawaited(_recoverMidTrackPlayback(resumePos, reason: 'Resumed stalled stream'));
      }
    }
  }

  Future<bool> isBatteryOptimizationIgnored() async {
    try {
      return await _nativeChannel.invokeMethod<bool>('isBatteryOptimizationIgnored') ?? true;
    } on MissingPluginException {
      return true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> requestIgnoreBatteryOptimization() async {
    try {
      return await _nativeChannel.invokeMethod<bool>('requestIgnoreBatteryOptimization') ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openBatterySettings() async {
    try {
      return await _nativeChannel.invokeMethod<bool>('openBatterySettings') ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  void _recordRecentAutoPlay(String cleanId) {
    final id = cleanId.replaceFirst('yt:', '');
    if (id.isEmpty) return;
    _recentAutoPlayedIds.remove(id);
    _recentAutoPlayedIds.add(id);
    if (_recentAutoPlayedIds.length > 60) {
      _recentAutoPlayedIds.removeRange(0, _recentAutoPlayedIds.length - 60);
    }
  }

  Set<String> _likedTrackIds() {
    try {
      return _storage.getFavorites().map((t) => t.cleanId).toSet();
    } catch (_) {
      return const {};
    }
  }

  Set<String> _likedTitleKeys() {
    try {
      return _storage
          .getFavorites()
          .map((t) => YoutubeService.normalizeTitleKey(t.title))
          .where((k) => k.isNotEmpty)
          .toSet();
    } catch (_) {
      return const {};
    }
  }

  PlaybackSession? restoreLastSession() {
    final session = _storage.getPlaybackSession();
    if (session == null) return null;
    final dur = session.durationMs > 0
        ? Duration(milliseconds: session.durationMs)
        : Duration(seconds: session.track.durationSec);
    setInitialTrack(
      session.track,
      session.queue,
      context: session.contextTitle,
      initialPosition: Duration(milliseconds: session.positionMs),
      initialDuration: dur,
    );
    _recordRecentAutoPlay(session.track.cleanId);
    return session;
  }

  Future<void> saveSessionNow() async {
    final track = _currentTrack;
    if (track == null || track.id.isEmpty) return;
    _lastSessionSaveAt = DateTime.now();
    final hasSource = _player.audioSource != null;
    final posMs = hasSource
        ? _player.position.inMilliseconds
        : _pendingResumePosition.inMilliseconds;
    final dur = _player.duration;
    final durMs = (dur != null && dur > Duration.zero)
        ? dur.inMilliseconds
        : (_pendingResumeDuration > Duration.zero
            ? _pendingResumeDuration.inMilliseconds
            : track.durationSec * 1000);
    await _storage.savePlaybackSession(
      PlaybackSession(
        track: track,
        queue: _queue.isEmpty ? [track] : _queue,
        currentIndex: _currentIndex >= 0 ? _currentIndex : 0,
        contextTitle: _contextTitle,
        positionMs: posMs,
        durationMs: durMs,
      ),
    );
  }

  void _loadSettingsFromStorage() {
    try {
      final s = _storage.getSettingsMap();
      _volume = (s['volume'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 1.0;
      _autoMixEnabled = s['automix'] != false;
      _autoMixMode = s['automixMode'] as String? ?? 'smart';
      _autoMixStyle = s['automixStyle'] as String? ?? 'smart';
      _autoMixDuration = s['automixDuration'] ?? 'auto';
      _crossfadeDuration = (s['crossfadeDuration'] as num?)?.toInt() ?? 6;
      _radioEnabled = s['radio'] != false;
      _shuffleEnabled = s['shuffle'] == true;
      _speed = (s['speed'] as num?)?.toDouble().clamp(0.5, 2.0) ?? 1.0;
      _pitchLock = s['pitchLock'] != false;
      final eqList = s['eq'] as List?;
      if (eqList != null && eqList.length == 10) {
        _eqBands = eqList.map((e) => (e as num).toDouble()).toList();
      }
      _eqPreset = s['eqPreset'] as String? ?? 'flat';
      _dj8DMode = s['dj8DMode'] as String? ?? 'off';
      _dj8DIntensity = (s['dj8DIntensity'] as num?)?.toDouble().clamp(0.4, 1.6) ?? 1.0;
      _djStereoWidth = (s['djStereoWidth'] as num?)?.toDouble().clamp(0.0, 2.5) ?? 1.0;
      _djFilter = (s['djFilter'] as num?)?.toDouble().clamp(-1.0, 1.0) ?? 0.0;
      _djBassPunch = s['djBassPunch'] == true;
      _djBassBoost = (s['djBassBoost'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.0;
      _djReverbPreset = s['djReverbPreset'] as String? ?? 'off';
      _notifLyricsEnabled = s['notifLyrics'] != false;
      final nv = s['notifViz'] as String? ?? 'random';
      _notifVizMode = NotificationVisualizerService.validModes.contains(nv) ? nv : 'random';
      NetworkQualityService.instance.setPreference(s['audioQuality'] as String? ?? 'auto');
      _preCacheCount = NetworkQualityService.normalizePreCacheCount(
        s['preCacheCount'] as num?,
      );
    } catch (_) {}
  }

  void reloadFromSyncedSettings() {
    _loadSettingsFromStorage();
    _player.setVolume(_volume).catchError((_) {});
    _applySpeedAndPitch();
    _applyHardwareDsp();
    _startOrbitLoopIfNeeded();
    if (_notifVizMode == 'off') {
      _lastNotifArtUri = null;
    }
    _syncNotifVisualizerTimer();
    _syncNotificationLyricState(_player.position, forcePush: true);
    if (_notifVizMode != 'off' && _player.playing && !_isLoading) {
      unawaited(_renderAndPushNotifVizFrame());
    }
    _scheduleQueuePreCache();
    _dspStateController.add(null);
  }

  void _handlePositionTick(Duration pos) {
    final track = _currentTrack;
    final dur = _player.duration;
    if (track == null) return;

    if (pos != _lastHeartbeatPos) {
      _lastHeartbeatPos = pos;
      _lastHeartbeatMovedAt = DateTime.now();
    }
    if (_player.playing &&
        _player.processingState == ProcessingState.ready &&
        pos > Duration.zero) {
      _lastKnownTrackId = track.id;
      _lastKnownTrackPosition = pos;
      if (shouldResetRecoveryCount(
        currentPosition: pos,
        recoveryAnchorPosition: _recoveryAnchorPosition,
      )) {
        _recoveryAnchorPosition = null;
        _midTrackRecoveryCount = 0;
      }
    }
    _syncNotificationLyricState(pos);

    final sec = pos.inSeconds;
    final now = DateTime.now();
    if (_player.playing &&
        _player.audioSource != null &&
        now.difference(_lastSessionSaveAt).inSeconds >= 4) {
      unawaited(saveSessionNow());
    }
    if (sec >= 25 && _statsRecordedForTrackId != track.id && _player.playing) {
      _statsRecordedForTrackId = track.id;
      final listenSec = dur != null && dur.inSeconds > 0 ? dur.inSeconds : track.durationSec;
      _storage.recordListening(track, seconds: listenSec > 0 ? listenSec : 30);
      AuthSyncService().scheduleAutoPush();
    }

    // AutoMix lookahead pre-buffering + safe dual-deck overlapping transition.
    // If the next track cannot be preloaded or mixed, keep playing the current
    // song cleanly to completion instead of fading out early or skipping.
    if (_autoMixEnabled &&
        _player.playing &&
        dur != null &&
        dur.inSeconds > 20 &&
        pos.inSeconds >= (dur.inSeconds * 0.72).round() &&
        _player.loopMode != LoopMode.one &&
        _autoMixFailedForTrackId != track.id) {
      final remaining = dur.inMilliseconds - pos.inMilliseconds;
      final nextIdx = _currentIndex + 1 < _queue.length
          ? _currentIndex + 1
          : (_player.loopMode == LoopMode.all && _queue.length > 1 ? 0 : -1);

      if (nextIdx == -1 && _radioEnabled && remaining <= 35000 && remaining > 0) {
        unawaited(_prefetchRadioIfNeeded());
      }

      final targetNext = (nextIdx >= 0 && nextIdx < _queue.length) ? _queue[nextIdx] : null;
      final standbyMatches = targetNext != null &&
          _standbyTrack != null &&
          _standbyTrack!.id == targetNext.id &&
          _standbyPlayer.audioSource != null;
      final standbyState = _standbyPlayer.processingState;
      final standbyReady =
          standbyMatches && standbyState == ProcessingState.ready;

      final retryCooldownOk =
          DateTime.now().difference(_lastStandbyAttemptAt).inMilliseconds >= 3500;
      final underAttemptLimit = _standbyAttemptsForTrackId != targetNext?.id ||
          _standbyAttemptCount < 2;

      if (targetNext != null &&
          remaining <= 28000 &&
          remaining > 2000 &&
          !_standbyPreloading &&
          !_isMixing &&
          !standbyMatches &&
          retryCooldownOk &&
          underAttemptLimit) {
        unawaited(_preloadStandbyDeck(nextIdx));
      }

      if (!_isMixing && !_autoMixTriggeredForTrack && targetNext != null && standbyReady) {
        final rawMixSec = _effectiveMixDurationSec(dur.inSeconds);
        final mixSec = math.min(rawMixSec, math.max(2, (dur.inSeconds * 0.22).floor()));
        if (remaining > 2000 && remaining <= mixSec * 1000) {
          _autoMixTriggeredForTrack = true;
          unawaited(_performDualDeckMix(mixSec, nextIdx, targetNext));
        }
      }
    }
  }

  List<String> _collectAltSeedIds(Track seed) {
    final seeds = <String>[];
    final seenIds = <String>{seed.cleanId};
    final seenArtists = <String>{};
    final seedArtistKey = YoutubeService.primaryArtistKey(seed.artist);
    if (seedArtistKey.isNotEmpty) seenArtists.add(seedArtistKey);

    void consider(Track t) {
      final cid = t.cleanId;
      if (cid.isEmpty || cid.startsWith('saavn:') || seenIds.contains(cid)) return;
      final aKey = YoutubeService.primaryArtistKey(t.artist);
      if (aKey.isNotEmpty && seenArtists.contains(aKey) && seeds.length >= 2) return;
      seenIds.add(cid);
      if (aKey.isNotEmpty) seenArtists.add(aKey);
      seeds.add(cid);
    }

    for (int i = _queue.length - 1; i >= 0 && seeds.length < 5; i--) {
      consider(_queue[i]);
    }
    try {
      for (final fav in _storage.getFavorites()) {
        if (seeds.length >= 6) break;
        consider(fav);
      }
    } catch (_) {}
    return seeds;
  }

  Future<bool> _prefetchRadioIfNeeded({bool force = false}) async {
    final seed = _currentTrack ?? (_queue.isNotEmpty ? _queue.last : null);
    if (seed == null || !_radioEnabled) return false;
    if (_radioFetchFuture != null) return await _radioFetchFuture!;

    final fetchKey = '${seed.cleanId}:$_currentIndex:${_queue.length}';
    final now = DateTime.now();
    if (!force &&
        fetchKey == _lastRadioFetchKey &&
        now.difference(_lastRadioFetchAt).inSeconds < 7) {
      return false;
    }

    _lastRadioFetchKey = fetchKey;
    _lastRadioFetchAt = now;

    final future = () async {
      try {
        final tailTrack = _queue.isNotEmpty ? _queue.last : seed;
        final excludeIds = <String>{
          ..._recentAutoPlayedIds,
          ..._queue.map((q) => q.cleanId),
          seed.cleanId,
        };
        final excludeTitleKeys = _queue
            .skip(math.max(0, _queue.length - 25))
            .map((q) => YoutubeService.normalizeTitleKey(q.title))
            .where((k) => k.isNotEmpty)
            .toSet();
        final recentArtists = _queue
            .skip(math.max(0, _queue.length - 6))
            .map((q) => q.artist)
            .where((a) => a.isNotEmpty)
            .toList();
        final altSeedIds = _collectAltSeedIds(seed);

        final radioTracks = await _yt.getRadio(
          seed.cleanId,
          title: seed.title,
          artist: seed.artist,
          prevTrack: tailTrack,
          altSeedIds: altSeedIds,
          recentArtists: recentArtists,
          excludeIds: excludeIds,
          excludeTitleKeys: excludeTitleKeys,
          likedIds: _likedTrackIds(),
          likedTitleKeys: _likedTitleKeys(),
          limit: 25,
        );

        var newTracks = radioTracks
            .where((r) => !_queue.any((q) => q.cleanId == r.cleanId))
            .toList();

        // Marathon relaxation if every candidate matched an earlier queue item
        if (newTracks.isEmpty && radioTracks.isNotEmpty) {
          final tailIds = _queue
              .skip(math.max(0, _queue.length - 15))
              .map((q) => q.cleanId)
              .toSet();
          newTracks = radioTracks
              .where((r) => !tailIds.contains(r.cleanId))
              .toList();
        }

        if (newTracks.isEmpty) return false;

        final diversified = YoutubeService.diversifyTracks(
          newTracks,
          prevTrack: tailTrack,
          recentArtists: recentArtists,
        );
        _queue.addAll(diversified);
        _emitQueueChanged();
        _scheduleQueuePreCache();
        if (_currentTrack != null) {
          MediaNotificationBridge.updateNowPlaying(
            track: _currentTrack!,
            contextTitle: _contextTitle,
            queue: _queue,
            currentIndex: _currentIndex >= 0 ? _currentIndex : 0,
            duration: _player.duration,
          );
        }
        return true;
      } catch (_) {
        return false;
      } finally {
        _radioFetchFuture = null;
      }
    }();

    _radioFetchFuture = future;
    return await future;
  }

  static bool _isAudioOnlyUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('mime=audio') ||
        RegExp(r'(?:[?&]|%26)itag=(?:139|140|141|249|250|251)(?:[&%]|$)')
            .hasMatch(lower);
  }

  /// Resolves ordered remote stream URLs for [track] under [quality] ('low'|'medium'|'high').
  Future<List<String>> _resolveRemoteUrlsForTrack(
    Track track, {
    required String quality,
    bool forPreCache = false,
  }) async {
    final candidateUrls = <String>[];
    if (track.id.startsWith('saavn:')) {
      final s = await _saavn
          .resolveStream(
            track.title,
            track.artist,
            directSongId: track.id,
            expectedDurationSec: track.durationSec,
            quality: quality,
          )
          .timeout(const Duration(seconds: 4), onTimeout: () => null);
      if (s != null && s.url.isNotEmpty) candidateUrls.add(s.url);
      return candidateUrls;
    }

    // Start JioSaavn in parallel for interactive playback (matches Desktop ytm.js)
    // so bot-blocked YouTube tracks fail over in under a second instead of stalling.
    final saavnFuture = forPreCache
        ? null
        : _saavn
            .resolveStream(
              track.title,
              track.artist,
              expectedDurationSec: track.durationSec,
              quality: quality,
            )
            .timeout(const Duration(milliseconds: 3500), onTimeout: () => null)
            .catchError((_) => null);

    final cands = await _yt.resolveStreamCandidates(
      track.cleanId,
      quality: quality,
    );
    final preferCompactAudio = quality == 'low' || quality == 'medium';

    Future<String?> registerProxyForUrl(String url) async {
      if (forPreCache || !url.contains('googlevideo.com')) return null;
      try {
        final meta = _yt.lookupCachedFormatMeta(track.cleanId, url);
        if (_isAudioOnlyUrl(url) && meta != null && meta.totalBytes > 0) {
          return await LocalAudioProxy().registerBounded(
            url: url,
            totalBytes: meta.totalBytes,
            contentType: meta.contentType,
          );
        }
        return await LocalAudioProxy().registerDirect(
          url,
          contentType: meta?.contentType,
        );
      } catch (_) {
        return null;
      }
    }

    void addUnique(String? url) {
      if (url != null && url.isNotEmpty && !candidateUrls.contains(url)) {
        candidateUrls.add(url);
      }
    }

    if (preferCompactAudio) {
      final audioOnly = cands.where(_isAudioOnlyUrl).toList();
      final muxed = cands.where((u) => !_isAudioOnlyUrl(u)).toList();

      if (!forPreCache) {
        for (final u in audioOnly) {
          addUnique(await registerProxyForUrl(u));
        }
      }
      for (final u in audioOnly) {
        addUnique(u);
      }

      if (audioOnly.isEmpty) {
        final bounded = await _yt
            .resolveBoundedAudioCandidate(track.cleanId, quality: quality)
            .timeout(const Duration(seconds: 4), onTimeout: () => null);
        if (bounded != null && bounded.url.isNotEmpty) {
          try {
            addUnique(
              await LocalAudioProxy().registerBounded(
                url: bounded.url,
                totalBytes: bounded.totalBytes,
                contentType: bounded.contentType,
              ),
            );
          } catch (_) {}
        }
      }

      if (!forPreCache) {
        for (final u in muxed) {
          addUnique(await registerProxyForUrl(u));
        }
      }
      for (final u in muxed) {
        addUnique(u);
      }
    } else {
      if (!forPreCache) {
        for (final u in cands) {
          addUnique(await registerProxyForUrl(u));
        }
      }
      for (final u in cands) {
        addUnique(u);
      }
      if (candidateUrls.isEmpty) {
        final bounded = await _yt
            .resolveBoundedAudioCandidate(track.cleanId, quality: quality)
            .timeout(const Duration(seconds: 4), onTimeout: () => null);
        if (bounded != null && bounded.url.isNotEmpty) {
          try {
            addUnique(
              await LocalAudioProxy().registerBounded(
                url: bounded.url,
                totalBytes: bounded.totalBytes,
                contentType: bounded.contentType,
              ),
            );
          } catch (_) {}
        }
      }
    }

    // Prefer a verified JioSaavn Akamai CDN stream when available (matches the
    // resilient playback pipeline and avoids YouTube's ~1 MB non-PoToken cutoff).
    final saavn = saavnFuture != null
        ? await (candidateUrls.isEmpty
            ? saavnFuture
            : saavnFuture.timeout(
                const Duration(milliseconds: 1400),
                onTimeout: () => null,
              ))
        : (candidateUrls.isEmpty
            ? await _saavn
                .resolveStream(
                  track.title,
                  track.artist,
                  expectedDurationSec: track.durationSec,
                  quality: quality,
                )
                .timeout(const Duration(milliseconds: 3500), onTimeout: () => null)
                .catchError((_) => null)
            : null);
    if (saavn != null && saavn.url.isNotEmpty) {
      candidateUrls.remove(saavn.url);
      candidateUrls.insert(0, saavn.url);
    }
    return candidateUrls;
  }

  void _scheduleQueuePreCache() {
    _preCacheDebounce?.cancel();
    AudioPreCacheService.instance.cancelScheduled();
    if (_preCacheCount <= 0 || _queue.isEmpty || _currentIndex < 0) return;
    if (_player.audioSource == null && !_player.playing) return;

    final snapQueue = List<Track>.from(_queue);
    final snapIdx = _currentIndex;
    _preCacheDebounce = Timer(const Duration(milliseconds: 1400), () async {
      await NetworkQualityService.instance.refreshNetworkProfile();
      final network = NetworkQualityService.instance;
      final tier = network.effectiveTier;
      final count = NetworkQualityService.effectivePreCacheCount(
        requested: _preCacheCount,
        isConnected: network.isConnected,
        isMetered: network.isMetered,
        isCellular: network.isCellular,
        qualityTier: tier,
        recentStalls: network.recentStallCount,
        playbackBuffering: _player.processingState == ProcessingState.buffering,
      );
      if (count == 0) return;
      final downloadedIds = _storage.getDownloaded().map((t) => t.id).toSet();
      await AudioPreCacheService.instance.scheduleQueuePreCache(
        queue: snapQueue,
        currentIndex: snapIdx,
        count: count,
        qualityTier: tier,
        downloadedIds: downloadedIds,
        resolveUrls: (t, q) => _resolveRemoteUrlsForTrack(
          t,
          quality: q,
          forPreCache: true,
        ),
      );
    });
  }

  Future<void> _preloadStandbyDeck(int nextIdx) async {
    if (nextIdx < 0 || nextIdx >= _queue.length || _standbyPreloading || _isMixing) return;
    final nextTrack = _queue[nextIdx];
    if (_standbyAttemptsForTrackId != nextTrack.id) {
      _standbyAttemptsForTrackId = nextTrack.id;
      _standbyAttemptCount = 0;
    }
    _standbyAttemptCount++;
    _lastStandbyAttemptAt = DateTime.now();
    _standbyPreloading = true;
    try {
      await NetworkQualityService.instance.refreshNetworkProfile();
      final quality = NetworkQualityService.instance.effectiveTier;
      final mediaItem = MediaNotificationBridge.toMediaItem(nextTrack, contextTitle: _contextTitle);
      final candidateUrls = <String>[];
      final offlinePath = nextTrack.localPath ?? _storage.getDownloadedPath(nextTrack.id);
      String? preCachedPath;
      if (offlinePath != null && offlinePath.isNotEmpty && File(offlinePath).existsSync()) {
        candidateUrls.add(offlinePath);
      } else {
        final preCached = await AudioPreCacheService.instance.getCachedFile(
          nextTrack.id,
          quality,
          allowAnyCachedTier: NetworkQualityService.instance.preference == 'auto',
        );
        if (preCached != null) {
          preCachedPath = preCached.path;
          candidateUrls.add(preCached.path);
        } else {
          candidateUrls.addAll(
            await _resolveRemoteUrlsForTrack(nextTrack, quality: quality),
          );
        }
      }
      if (candidateUrls.isEmpty || _isMixing) {
        _standbyTrack = null;
        return;
      }
      final tried = <String>{};
      var loadedRemoteFallback = preCachedPath == null;
      for (var i = 0; i < candidateUrls.length; i++) {
        final url = candidateUrls[i];
        if (!tried.add(url)) continue;
        if (_isMixing) return;
        try {
          await _standbyPlayer.stop();
          await _standbyPlayer.setVolume(0.0);
          await _standbyPlayer
              .setAudioSource(
                buildAudioSource(url, mediaItem),
                initialPosition: Duration.zero,
                preload: true,
              )
              .timeout(const Duration(seconds: 10));
          final st = _standbyPlayer.processingState;
          if (st == ProcessingState.idle || st == ProcessingState.completed) {
            debugPrint('[AudioPlayerService] Standby source ended idle for ${nextTrack.title}');
            if (url == preCachedPath) {
              unawaited(AudioPreCacheService.instance.evictTrack(nextTrack.id));
              if (!loadedRemoteFallback) {
                loadedRemoteFallback = true;
                candidateUrls.addAll(
                  await _resolveRemoteUrlsForTrack(nextTrack, quality: quality),
                );
              }
            }
            continue;
          }
          _standbyTrack = nextTrack;
          return;
        } catch (e) {
          debugPrint('[AudioPlayerService] Standby candidate failed: $e');
          if (url == preCachedPath) {
            unawaited(AudioPreCacheService.instance.evictTrack(nextTrack.id));
            if (!loadedRemoteFallback) {
              loadedRemoteFallback = true;
              candidateUrls.addAll(
                await _resolveRemoteUrlsForTrack(nextTrack, quality: quality),
              );
            }
          }
        }
      }
      // Clear any failed background preload URLs/cooldowns so real playback gets fresh links.
      _yt.invalidateStream(nextTrack.id);
      _standbyTrack = null;
    } catch (e) {
      debugPrint('[AudioPlayerService] Standby preload skipped: $e');
      _standbyTrack = null;
    } finally {
      _standbyPreloading = false;
    }
  }

  int _effectiveMixDurationSec(int trackDurSec) {
    if (_autoMixDuration is int) {
      return _autoMixDuration.clamp(1, 15);
    }
    if (_autoMixMode == 'crossfade') {
      return _crossfadeDuration.clamp(1, 15);
    }
    final base = trackDurSec < 150 ? 6 : 8;
    if (_autoMixStyle == 'quick') return 3;
    if (_autoMixStyle == 'club') return math.min(12, base + 3);
    if (_autoMixStyle == 'echo') return math.min(10, base + 2);
    return base;
  }

  Future<void> _setDeckMixFilter(AudioPlayer deck, double bassCutDb, double lpfHz) async {
    try {
      final sid = deck.androidAudioSessionId;
      if (sid != null && sid > 0) {
        await _nativeChannel.invokeMethod('setDeckMixState', {
          'sessionId': sid,
          'bassCutDb': bassCutDb,
          'lpfHz': lpfHz,
        });
      }
    } catch (_) {}
  }

  Future<void> _clearDeckMixFilter(AudioPlayer deck) async {
    try {
      final sid = deck.androidAudioSessionId;
      if (sid != null && sid > 0) {
        await _nativeChannel.invokeMethod('clearDeckMixState', {'sessionId': sid});
      }
    } catch (_) {}
  }

  Future<void> _performDualDeckMix(int mixSec, int nextIdx, Track nextTrack) async {
    _mixTimer?.cancel();
    final mixId = ++_mixGeneration;
    _isMixing = true;
    _mixProgressNotifier.value = 0.0;
    _dspStateController.add(null);

    final outDeck = _player;
    final outTrack = _currentTrack;
    final inDeck = _standbyPlayer;
    bool swappedMeta = false;
    bool inDeckFailed = false;
    final bool targetWasPinned = _pinnedPlayNextCount > 0 &&
        nextIdx > _currentIndex &&
        nextIdx <= _currentIndex + _pinnedPlayNextCount;
    StreamSubscription<PlaybackEvent>? inDeckErrSub;

    Future<void> abortMixAndKeepCurrent() async {
      await inDeckErrSub?.cancel();
      inDeckErrSub = null;
      _mixTimer?.cancel();
      _isMixing = false;
      _mixProgressNotifier.value = 0.0;
      _autoMixTriggeredForTrack = false;
      _autoMixFailedForTrackId = outTrack?.id;
      _standbyTrack = null;
      _yt.invalidateStream(nextTrack.id);
      unawaited(AudioPreCacheService.instance.evictTrack(nextTrack.id));
      try {
        await inDeck.stop();
        await inDeck.setVolume(0.0);
      } catch (_) {}
      unawaited(_clearDeckMixFilter(outDeck));
      unawaited(_clearDeckMixFilter(inDeck));
      if (swappedMeta &&
          ((outDeck == _playerA && !_usingDeckA) ||
              (outDeck == _playerB && _usingDeckA))) {
        _usingDeckA = !_usingDeckA;
        if (outTrack != null) {
          _currentTrack = outTrack;
          final liveOutIdx = _queue.indexWhere((t) => identical(t, outTrack));
          _currentIndex = liveOutIdx >= 0
              ? liveOutIdx
              : math.max(0, _queue.indexOf(outTrack));
          _trackChangeController.add(_currentTrack);
        }
      }
      if (_pinnedPlayNextCountAfterMix > 0) {
        _pinnedPlayNextCount += _pinnedPlayNextCountAfterMix;
        _pinnedPlayNextCountAfterMix = 0;
      }
      try {
        await outDeck.setVolume(_volume);
      } catch (_) {}
      _syncPlaybackHeartbeatTimer();
      _syncNotificationState();
      _dspStateController.add(null);
      debugPrint('[AudioPlayerService] AutoMix aborted for ${nextTrack.title}; continuing current track cleanly');
    }

    Future<void> fallbackAfterMixFailure({required double progress}) async {
      final outEnded = outDeck.processingState == ProcessingState.completed ||
          outDeck.processingState == ProcessingState.idle;
      final inReady = inDeck.processingState == ProcessingState.ready;
      final keepCurrent = shouldAbortMixToCurrentTrack(
        inDeckFailed: inDeckFailed,
        inDeckIdle: inDeck.processingState == ProcessingState.idle ||
            inDeck.processingState == ProcessingState.completed,
        inDeckReady: inReady,
        progress: progress,
        outDeckActive: !outEnded,
        outDuration: outDeck.duration,
        outPosition: outDeck.position,
      );
      if (keepCurrent) {
        await abortMixAndKeepCurrent();
        return;
      }

      await inDeckErrSub?.cancel();
      inDeckErrSub = null;
      _mixTimer?.cancel();
      _isMixing = false;
      _mixProgressNotifier.value = 0.0;
      _autoAdvancePending = true;
      _standbyTrack = null;
      _yt.invalidateStream(nextTrack.id);
      unawaited(AudioPreCacheService.instance.evictTrack(nextTrack.id));
      try {
        await inDeck.stop();
        await inDeck.setVolume(0.0);
      } catch (_) {}
      unawaited(_clearDeckMixFilter(outDeck));
      unawaited(_clearDeckMixFilter(inDeck));
      if (swappedMeta &&
          ((outDeck == _playerA && !_usingDeckA) ||
              (outDeck == _playerB && _usingDeckA))) {
        _usingDeckA = !_usingDeckA;
        if (outTrack != null) {
          final liveOutIdx = _queue.indexWhere((t) => identical(t, outTrack));
          _currentIndex = liveOutIdx >= 0
              ? liveOutIdx
              : math.max(0, _queue.indexOf(outTrack));
        }
      }
      final liveNextIdx = _queue.indexWhere((t) => identical(t, nextTrack));
      final int resolvedNextIdx = liveNextIdx >= 0
          ? liveNextIdx
          : (_queue.isEmpty ? 0 : nextIdx.clamp(0, _queue.length - 1));
      _syncNotificationState();
      await playTrack(
        nextTrack,
        index: resolvedNextIdx,
        fadeIn: true,
        isAutoAdvance: true,
        isManuallyQueued: targetWasPinned,
        fromMixFallback: true,
      );
    }

    inDeckErrSub = inDeck.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace st) {
        inDeckFailed = true;
        debugPrint('[AudioPlayerService] Dual-deck inDeck stream error: $e');
      },
    );

    try {
      await Future.wait([
        inDeck.setLoopMode(outDeck.loopMode),
        inDeck.setShuffleModeEnabled(outDeck.shuffleModeEnabled),
        inDeck.setSpeed(_speed),
        inDeck.setPitch(_pitchLock ? 1.0 : _speed),
        inDeck.setVolume(0.0),
      ]);
      if (mixId != _mixGeneration || !_isMixing) {
        await inDeckErrSub?.cancel();
        return;
      }

      try {
        final session = await AudioSession.instance;
        await session.setActive(true);
      } catch (_) {}

      unawaited(
        inDeck.play().catchError((Object e) {
          inDeckFailed = true;
          debugPrint('[AudioPlayerService] Dual-deck inDeck play error: $e');
        }),
      );

      // Briefly confirm the incoming deck becomes ready before fading out the
      // current song, so an unmixable next track never cuts off healthy audio.
      for (var waitTick = 0; waitTick < 15; waitTick++) {
        if (mixId != _mixGeneration || !_isMixing) {
          await inDeckErrSub?.cancel();
          return;
        }
        if (inDeckFailed ||
            inDeck.processingState == ProcessingState.idle ||
            inDeck.processingState == ProcessingState.completed) {
          inDeckFailed = true;
          break;
        }
        if (inDeck.processingState == ProcessingState.ready) {
          break;
        }
        final outDur = outDeck.duration;
        if (outDur != null && (outDur - outDeck.position).inMilliseconds <= 1200) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    } catch (e) {
      debugPrint('[AudioPlayerService] Dual-deck start error: $e');
      inDeckFailed = true;
    }

    if (inDeckFailed || inDeck.processingState != ProcessingState.ready) {
      if (mixId == _mixGeneration) {
        await fallbackAfterMixFailure(progress: 0.0);
      } else {
        await inDeckErrSub?.cancel();
      }
      return;
    }

    const totalSteps = 24;
    final stepMs = math.max(55, (mixSec * 1000 / totalSteps).round());
    int step = 0;
    bool finished = false;
    bool tickBusy = false;

    _mixTimer = Timer.periodic(Duration(milliseconds: stepMs), (timer) async {
      if (finished || !_isMixing || mixId != _mixGeneration) {
        timer.cancel();
        unawaited(inDeckErrSub?.cancel() ?? Future<void>.value());
        return;
      }
      final currentT = (step / totalSteps).clamp(0.0, 1.0);
      if (inDeckFailed) {
        finished = true;
        timer.cancel();
        await fallbackAfterMixFailure(progress: currentT);
        return;
      }
      if (tickBusy) return;
      tickBusy = true;
      try {
        step++;
        final t = (step / totalSteps).clamp(0.0, 1.0);
        final outCurve = math.pow(math.cos(t * math.pi * 0.5), 0.95).toDouble();
        final inCurve = math.pow(math.sin(t * math.pi * 0.5), 0.85).toDouble();
        final boost = 1.0 + 0.08 * math.sin(t * math.pi);

        _mixProgressNotifier.value = t;
        final outVol = (_volume * outCurve * boost).clamp(0.0, 1.0);
        final inVol = (_volume * inCurve * boost).clamp(0.0, 1.0);

        try {
          await outDeck.setVolume(outVol);
          await inDeck.setVolume(inVol);
        } catch (_) {}

        // Real-time 200Hz bass-swap + LPF sweep on native Media3 PCM processor
        if (_autoMixStyle != 'quick') {
          final double outBass = t >= 0.5 ? -22.0 * ((t - 0.5) * 2.0) : 0.0;
          final double inBass = t < 0.5 ? -22.0 * (1.0 - t * 2.0) : 0.0;
          final double outLpf = t >= 0.22
              ? math.max(400.0, 18000.0 - math.pow((t - 0.22) / 0.78, 1.35) * 17600.0)
              : 22050.0;
          final double inLpf = ((_autoMixStyle == 'club' || _autoMixStyle == 'smart') && t < 0.38)
              ? 1600.0 + math.pow(t / 0.38, 1.25) * 20450.0
              : 22050.0;
          unawaited(_setDeckMixFilter(outDeck, outBass, outLpf));
          unawaited(_setDeckMixFilter(inDeck, inBass, inLpf));
        }

        if (!swappedMeta && t >= 0.5) {
          final inState = inDeck.processingState;
          if (inDeckFailed ||
              inState == ProcessingState.idle ||
              inState == ProcessingState.completed ||
              inState == ProcessingState.loading) {
            finished = true;
            timer.cancel();
            await fallbackAfterMixFailure(progress: t);
            return;
          }
          swappedMeta = true;
          _midpointHandoffCount++;
          final prevIdx = _currentIndex;
          final liveNextIdx = _queue.indexWhere((t) => identical(t, nextTrack));
          final int resolvedNextIdx = liveNextIdx >= 0
              ? liveNextIdx
              : (_queue.isEmpty ? 0 : nextIdx.clamp(0, _queue.length - 1));
          _usingDeckA = !_usingDeckA;
          _advancePinnedWindow(prevIdx, resolvedNextIdx);
          if (_pinnedPlayNextCountAfterMix > 0) {
            _pinnedPlayNextCount += _pinnedPlayNextCountAfterMix;
            _pinnedPlayNextCountAfterMix = 0;
          }
          _currentIndex = resolvedNextIdx;
          _currentTrack = nextTrack;
          _lastNotifiedDuration = null;
          _statsRecordedForTrackId = null;
          _standbyTrack = null;
          _autoMixFailedForTrackId = null;
          _recordRecentAutoPlay(nextTrack.cleanId);
          _trackChangeController.add(_currentTrack);
          _playerStateRelay.add(inDeck.playerState);
          _positionRelay.add(inDeck.position);
          _durationRelay.add(inDeck.duration);
          MediaNotificationBridge.updateNowPlaying(
            track: nextTrack,
            contextTitle: _contextTitle,
            queue: _queue,
            currentIndex: _currentIndex,
            duration: inDeck.duration,
          );
          _syncNotificationState();
          _resetAndLoadNotifLyricsAndViz(nextTrack);
          _syncNotifVisualizerTimer();
          unawaited(_applyHardwareDsp());
          _storage.addRecent(nextTrack).catchError((_) {});
          unawaited(saveSessionNow());
          _scheduleQueuePreCache();
          if (_currentIndex >= _queue.length - 1 &&
              _radioEnabled &&
              _player.loopMode == LoopMode.off) {
            unawaited(_prefetchRadioIfNeeded());
          }
        }

        if (step >= totalSteps) {
          finished = true;
          timer.cancel();
          await inDeckErrSub?.cancel();
          inDeckErrSub = null;
          if (inDeckFailed || inDeck.processingState == ProcessingState.idle) {
            await fallbackAfterMixFailure(progress: 1.0);
            return;
          }
          _isMixing = false;
          _mixProgressNotifier.value = 0.0;
          _autoMixTriggeredForTrack = false;
          try {
            await outDeck.stop();
            await outDeck.setVolume(0.0);
          } catch (_) {}
          unawaited(_clearDeckMixFilter(outDeck));
          unawaited(_clearDeckMixFilter(inDeck));
          try {
            await inDeck.setVolume(_volume);
          } catch (_) {}
          _syncPlaybackHeartbeatTimer();
          _dspStateController.add(null);
        }
      } finally {
        tickBusy = false;
      }
    });
  }

  Future<void> _fadeInPlayer() async {
    final startMixId = _mixGeneration;
    const steps = 12;
    for (int i = 1; i <= steps; i++) {
      if (_mixGeneration != startMixId) return;
      final vol = _volume * math.sin((i / steps) * math.pi / 2);
      try {
        await _player.setVolume(vol.clamp(0.0, 1.0));
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 70));
    }
    if (_mixGeneration != startMixId) return;
    try {
      await _player.setVolume(_volume);
    } catch (_) {}
    _isMixing = false;
    _autoMixTriggeredForTrack = false;
    _dspStateController.add(null);
  }

  /// Evaluates one step of an AutoMix crossfade transition (progress 0..1) and
  /// performs the metadata/theme/carousel swap strictly once when progress >= 0.5.
  bool executeMidpointHandoffStep({
    required double progress,
    required Track incomingTrack,
    required int incomingIndex,
    required bool alreadySwapped,
  }) {
    _mixProgressNotifier.value = progress.clamp(0.0, 1.0);
    if (progress < 0.5 || alreadySwapped) return alreadySwapped;
    _midpointHandoffCount++;
    _currentIndex = incomingIndex;
    _currentTrack = incomingTrack;
    _trackChangeController.add(_currentTrack);
    return true;
  }

  void setInitialTrack(
    Track track,
    List<Track> queue, {
    String context = 'Queue',
    Duration initialPosition = Duration.zero,
    Duration? initialDuration,
  }) {
    _currentTrack = track;
    _contextTitle = context;
    _queue = List.from(queue);
    _currentIndex = _queue.indexOf(track);
    if (_currentIndex == -1) _currentIndex = 0;
    _pendingResumePosition =
        initialPosition > Duration.zero ? initialPosition : Duration.zero;
    _pendingResumeDuration = (initialDuration != null && initialDuration > Duration.zero)
        ? initialDuration
        : Duration(seconds: track.durationSec);
    _lastNotifiedDuration = _pendingResumeDuration;
    _trackChangeController.add(_currentTrack);
    _emitQueueChanged();
    MediaNotificationBridge.updateNowPlaying(
      track: track,
      contextTitle: _contextTitle,
      queue: _queue,
      currentIndex: _currentIndex,
      duration: _pendingResumeDuration,
    );
    _syncNotificationState();
    _resetNotifLyricsAndVizState(track);
  }

  Future<void> setVolume(double v) async {
    _volume = v.clamp(0.0, 1.0);
    try {
      await _player.setVolume(_volume);
    } catch (_) {}
    await _storage.patchSettings({'volume': _volume});
    _dspStateController.add(null);
  }

  Future<void> setAutoMix(bool enabled) async {
    _autoMixEnabled = enabled;
    await _storage.patchSettings({'automix': enabled});
    _dspStateController.add(null);
    AuthSyncService().scheduleAutoPush();
  }

  Future<void> setAutoMixConfig({
    bool? enabled,
    String? mode,
    String? style,
    dynamic duration,
    int? crossfadeDuration,
  }) async {
    if (enabled != null) _autoMixEnabled = enabled;
    if (mode != null) _autoMixMode = mode;
    if (style != null) _autoMixStyle = style;
    if (duration != null) _autoMixDuration = duration;
    if (crossfadeDuration != null) _crossfadeDuration = crossfadeDuration.clamp(1, 15);
    await _storage.patchSettings({
      'automix': _autoMixEnabled,
      'automixMode': _autoMixMode,
      'automixStyle': _autoMixStyle,
      'automixDuration': _autoMixDuration,
      'crossfadeDuration': _crossfadeDuration,
    });
    _resetStandbyRetries();
    _dspStateController.add(null);
    AuthSyncService().scheduleAutoPush();
  }

  Future<void> setAudioQuality(String pref) async {
    NetworkQualityService.instance.setPreference(pref);
    await _storage.patchSettings({
      'audioQuality': NetworkQualityService.instance.preference,
    });
    if (!_isMixing) {
      _standbyTrack = null;
      try {
        await _standbyPlayer.stop();
      } catch (_) {}
    }
    _dspStateController.add(null);
    AuthSyncService().scheduleAutoPush();
    _scheduleQueuePreCache();
  }

  Future<void> setPreCacheCount(int count) async {
    _preCacheCount = NetworkQualityService.normalizePreCacheCount(count);
    await _storage.patchSettings({'preCacheCount': _preCacheCount});
    _dspStateController.add(null);
    AuthSyncService().scheduleAutoPush();
    if (_preCacheCount <= 0) {
      _preCacheDebounce?.cancel();
      AudioPreCacheService.instance.cancelScheduled();
    } else {
      _scheduleQueuePreCache();
    }
  }

  Future<void> clearPreCache() async {
    _preCacheDebounce?.cancel();
    await AudioPreCacheService.instance.clear();
    _dspStateController.add(null);
  }

  Future<void> setRadioEnabled(bool enabled) async {
    _radioEnabled = enabled;
    await _storage.patchSettings({'radio': enabled});
    _dspStateController.add(null);
    if (enabled && _currentIndex >= _queue.length - 1 && _currentTrack != null) {
      unawaited(_prefetchRadioIfNeeded(force: true));
    }
  }

  Future<void> setPlaybackSpeed(double speed) async {
    _speed = speed.clamp(0.5, 2.0);
    await _applySpeedAndPitch();
    await _storage.patchSettings({'speed': _speed});
    _dspStateController.add(null);
  }

  Future<void> setPitchLock(bool lock) async {
    _pitchLock = lock;
    await _applySpeedAndPitch();
    await _storage.patchSettings({'pitchLock': _pitchLock});
    _dspStateController.add(null);
  }

  Future<void> _applySpeedAndPitch() async {
    try {
      await _player.setSpeed(_speed);
      await _player.setPitch(_pitchLock ? 1.0 : _speed);
    } catch (e) {
      debugPrint('[AudioPlayerService] speed/pitch warning: $e');
    }
  }

  Future<void> setEqBand(int index, double gainDb) async {
    if (index >= 0 && index < _eqBands.length) {
      _eqBands[index] = gainDb.clamp(-12.0, 12.0);
      _eqPreset = 'custom';
      await _applyHardwareDsp();
      await _storage.patchSettings({'eq': _eqBands, 'eqPreset': 'custom'});
      _dspStateController.add(null);
      AuthSyncService().scheduleAutoPush();
    }
  }

  Future<void> setEqPreset(String preset, List<double> gains) async {
    _eqPreset = preset;
    for (int i = 0; i < _eqBands.length && i < gains.length; i++) {
      _eqBands[i] = gains[i].clamp(-12.0, 12.0);
    }
    await _applyHardwareDsp();
    await _storage.patchSettings({'eq': _eqBands, 'eqPreset': preset});
    _dspStateController.add(null);
    AuthSyncService().scheduleAutoPush();
  }

  Future<void> resetEq() async {
    await setEqPreset('flat', eqPresets['flat']!);
  }

  // ---------------- Live DJ & 8D Studio Controls ----------------
  Future<void> _syncNativeDsp() async {
    try {
      await _nativeChannel.invokeMethod('setDspConfig', {
        'orbitMode': _dj8DMode,
        'orbitIntensity': _dj8DIntensity,
        'manualAngle': _djAzimuthRad,
        'stereoWidth': _djStereoWidth,
        'djFilter': _djFilter,
        'bassPunch': _djBassPunch,
        'bassBoost': _djBassBoost,
        'reverbPreset': _djReverbPreset,
        'reverbLevel': 0.28,
      });
    } on MissingPluginException {
      // Ignored in unit/widget tests
    } catch (_) {}
  }

  Future<void> setDj8DMode(String mode) async {
    _dj8DMode = mode;
    _startOrbitLoopIfNeeded();
    await _syncNativeDsp();
    await _applyHardwareDsp();
    await _storage.patchSettings({'dj8DMode': mode});
    _dspStateController.add(null);
  }

  Future<void> setDj8DIntensity(double val) async {
    _dj8DIntensity = val.clamp(0.4, 1.6);
    await _syncNativeDsp();
    await _storage.patchSettings({'dj8DIntensity': _dj8DIntensity});
    _dspStateController.add(null);
  }

  void _setDjAzimuthInternal(double angleRad) {
    final normalized = angleRad % (2 * math.pi);
    if ((normalized - _djAzimuthRad).abs() < 1e-4) return;
    _djAzimuthRad = normalized;
    _djAzimuthNotifier.value = normalized;
  }

  void setDjAzimuthManual(double angleRad) {
    _dj8DMode = 'manual';
    _djAzimuthRad = angleRad % (2 * math.pi);
    _djAzimuthNotifier.value = _djAzimuthRad;
    _startOrbitLoopIfNeeded();
    unawaited(() async {
      try {
        await _nativeChannel.invokeMethod('setDspConfig', {
          'orbitMode': 'manual',
          'orbitIntensity': _dj8DIntensity,
          'manualAngle': _djAzimuthRad,
          'stereoWidth': _djStereoWidth,
          'djFilter': _djFilter,
          'bassPunch': _djBassPunch,
          'bassBoost': _djBassBoost,
          'reverbPreset': _djReverbPreset,
          'reverbLevel': 0.28,
        });
      } catch (_) {}
    }());
  }

  Future<void> setDjStereoWidth(double width) async {
    _djStereoWidth = width.clamp(0.0, 2.5);
    await _syncNativeDsp();
    await _applyHardwareDsp();
    await _storage.patchSettings({'djStereoWidth': _djStereoWidth});
    _dspStateController.add(null);
  }

  Future<void> setDjFilter(double val) async {
    _djFilter = val.clamp(-1.0, 1.0);
    await _syncNativeDsp();
    await _applyHardwareDsp();
    await _storage.patchSettings({'djFilter': _djFilter});
    _dspStateController.add(null);
  }

  Future<void> setDjBassPunch(bool on) async {
    _djBassPunch = on;
    await _syncNativeDsp();
    await _applyHardwareDsp();
    await _storage.patchSettings({'djBassPunch': on});
    _dspStateController.add(null);
  }

  Future<void> setDjBassBoost(double level) async {
    _djBassBoost = level.clamp(0.0, 1.0);
    await _syncNativeDsp();
    await _applyHardwareDsp();
    await _storage.patchSettings({'djBassBoost': _djBassBoost});
    _dspStateController.add(null);
  }

  Future<void> setDjReverbPreset(String preset) async {
    _djReverbPreset = preset;
    await _syncNativeDsp();
    await _applyHardwareDsp();
    await _storage.patchSettings({'djReverbPreset': preset});
    _dspStateController.add(null);
  }

  Future<void> resetDjStudio() async {
    _dj8DMode = 'off';
    _dj8DIntensity = 1.0;
    _djAzimuthRad = 0.0;
    _djAzimuthNotifier.value = 0.0;
    _djStereoWidth = 1.0;
    _djFilter = 0.0;
    _djBassPunch = false;
    _djBassBoost = 0.0;
    _djReverbPreset = 'off';
    _startOrbitLoopIfNeeded();
    await _syncNativeDsp();
    await _applyHardwareDsp();
    await _storage.patchSettings({
      'dj8DMode': 'off',
      'dj8DIntensity': 1.0,
      'djStereoWidth': 1.0,
      'djFilter': 0.0,
      'djBassPunch': false,
      'djBassBoost': 0.0,
      'djReverbPreset': 'off',
    });
    _dspStateController.add(null);
  }

  void _startOrbitLoopIfNeeded() {
    _orbitTimer?.cancel();
    if (_dj8DMode == 'off') {
      _djAzimuthRad = 0.0;
      _djAzimuthNotifier.value = 0.0;
      return;
    }
    if (_dj8DMode == 'manual') {
      return;
    }
    final periodSec = _dj8DMode == 'fast'
        ? 5.0
        : (_dj8DMode == 'ear2ear' ? 6.4 : (_dj8DMode == 'club' ? 10.0 : 16.0));
    const tickMs = 32;
    final step = (2 * math.pi) / (periodSec * 1000 / tickMs);
    var inFlight = false;
    _orbitTimer = Timer.periodic(const Duration(milliseconds: tickMs), (_) async {
      if (inFlight) return;
      inFlight = true;
      try {
        final nativeAngle = await _nativeChannel.invokeMethod<double>('getDspAzimuth');
        if (nativeAngle != null && _player.playing) {
          _setDjAzimuthInternal(nativeAngle);
        } else {
          _setDjAzimuthInternal(_djAzimuthRad + step);
        }
      } catch (_) {
        _setDjAzimuthInternal(_djAzimuthRad + step);
      } finally {
        inFlight = false;
      }
    });
  }

  /// Applies real hardware EQ + Bass Punch + DJ Filter + LoudnessEnhancer to Android AudioPipeline.
  Future<void> _applyHardwareDsp() async {
    try {
      final anyEq = _eqBands.any((g) => g.abs() > 0.05);
      await _equalizer.setEnabled(anyEq);

      if (anyEq) {
        final params = await _equalizer.parameters;
        final minDb = params.minDecibels;
        final maxDb = params.maxDecibels;
        for (final band in params.bands) {
          final freq = band.centerFrequency;
          final double targetDb = _interpolate10BandGain(freq);
          await band.setGain(targetDb.clamp(minDb, maxDb));
        }
      }

      double targetGainDb = 0.0;
      if (_djBassPunch) targetGainDb += 1.0;
      if (_djBassBoost > 0.1) targetGainDb += _djBassBoost * 1.5;

      await _loudness.setEnabled(targetGainDb > 0);
      if (targetGainDb > 0) {
        await _loudness.setTargetGain(targetGainDb);
      }
    } catch (e) {
      debugPrint('[AudioPlayerService] Hardware DSP apply note: $e');
    }
  }

  double _interpolate10BandGain(double freqHz) {
    if (freqHz <= eqFreqs.first) return _eqBands.first;
    if (freqHz >= eqFreqs.last) return _eqBands.last;
    for (int i = 0; i < eqFreqs.length - 1; i++) {
      final f1 = eqFreqs[i];
      final f2 = eqFreqs[i + 1];
      if (freqHz >= f1 && freqHz <= f2) {
        final t = (math.log(freqHz) - math.log(f1)) / (math.log(f2) - math.log(f1));
        return _eqBands[i] * (1 - t) + _eqBands[i + 1] * t;
      }
    }
    return 0.0;
  }

  int _playRequestId = 0;

  Future<bool> _startAudioSource(
    Track track,
    AudioSource audioSource,
    bool fadeIn,
    int reqId,
    String debugLabel, {
    Duration? initialPosition,
    bool isRecovery = false,
  }) async {
    if (reqId != _playRequestId) return false;
    try {
      final effectiveInitialPos =
          (initialPosition != null && initialPosition > Duration.zero)
              ? initialPosition
              : null;
      await _player.setVolume(fadeIn ? 0.05 : _volume);
      await _player
          .setAudioSource(
            audioSource,
            initialPosition: effectiveInitialPos,
            preload: true,
          )
          .timeout(const Duration(seconds: 12));
      if (reqId != _playRequestId) return false;

      if (effectiveInitialPos != null &&
          (_player.position - effectiveInitialPos).abs() >
              const Duration(seconds: 2)) {
        try {
          await _player.seek(effectiveInitialPos);
        } catch (_) {}
      }
      if (shouldRejectRecoveryReset(
        isRecovery: isRecovery,
        requestedPosition: effectiveInitialPos,
        actualPosition: _player.position,
      )) {
        debugPrint(
          '[AudioPlayerService] Rejecting recovery candidate that reset to ${_player.position.inSeconds}s (wanted ${effectiveInitialPos?.inSeconds}s): $debugLabel',
        );
        try {
          await _player.stop();
        } catch (_) {}
        return false;
      }
      _pendingResumePosition = Duration.zero;
      _pendingResumeDuration = Duration.zero;

      if (_speed != 1.0 || !_pitchLock) {
        await _applySpeedAndPitch();
      }
      _isLoading = false;
      _isRecoveringPlayback = false;
      _autoAdvancePending = false;
      _consecutiveErrors = 0;
      _dspStateController.add(null);

      // just_audio's play() Future resolves only on completion, pause, or stop.
      try {
        final session = await AudioSession.instance;
        await session.setActive(true);
      } catch (_) {}
      unawaited(
        _player.play().catchError((Object e, StackTrace st) {
          debugPrint('[AudioPlayerService] Playback error ($debugLabel): $e');
        }),
      );

      unawaited(_applyHardwareDsp());
      if (fadeIn) {
        unawaited(_fadeInPlayer());
      }
      _storage.addRecent(track).catchError((_) {});
      unawaited(saveSessionNow());
      return true;
    } catch (err) {
      debugPrint('[AudioPlayerService] Candidate failed ($err): $debugLabel');
      if (reqId == _playRequestId) {
        try {
          await _player.stop();
        } catch (_) {}
      }
      return false;
    }
  }

  Future<bool> _tryStartCandidate(
    Track track,
    String streamUrl,
    MediaItem mediaItem,
    bool fadeIn,
    int reqId, {
    Duration? initialPosition,
    bool isRecovery = false,
  }) async {
    if (reqId != _playRequestId) return false;
    final ok = await _startAudioSource(
      track,
      buildAudioSource(streamUrl, mediaItem),
      fadeIn,
      reqId,
      streamUrl,
      initialPosition: initialPosition,
      isRecovery: isRecovery,
    );
    if (ok && reqId == _playRequestId) {
      _scheduleQueuePreCache();
    }
    return ok;
  }

  Future<void> _recoverMidTrackPlayback(
    Duration resumePos, {
    required String reason,
  }) async {
    final track = _currentTrack;
    if (track == null || _tryingPlaybackCandidates) return;
    if (_recoveringTrackId != track.id) {
      _recoveringTrackId = track.id;
      _midTrackRecoveryCount = 0;
    }
    if (_midTrackRecoveryCount >= 2) return;
    _midTrackRecoveryCount++;
    _isRecoveringPlayback = true;
    final effectivePos = resolveRecoveryPosition(
      deckPosition: resumePos,
      lastKnownPosition: _lastKnownTrackPosition,
      sameTrack: _lastKnownTrackId == track.id,
    );
    _recoveryAnchorPosition = effectivePos;
    _syncNotificationState();
    debugPrint(
      '[AudioPlayerService] $reason at ${effectivePos.inSeconds}s for ${track.title} (attempt $_midTrackRecoveryCount)',
    );
    NetworkQualityService.instance.recordBufferStall();
    _yt.invalidateStream(track.id);
    unawaited(AudioPreCacheService.instance.evictTrack(track.id));
    await playTrack(
      track,
      index: _currentIndex,
      initialPosition: effectivePos > Duration.zero ? effectivePos : null,
      isAutoAdvance: true,
      isRecovery: true,
    );
  }

  Future<void> playTrack(
    Track track, {
    List<Track>? newQueue,
    int? index,
    String? contextTitle,
    bool fadeIn = false,
    bool isAutoAdvance = false,
    bool isRecovery = false,
    bool isManuallyQueued = false,
    bool fromMixFallback = false,
    Duration? initialPosition,
  }) async {
    final reqId = ++_playRequestId;
    _autoAdvancePending = false;
    _isRecoveringPlayback = isRecovery;
    _preCacheDebounce?.cancel();
    _bufferingStallWatch?.cancel();
    _bufferingStallWatch = null;
    _playbackHeartbeatTimer?.cancel();
    _playbackHeartbeatTimer = null;
    _duckRestoreWatch?.cancel();
    _interruptionResumeWatch?.cancel();
    _pausedByInterruption = false;
    _userManuallyPaused = false;
    if (!isRecovery) {
      _recoveringTrackId = track.id;
      _midTrackRecoveryCount = 0;
      _recoveryAnchorPosition = null;
      _lastKnownTrackId = track.id;
      _lastKnownTrackPosition =
          (initialPosition != null && initialPosition > Duration.zero)
              ? initialPosition
              : Duration.zero;
    }
    AudioPreCacheService.instance.cancelScheduled();
    _mixGeneration++;
    _mixTimer?.cancel();
    _autoMixTriggeredForTrack = false;
    _resetStandbyRetries();
    unawaited(_clearDeckMixFilter(_player));
    unawaited(_clearDeckMixFilter(_standbyPlayer));
    if (!fadeIn) {
      unawaited(_standbyPlayer.stop().catchError((_) {}));
    }
    _statsRecordedForTrackId = null;
    if (initialPosition == null || initialPosition <= Duration.zero) {
      _pendingResumePosition = Duration.zero;
      _pendingResumeDuration = Duration.zero;
    }
    _recordRecentAutoPlay(track.cleanId);
    if (!isAutoAdvance) {
      _consecutiveErrors = 0;
    }
    if (!fadeIn) {
      _isMixing = false;
    }
    if (contextTitle != null && contextTitle.isNotEmpty) {
      _contextTitle = contextTitle;
    }

    if (newQueue != null && newQueue.isNotEmpty) {
      _pinnedPlayNextCount = 0;
      _pinnedPlayNextCountAfterMix = 0;
      if (_shuffleEnabled && !isAutoAdvance && !isRecovery && newQueue.length > 2) {
        final chosenIdx = index != null && index >= 0 && index < newQueue.length
            ? index
            : math.max(0, newQueue.indexOf(track));
        final chosen = newQueue[chosenIdx];
        final rest = <Track>[
          for (int i = 0; i < newQueue.length; i++)
            if (i != chosenIdx) newQueue[i],
        ];
        _queue = [
          chosen,
          ...YoutubeService.diversifyTracks(rest, prevTrack: chosen),
        ];
        _currentIndex = 0;
      } else {
        _queue = List.from(newQueue);
        _currentIndex = index ?? _queue.indexOf(track);
        if (_currentIndex == -1) {
          _queue.insert(0, track);
          _currentIndex = 0;
        }
      }
      _emitQueueChanged();
    } else if (!_queue.contains(track)) {
      _pinnedPlayNextCount = 0;
      _pinnedPlayNextCountAfterMix = 0;
      _queue.add(track);
      _currentIndex = _queue.length - 1;
      _emitQueueChanged();
    } else {
      final targetIdx = index ?? _queue.indexOf(track);
      _advancePinnedWindow(_currentIndex, targetIdx);
      if (_pinnedPlayNextCountAfterMix > 0) {
        _pinnedPlayNextCount += _pinnedPlayNextCountAfterMix;
        _pinnedPlayNextCountAfterMix = 0;
      }
      _currentIndex = targetIdx;
    }

    if (!isAutoAdvance &&
        !isRecovery &&
        _radioEnabled &&
        _player.loopMode == LoopMode.off &&
        _queue.length == 1 &&
        _currentIndex >= _queue.length - 1 &&
        !_isFromSearch) {
      unawaited(_prefetchRadioIfNeeded(force: true));
    }

    _currentTrack = track;
    _lastNotifiedDuration = null;
    _isLoading = true;
    _lastError = null;
    _errorController.add(null);
    _trackChangeController.add(_currentTrack);
    MediaNotificationBridge.updateNowPlaying(
      track: track,
      contextTitle: _contextTitle,
      queue: _queue,
      currentIndex: _currentIndex,
    );
    _syncNotificationState();
    _resetAndLoadNotifLyricsAndViz(track);
    _syncNotifVisualizerTimer();
    _tryingPlaybackCandidates = true;

    try {
      final mediaItem = MediaNotificationBridge.toMediaItem(
        track,
        contextTitle: _contextTitle,
      );

      // 1. Instant offline downloaded playback if present
      final offlinePath = track.localPath ?? _storage.getDownloadedPath(track.id);
      if (offlinePath != null && offlinePath.isNotEmpty && File(offlinePath).existsSync()) {
        if (await _tryStartCandidate(
          track,
          offlinePath,
          mediaItem,
          fadeIn,
          reqId,
          initialPosition: initialPosition,
          isRecovery: isRecovery,
        )) {
          return;
        }
      }

      if (reqId != _playRequestId) return;

      await NetworkQualityService.instance
          .refreshNetworkProfile()
          .timeout(const Duration(milliseconds: 800), onTimeout: () {});
      if (reqId != _playRequestId) return;
      final activeQuality = NetworkQualityService.instance.effectiveTier;

      // 2. Instant pre-cached playback if already warmed in temp cache
      final preCached = await AudioPreCacheService.instance.getCachedFile(
        track.id,
        activeQuality,
        allowAnyCachedTier: NetworkQualityService.instance.preference == 'auto',
      );
      if (reqId != _playRequestId) return;
      if (preCached != null) {
        if (await _tryStartCandidate(
          track,
          preCached.path,
          mediaItem,
          fadeIn,
          reqId,
          initialPosition: initialPosition,
          isRecovery: isRecovery,
        )) {
          return;
        }
        unawaited(AudioPreCacheService.instance.evictTrack(track.id));
      }

      if (!isAutoAdvance || isManuallyQueued || fromMixFallback) {
        _yt.clearMissCooldown(track.id);
      }

      final tried = <String>{};

      // 3. Resolve remote stream URLs for active quality tier
      final remoteUrls = await _resolveRemoteUrlsForTrack(
        track,
        quality: activeQuality,
      );
      if (reqId != _playRequestId) return;
      for (final url in remoteUrls) {
        if (tried.contains(url)) continue;
        tried.add(url);
        if (await _tryStartCandidate(
          track,
          url,
          mediaItem,
          fadeIn,
          reqId,
          initialPosition: initialPosition,
          isRecovery: isRecovery,
        )) {
          return;
        }
      }

      // Backup JioSaavn stream if YouTube candidates failed during playback start.
      if (reqId != _playRequestId) return;
      if (!track.id.startsWith('saavn:')) {
        final backupSaavn = await _saavn
            .resolveStream(
              track.title,
              track.artist,
              expectedDurationSec: track.durationSec,
              quality: activeQuality,
            )
            .timeout(const Duration(milliseconds: 3500), onTimeout: () => null)
            .catchError((_) => null);
        if (reqId != _playRequestId) return;
        if (backupSaavn != null &&
            backupSaavn.url.isNotEmpty &&
            !tried.contains(backupSaavn.url)) {
          tried.add(backupSaavn.url);
          if (await _tryStartCandidate(
            track,
            backupSaavn.url,
            mediaItem,
            fadeIn,
            reqId,
            initialPosition: initialPosition,
            isRecovery: isRecovery,
          )) {
            return;
          }
        }
      }

      // Strictly verified alternate YouTube video retry only (never play an unrelated track)
      if (reqId != _playRequestId) return;
      final primaryArtist = track.artist.split(RegExp(r'[,&]|feat\.|ft\.', caseSensitive: false)).first.trim();
      final searchCandidates = await _yt
          .search('${track.title} $primaryArtist', limit: 5)
          .timeout(const Duration(seconds: 5), onTimeout: () => const <Track>[]);

      for (final sc in searchCandidates.take(2)) {
        if (reqId != _playRequestId) return;
        if (sc.cleanId == track.cleanId) continue;
        if (!YoutubeService.isCandidateMatch(sc, track)) continue;
        final urls = await _yt.resolveStreamCandidates(
          sc.cleanId,
          quality: activeQuality,
        );
        final altProxied = <String>[];
        for (final u in urls) {
          if (u.contains('googlevideo.com')) {
            try {
              final meta = _yt.lookupCachedFormatMeta(sc.cleanId, u);
              if (_isAudioOnlyUrl(u) && meta != null && meta.totalBytes > 0) {
                altProxied.add(
                  await LocalAudioProxy().registerBounded(
                    url: u,
                    totalBytes: meta.totalBytes,
                    contentType: meta.contentType,
                  ),
                );
              } else {
                altProxied.add(
                  await LocalAudioProxy().registerDirect(
                    u,
                    contentType: meta?.contentType,
                  ),
                );
              }
            } catch (_) {}
          }
        }
        final altPlayable = <String>[...altProxied, ...urls];
        for (final u in altPlayable) {
          if (tried.contains(u)) continue;
          tried.add(u);
          if (await _tryStartCandidate(
            track,
            u,
            mediaItem,
            fadeIn,
            reqId,
            initialPosition: initialPosition,
            isRecovery: isRecovery,
          )) {
            return;
          }
        }
        final altBounded = await _yt
            .resolveBoundedAudioCandidate(sc.cleanId, quality: activeQuality)
            .timeout(const Duration(seconds: 4), onTimeout: () => null);
        if (reqId != _playRequestId) return;
        if (altBounded != null && altBounded.url.isNotEmpty) {
          final pUrl = await LocalAudioProxy().registerBounded(
            url: altBounded.url,
            totalBytes: altBounded.totalBytes,
            contentType: altBounded.contentType,
          );
          if (reqId != _playRequestId) return;
          if (await _tryStartCandidate(
            track,
            pUrl,
            mediaItem,
            fadeIn,
            reqId,
            initialPosition: initialPosition,
            isRecovery: isRecovery,
          )) {
            return;
          }
        }
      }

      throw Exception('No playable audio stream available for "${track.title}"');
    } catch (e) {
      if (reqId != _playRequestId) return;
      debugPrint('[AudioPlayerService] Play error: $e');
      _yt.invalidateStream(track.id);
      unawaited(AudioPreCacheService.instance.evictTrack(track.id));
      try {
        await _player.stop();
      } catch (_) {}
      _isLoading = false;
      _isRecoveringPlayback = false;
      _isMixing = false;
      _consecutiveErrors++;
      _lastError = 'Could not play "${track.title}". Check network or try another track.';
      _errorController.add(_lastError);
      final canAutoSkip = shouldAutoSkipFailedPlayback(
            isAutoAdvance: isAutoAdvance,
            isRecovery: isRecovery,
            isManuallyQueued: isManuallyQueued,
            fromMixFallback: fromMixFallback,
          ) &&
          _consecutiveErrors < 3 &&
          (_currentIndex + 1 < _queue.length ||
              _radioEnabled ||
              _player.loopMode != LoopMode.off);
      if (canAutoSkip) {
        _autoAdvancePending = true;
        _syncNotificationState();
        Future<void>.delayed(const Duration(milliseconds: 450), () {
          if (reqId == _playRequestId) {
            unawaited(next(auto: true));
          }
        });
      } else {
        _autoAdvancePending = false;
        _syncNotificationState(forceIdle: true);
      }
    } finally {
      if (reqId == _playRequestId) {
        _tryingPlaybackCandidates = false;
        _isRecoveringPlayback = false;
      }
    }
  }

  bool _isFromSearch = false;

  void _advancePinnedWindow(int prevIdx, int targetIdx) {
    if (_pinnedPlayNextCount <= 0) return;
    if (prevIdx < 0) {
      _pinnedPlayNextCount = 0;
      return;
    }
    final windowEnd = prevIdx + _pinnedPlayNextCount;
    if (targetIdx > prevIdx && targetIdx <= windowEnd) {
      _pinnedPlayNextCount = math.max(0, windowEnd - targetIdx);
    } else {
      _pinnedPlayNextCount = 0;
    }
  }

  /// Plays a song picked from search with a 1-track initial queue, then populates
  /// randomized related radio asynchronously while excluding same-title variants and Liked Songs.
  Future<void> playFromSearch(
    Track track, {
    String? contextTitle,
    List<Track>? searchPool,
  }) async {
    final likedIds = _likedTrackIds();
    final likedTitles = _likedTitleKeys();
    final exclude = <String>{..._recentAutoPlayedIds, track.cleanId};

    _isFromSearch = true;
    final playFuture = playTrack(
      track,
      newQueue: [track],
      index: 0,
      contextTitle: contextTitle ?? 'Search',
    );
    _isFromSearch = false;
    final reqId = _playRequestId;

    unawaited(() async {
      try {
        var radio = await _yt.getRadio(
          track.cleanId,
          title: track.title,
          artist: track.artist,
          prevTrack: track,
          excludeIds: exclude,
          likedIds: likedIds,
          likedTitleKeys: likedTitles,
          limit: 25,
        );
        if (radio.isEmpty && searchPool != null && searchPool.length > 1) {
          radio = YoutubeService.mixRadioTracks(
            candidates: searchPool,
            seedTrack: track,
            prevTrack: track,
            excludeIds: exclude,
            likedIds: likedIds,
            likedTitleKeys: likedTitles,
            limit: 20,
          );
        }
        if (reqId != _playRequestId ||
            _currentTrack?.cleanId != track.cleanId ||
            radio.isEmpty) {
          return;
        }
        final toAdd = radio
            .where((r) => !_queue.any((q) => q.cleanId == r.cleanId))
            .toList();
        if (toAdd.isEmpty) return;
        final tailAnchor = _queue.isNotEmpty ? _queue.last : track;
        final diversified = YoutubeService.diversifyTracks(toAdd, prevTrack: tailAnchor);
        _queue.addAll(diversified);
        _emitQueueChanged();
        _scheduleQueuePreCache();
        MediaNotificationBridge.updateNowPlaying(
          track: _currentTrack!,
          contextTitle: _contextTitle,
          queue: _queue,
          currentIndex: _currentIndex >= 0 ? _currentIndex : 0,
          duration: _player.duration,
        );
        unawaited(saveSessionNow());
      } catch (_) {}
    }());

    await playFuture;
  }

  @visibleForTesting
  static List<Track> diversifyRemainingQueue({
    required List<Track> queue,
    required int currentIndex,
    int pinnedPlayNextCount = 0,
    math.Random? random,
  }) {
    if (queue.isEmpty || currentIndex < 0 || currentIndex >= queue.length - 1) {
      return List<Track>.from(queue);
    }
    final safePinned = pinnedPlayNextCount.clamp(0, queue.length - 1 - currentIndex);
    final splitAt = currentIndex + 1 + safePinned;
    final headAndPinned = queue.sublist(0, splitAt);
    final unpinnedTail = queue.sublist(splitAt);
    if (unpinnedTail.length <= 1) {
      return List<Track>.from(queue);
    }
    final anchorTrack = headAndPinned.isNotEmpty ? headAndPinned.last : null;
    final diversifiedTail = YoutubeService.diversifyTracks(
      unpinnedTail,
      prevTrack: anchorTrack,
      random: random,
    );
    return [...headAndPinned, ...diversifiedTail];
  }

  void playNextInQueue(Track track) {
    if (track.id.trim().isEmpty) return;
    _yt.clearMissCooldown(track.id);
    if (_queue.isEmpty) {
      _pinnedPlayNextCount = 0;
      _queue = [track];
      _currentIndex = 0;
      _emitQueueChanged();
      playTrack(track, isManuallyQueued: true);
      return;
    }
    final insertAt = computePlayNextInsertIndex(
      currentIndex: _currentIndex,
      queueLength: _queue.length,
      isMixing: _isMixing,
    );
    if (insertAt < _queue.length && _queue[insertAt].id == track.id) {
      _pinnedPlayNextCount = math.max(_pinnedPlayNextCount, 1);
      if (!_isMixing) _resetStandbyRetries();
      _emitQueueChanged();
      _scheduleQueuePreCache();
      return;
    }
    _queue.insert(insertAt, track);
    if (_isMixing) {
      _pinnedPlayNextCountAfterMix++;
    } else {
      _pinnedPlayNextCount++;
      _resetStandbyRetries();
    }
    _emitQueueChanged();
    _scheduleQueuePreCache();
    if (_currentTrack != null) {
      MediaNotificationBridge.updateNowPlaying(
        track: _currentTrack!,
        contextTitle: _contextTitle,
        queue: _queue,
        currentIndex: _currentIndex >= 0 ? _currentIndex : 0,
        duration: _player.duration,
      );
    }
  }

  void playNextTracksInQueue(List<Track> tracks) {
    final valid = tracks.where((t) => t.id.trim().isNotEmpty).toList();
    if (valid.isEmpty) return;
    for (final t in valid) {
      _yt.clearMissCooldown(t.id);
    }
    if (_queue.isEmpty) {
      _pinnedPlayNextCount = math.max(0, valid.length - 1);
      _queue = List<Track>.from(valid);
      _currentIndex = 0;
      _emitQueueChanged();
      playTrack(valid.first, isManuallyQueued: true);
      return;
    }
    final insertAt = computePlayNextInsertIndex(
      currentIndex: _currentIndex,
      queueLength: _queue.length,
      isMixing: _isMixing,
    );
    _queue.insertAll(insertAt, valid);
    if (_isMixing) {
      _pinnedPlayNextCountAfterMix += valid.length;
    } else {
      _pinnedPlayNextCount += valid.length;
      _resetStandbyRetries();
    }
    _emitQueueChanged();
    _scheduleQueuePreCache();
    if (_currentTrack != null) {
      MediaNotificationBridge.updateNowPlaying(
        track: _currentTrack!,
        contextTitle: _contextTitle,
        queue: _queue,
        currentIndex: _currentIndex >= 0 ? _currentIndex : 0,
        duration: _player.duration,
      );
    }
  }

  void shuffleRemaining() {
    if (_currentIndex >= _queue.length - 1) return;
    _queue = diversifyRemainingQueue(
      queue: _queue,
      currentIndex: _currentIndex,
      pinnedPlayNextCount: _pinnedPlayNextCount,
    );
    if (!_isMixing) {
      _resetStandbyRetries();
    }
    _emitQueueChanged();
    _scheduleQueuePreCache();
    if (_currentTrack != null) {
      MediaNotificationBridge.updateNowPlaying(
        track: _currentTrack!,
        contextTitle: _contextTitle,
        queue: _queue,
        currentIndex: _currentIndex >= 0 ? _currentIndex : 0,
        duration: _player.duration,
      );
    }
  }

  Future<void> cycleLoopMode() async {
    final current = _player.loopMode;
    final next = current == LoopMode.off
        ? LoopMode.all
        : (current == LoopMode.all ? LoopMode.one : LoopMode.off);
    await _player.setLoopMode(next);
    await _storage.patchSettings({
      'repeat': next == LoopMode.all ? 'all' : (next == LoopMode.one ? 'one' : 'off'),
    });
  }

  Future<void> toggleShuffle() async {
    final next = !_shuffleEnabled;
    _shuffleEnabled = next;
    await _player.setShuffleModeEnabled(next);
    await _storage.patchSettings({'shuffle': next});
    if (next) {
      shuffleRemaining();
    }
    _syncNotificationState();
    _dspStateController.add(null);
  }

  Future<void> _resumeFromInterruption() async {
    if (_userManuallyPaused || _player.playing) return;
    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
    } catch (_) {}
    unawaited(_player.setVolume(_volume).catchError((_) {}));
    unawaited(
      _player.play().catchError((Object e) {
        debugPrint('[AudioPlayerService] Interruption resume warning: $e');
      }),
    );
  }

  Future<void> resume() async {
    _pausedByInterruption = false;
    _userManuallyPaused = false;
    _interruptionResumeWatch?.cancel();
    if (_player.audioSource == null && _currentTrack != null) {
      final resumePos = _pendingResumePosition;
      await playTrack(
        _currentTrack!,
        initialPosition: resumePos > Duration.zero ? resumePos : null,
      );
    } else {
      try {
        final session = await AudioSession.instance;
        await session.setActive(true);
      } catch (_) {}
      unawaited(_player.setVolume(_volume).catchError((_) {}));
      unawaited(
        _player.play().catchError((Object e) {
          debugPrint('[AudioPlayerService] resume play error: $e');
        }),
      );
    }
  }

  Future<void> pause() async {
    _pausedByInterruption = false;
    _userManuallyPaused = true;
    _interruptionResumeWatch?.cancel();
    await _player.pause();
    await saveSessionNow();
  }

  Future<void> stop() async {
    _pausedByInterruption = false;
    _userManuallyPaused = false;
    _isRecoveringPlayback = false;
    _recoveryAnchorPosition = null;
    _lastKnownTrackId = null;
    _lastKnownTrackPosition = Duration.zero;
    _autoAdvancePending = false;
    _bufferingStallWatch?.cancel();
    _bufferingStallWatch = null;
    _playbackHeartbeatTimer?.cancel();
    _playbackHeartbeatTimer = null;
    _duckRestoreWatch?.cancel();
    _interruptionResumeWatch?.cancel();
    await saveSessionNow();
    _playRequestId++;
    _mixGeneration++;
    _mixTimer?.cancel();
    _isLoading = false;
    _isMixing = false;
    await _playerA.stop();
    await _playerB.stop();
    _standbyTrack = null;
    unawaited(_clearDeckMixFilter(_playerA));
    unawaited(_clearDeckMixFilter(_playerB));
    _dspStateController.add(null);
    _notifVizTimer?.cancel();
    _notifVizTimer = null;
    _lastNotifArtUri = null;
    _lastNotifLyricText = null;
    _lastNotifNextLyricText = null;
    _pushCurrentTrackMediaItem();
    unawaited(_notifViz.cleanupAllFrames());
    _syncNotificationState(forceIdle: true);
  }

  Future<void> stopFromNotification() => stop();

  Future<void> playQueueIndex(int index) async {
    if (index < 0 || index >= _queue.length) return;
    await playTrack(_queue[index], index: index);
  }

  Future<void> seek(Duration position) async {
    if (_player.audioSource == null && _currentTrack != null) {
      _pendingResumePosition =
          position < Duration.zero ? Duration.zero : position;
      _syncNotificationLyricState(_pendingResumePosition);
      _syncNotificationState();
      await saveSessionNow();
      return;
    }
    await _player.seek(position);
    _syncNotificationLyricState(position, forcePush: true);
    _syncNotificationState();
    unawaited(saveSessionNow());
  }

  Future<void> next({bool auto = false, bool fadeInAfter = false}) async {
    if (_queue.isEmpty) {
      _autoAdvancePending = false;
      if (auto) _syncNotificationState(forceIdle: true);
      return;
    }
    if (auto && _consecutiveErrors >= 3) {
      _autoAdvancePending = false;
      _isMixing = false;
      try {
        await _player.setVolume(_volume);
      } catch (_) {}
      _lastError = 'Stopped auto-advance after repeated stream failures.';
      _errorController.add(_lastError);
      _syncNotificationState(forceIdle: true);
      _dspStateController.add(null);
      return;
    }
    if (!auto) {
      _consecutiveErrors = 0;
    }
    int nextIdx = _currentIndex + 1;
    if (nextIdx >= _queue.length) {
      if (_radioEnabled && (_currentTrack != null || _queue.isNotEmpty)) {
        await _prefetchRadioIfNeeded(force: true);
      }
      if (nextIdx >= _queue.length) {
        if (auto && _player.loopMode == LoopMode.off) {
          _autoAdvancePending = false;
          _isMixing = false;
          _syncNotificationState(forceIdle: true);
          _dspStateController.add(null);
          return;
        }
        nextIdx = 0;
      }
    }
    final isPinned = _pinnedPlayNextCount > 0 &&
        nextIdx > _currentIndex &&
        nextIdx <= _currentIndex + _pinnedPlayNextCount;
    await playTrack(
      _queue[nextIdx],
      index: nextIdx,
      fadeIn: fadeInAfter,
      isAutoAdvance: auto,
      isManuallyQueued: isPinned,
    );
  }

  Future<void> previous() async {
    if (_queue.isEmpty) return;
    if (_player.position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    int prevIdx = _currentIndex - 1;
    if (prevIdx < 0) prevIdx = _queue.length - 1;
    await playTrack(_queue[prevIdx], index: prevIdx);
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length || newIndex < 0 || newIndex > _queue.length) {
      return;
    }
    if (oldIndex < newIndex) newIndex -= 1;
    final item = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, item);
    if (_currentTrack != null) {
      _currentIndex = _queue.indexOf(_currentTrack!);
    }
    if (!_isMixing) {
      _resetStandbyRetries();
    }
    _emitQueueChanged();
    _scheduleQueuePreCache();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;
    if (_pinnedPlayNextCount > 0 &&
        index > _currentIndex &&
        index <= _currentIndex + _pinnedPlayNextCount) {
      _pinnedPlayNextCount--;
    }
    _queue.removeAt(index);
    if (_currentTrack != null) {
      _currentIndex = _queue.indexOf(_currentTrack!);
    }
    if (!_isMixing) {
      _resetStandbyRetries();
    }
    _emitQueueChanged();
    _scheduleQueuePreCache();
  }

  void clearQueue() {
    _preCacheDebounce?.cancel();
    AudioPreCacheService.instance.cancelScheduled();
    _pinnedPlayNextCount = 0;
    _pinnedPlayNextCountAfterMix = 0;
    _queue.clear();
    _currentIndex = -1;
    _resetStandbyRetries();
    _emitQueueChanged();
  }
}
