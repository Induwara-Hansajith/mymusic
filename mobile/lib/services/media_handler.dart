import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import '../models/track.dart';
import 'thumb_cache_manager.dart';
import 'ytm_innertube_service.dart';

/// Bridges [AudioPlayerService] to Android/iOS system media notifications and lock-screen
/// controls via `audio_service`, ensuring Previous / Play-Pause / Next / Seek / Stop
/// remain active even when stream URLs are resolved one track at a time.
class MediaNotificationBridge {
  static MyMusicAudioHandler? _handler;
  static bool _initializing = false;
  static List<MediaItem>? _pendingQueueItems;
  static MediaItem? _pendingActiveItem;
  static PlaybackState? _pendingPlaybackState;

  static const String customActionToggleLike = 'toggle_like';

  static const MediaControl likeControlUnliked = MediaControl(
    androidIcon: 'drawable/ic_action_favorite_border',
    label: 'Like',
    action: MediaAction.custom,
    customAction: CustomMediaAction(name: customActionToggleLike),
  );

  static const MediaControl likeControlLiked = MediaControl(
    androidIcon: 'drawable/ic_action_favorite',
    label: 'Unlike',
    action: MediaAction.custom,
    customAction: CustomMediaAction(name: customActionToggleLike),
  );

  static VoidCallback? onPlay;
  static VoidCallback? onPause;
  static VoidCallback? onStop;
  static void Function(Duration position)? onSeek;
  static VoidCallback? onSkipToNext;
  static VoidCallback? onSkipToPrevious;
  static VoidCallback? onToggleLike;
  static void Function(int index)? onSkipToQueueItem;
  static void Function(AudioServiceRepeatMode mode)? onSetRepeatMode;
  static void Function(AudioServiceShuffleMode mode)? onSetShuffleMode;
  static bool Function()? shouldSurviveTaskRemoval;

  static MyMusicAudioHandler? get handler => _handler;
  static bool get isInitialized => _handler != null;

  @visibleForTesting
  static PlaybackState? get debugLatestPlaybackState =>
      _handler?.playbackState.valueOrNull ?? _pendingPlaybackState;

  @visibleForTesting
  static MediaItem? get debugLatestMediaItem =>
      _handler?.mediaItem.valueOrNull ?? _pendingActiveItem;

  static Future<void> init() async {
    if (_handler != null || _initializing) return;
    _initializing = true;
    try {
      final h = await AudioService.init(
        builder: () => MyMusicAudioHandler(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.induw.mymusic.channel.audio',
          androidNotificationChannelName: 'My Music Playback',
          androidNotificationChannelDescription:
              'Playback and track navigation controls for My Music',
          // AudioServiceConfig asserts `!androidNotificationOngoing || androidStopForegroundOnPause`;
          // keeping androidStopForegroundOnPause false preserves foreground priority across pauses/recovery.
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: false,
          androidNotificationIcon: 'mipmap/ic_launcher',
          androidNotificationClickStartsActivity: true,
          androidResumeOnClick: true,
          artDownscaleWidth: 256,
          artDownscaleHeight: 256,
          fastForwardInterval: Duration(seconds: 10),
          rewindInterval: Duration(seconds: 10),
        ),
        cacheManager: ThumbCacheManager(),
      );
      _handler = h;
      if (_pendingQueueItems != null && _pendingQueueItems!.isNotEmpty) {
        h.setQueueItems(_pendingQueueItems!);
      }
      if (_pendingActiveItem != null) {
        h.setActiveMediaItem(_pendingActiveItem!);
      }
      if (_pendingPlaybackState != null) {
        h.publishState(_pendingPlaybackState!);
      }
      _pendingQueueItems = null;
      _pendingActiveItem = null;
      _pendingPlaybackState = null;
    } catch (e) {
      debugPrint('[MediaNotificationBridge] AudioService.init warning: $e');
    } finally {
      _initializing = false;
    }
  }

  static MediaItem toMediaItem(
    Track track, {
    String contextTitle = 'My Music',
    Duration? duration,
    String? lyricLine,
    String? nextLyricLine,
    Uri? overrideArtUri,
  }) {
    final normalizedThumb = YtmInnertubeService.upgradeThumbUrl(track.thumb);
    final effectiveDuration = duration != null && duration > Duration.zero
        ? duration
        : (track.durationSec > 0 ? Duration(seconds: track.durationSec) : null);
    final baseAlbum = (track.album != null && track.album!.isNotEmpty)
        ? track.album!
        : contextTitle;
    final cleanLyric = lyricLine?.trim() ?? '';
    final cleanNext = nextLyricLine?.trim() ?? '';
    final hasLyric = cleanLyric.isNotEmpty;
    final subtitleText = hasLyric ? '♪ $cleanLyric' : track.artist;
    final albumText = hasLyric
        ? (cleanNext.isNotEmpty ? '${track.artist} • ♪ $cleanNext' : track.artist)
        : baseAlbum;
    final artUri = overrideArtUri ??
        (normalizedThumb.isNotEmpty ? Uri.tryParse(normalizedThumb) : null);

    return MediaItem(
      id: track.id,
      album: albumText,
      title: track.title,
      artist: subtitleText,
      displayTitle: track.title,
      displaySubtitle: subtitleText,
      displayDescription: albumText,
      duration: effectiveDuration,
      artUri: artUri,
      artHeaders: overrideArtUri != null
          ? null
          : const {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 11; Pixel 5) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Mobile Safari/537.36',
              'Referer': 'https://music.youtube.com/',
            },
    );
  }

  static void updateNowPlaying({
    required Track track,
    required String contextTitle,
    required List<Track> queue,
    required int currentIndex,
    Duration? duration,
  }) {
    final items = queue
        .map((t) => toMediaItem(
              t,
              contextTitle: contextTitle,
              duration: t.id == track.id ? duration : null,
            ))
        .toList();
    final activeItem = (currentIndex >= 0 && currentIndex < items.length)
        ? items[currentIndex]
        : toMediaItem(track, contextTitle: contextTitle, duration: duration);
    final h = _handler;
    if (h == null) {
      if (items.isNotEmpty) _pendingQueueItems = items;
      _pendingActiveItem = activeItem;
      return;
    }
    if (items.isNotEmpty) {
      h.setQueueItems(items);
    }
    h.setActiveMediaItem(activeItem);
  }

  static void updateDuration(
    Track track,
    Duration duration, {
    String contextTitle = 'My Music',
    String? lyricLine,
    String? nextLyricLine,
    Uri? overrideArtUri,
  }) {
    final item = toMediaItem(
      track,
      contextTitle: contextTitle,
      duration: duration,
      lyricLine: lyricLine,
      nextLyricLine: nextLyricLine,
      overrideArtUri: overrideArtUri,
    );
    updateActiveMediaItem(item);
  }

  static void updateActiveMediaItem(MediaItem item) {
    final h = _handler;
    if (h == null) {
      _pendingActiveItem = item;
      return;
    }
    h.setActiveMediaItem(item);
  }

  @visibleForTesting
  static PlaybackState buildPlaybackState({
    required bool playing,
    required ProcessingState processingState,
    required bool isLoading,
    required Duration position,
    required Duration bufferedPosition,
    required double speed,
    required LoopMode loopMode,
    required bool shuffleEnabled,
    int? queueIndex,
    bool forceIdle = false,
    bool keepForegroundAlive = false,
    bool isLiked = false,
  }) {
    final AudioProcessingState mappedState;
    if (forceIdle) {
      mappedState = AudioProcessingState.idle;
    } else if (isLoading || (keepForegroundAlive && processingState == ProcessingState.idle)) {
      mappedState = AudioProcessingState.loading;
    } else {
      switch (processingState) {
        case ProcessingState.idle:
          mappedState = AudioProcessingState.idle;
        case ProcessingState.loading:
          mappedState = AudioProcessingState.loading;
        case ProcessingState.buffering:
          mappedState = AudioProcessingState.buffering;
        case ProcessingState.ready:
          mappedState = AudioProcessingState.ready;
        case ProcessingState.completed:
          mappedState = AudioProcessingState.completed;
      }
    }

    final effectivePlaying = playing &&
        mappedState != AudioProcessingState.idle &&
        mappedState != AudioProcessingState.completed;

    final controls = <MediaControl>[
      MediaControl.skipToPrevious,
      effectivePlaying ? MediaControl.pause : MediaControl.play,
      MediaControl.skipToNext,
      isLiked ? likeControlLiked : likeControlUnliked,
      MediaControl.stop,
    ];

    final AudioServiceRepeatMode repeatMode;
    switch (loopMode) {
      case LoopMode.off:
        repeatMode = AudioServiceRepeatMode.none;
      case LoopMode.one:
        repeatMode = AudioServiceRepeatMode.one;
      case LoopMode.all:
        repeatMode = AudioServiceRepeatMode.all;
    }

    return PlaybackState(
      controls: controls,
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.skipToPrevious,
        MediaAction.skipToNext,
        MediaAction.playPause,
        MediaAction.stop,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: mappedState,
      playing: effectivePlaying,
      updatePosition: position,
      bufferedPosition: bufferedPosition,
      speed: speed,
      repeatMode: repeatMode,
      shuffleMode: shuffleEnabled
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
      queueIndex: queueIndex,
    );
  }

  static void updatePlaybackState({
    required bool playing,
    required ProcessingState processingState,
    required bool isLoading,
    required Duration position,
    required Duration bufferedPosition,
    required double speed,
    required LoopMode loopMode,
    required bool shuffleEnabled,
    int? queueIndex,
    bool forceIdle = false,
    bool keepForegroundAlive = false,
    bool isLiked = false,
  }) {
    final state = buildPlaybackState(
      playing: playing,
      processingState: processingState,
      isLoading: isLoading,
      position: position,
      bufferedPosition: bufferedPosition,
      speed: speed,
      loopMode: loopMode,
      shuffleEnabled: shuffleEnabled,
      queueIndex: queueIndex,
      forceIdle: forceIdle,
      keepForegroundAlive: keepForegroundAlive,
      isLiked: isLiked,
    );
    final h = _handler;
    if (h == null) {
      _pendingPlaybackState = state;
      return;
    }
    h.publishState(state);
  }
}

class MyMusicAudioHandler extends BaseAudioHandler with SeekHandler {
  void setQueueItems(List<MediaItem> items) {
    queue.add(items);
  }

  void setActiveMediaItem(MediaItem item) {
    mediaItem.add(item);
  }

  void publishState(PlaybackState state) {
    playbackState.add(state);
  }

  @override
  Future<void> play() async {
    MediaNotificationBridge.onPlay?.call();
  }

  @override
  Future<void> pause() async {
    MediaNotificationBridge.onPause?.call();
  }

  @override
  Future<void> stop() async {
    MediaNotificationBridge.onStop?.call();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    MediaNotificationBridge.onSeek?.call(position);
  }

  @override
  Future<void> skipToNext() async {
    MediaNotificationBridge.onSkipToNext?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    MediaNotificationBridge.onSkipToPrevious?.call();
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    MediaNotificationBridge.onSkipToQueueItem?.call(index);
  }

  @override
  Future<void> fastForward() async {
    final cur = playbackState.value.position;
    final dur = mediaItem.value?.duration;
    var target = cur + const Duration(seconds: 10);
    if (dur != null && target > dur) target = dur;
    MediaNotificationBridge.onSeek?.call(target);
  }

  @override
  Future<void> rewind() async {
    final cur = playbackState.value.position;
    var target = cur - const Duration(seconds: 10);
    if (target < Duration.zero) target = Duration.zero;
    MediaNotificationBridge.onSeek?.call(target);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    MediaNotificationBridge.onSetRepeatMode?.call(repeatMode);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    MediaNotificationBridge.onSetShuffleMode?.call(shuffleMode);
  }

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (name == MediaNotificationBridge.customActionToggleLike) {
      MediaNotificationBridge.onToggleLike?.call();
      return null;
    }
    return super.customAction(name, extras);
  }

  @override
  Future<void> onNotificationDeleted() async {
    await stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    final st = playbackState.value;
    final keepAlive = st.playing ||
        st.processingState == AudioProcessingState.loading ||
        st.processingState == AudioProcessingState.buffering ||
        (MediaNotificationBridge.shouldSurviveTaskRemoval?.call() ?? false);
    if (!keepAlive) {
      await stop();
    }
  }
}
