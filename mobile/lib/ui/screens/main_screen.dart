import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../models/track.dart';
import '../../models/ytm_models.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/app_update_service.dart';
import '../../services/audio_player_service.dart';
import '../../services/auth_sync_service.dart';
import '../../services/youtube_service.dart';
import '../theme.dart';
import '../widgets/aurora_backdrop.dart';
import '../widgets/now_playing_sheet.dart';
import '../widgets/thumb_image.dart';
import 'browse_screens.dart';
import 'collection_screens.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'new_screen.dart';
import 'playlist_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'wrapped_screen.dart';

class _NavRoute {
  final String view; // liked, recent, downloads, localpl, album, artist, ytplaylist, stats, settings
  final String? id;
  final String? extra;

  const _NavRoute(this.view, {this.id, this.extra});
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final AuthSyncService _auth = AuthSyncService();
  final AppUpdateService _updater = AppUpdateService();

  final List<_NavRoute> _overlayStack = [];
  bool _searchOverlayOpen = false;
  StreamSubscription<String?>? _errSub;
  bool _updateDialogOpen = false;
  Timer? _liveSearchTimer;
  YtmHomeShelf? _activeBrowseShelf;

  _NavRoute? get _currentOverlay => _overlayStack.isNotEmpty ? _overlayStack.last : null;

  @override
  void initState() {
    super.initState();
    _auth.addListener(_onAuthChanged);
    _updater.addListener(_onUpdateChanged);
    _errSub = AudioPlayerService().errorStream.listen((msg) {
      if (!mounted || msg == null || msg.isEmpty) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(msg, style: const TextStyle(color: Colors.white)),
            backgroundColor: const Color(0xFFB91C1C),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _onUpdateChanged());
  }

  void _onAuthChanged() {
    if (mounted) setState(() {});
  }

  void _onUpdateChanged() {
    if (!mounted || _updateDialogOpen) return;
    final rel = _updater.availableRelease;
    if (_updater.status == UpdateStatus.downloaded &&
        rel != null &&
        _updater.consumeReadyPromptFlag()) {
      _showReadyToInstallDialog(rel);
    } else if (_updater.status == UpdateStatus.available &&
        rel != null &&
        _updater.lastCheckManual) {
      _showAvailableUpdateDialog(rel);
    }
  }

  Future<void> _handleInstallTap() async {
    final res = await _updater.installDownloadedApk();
    if (!mounted) return;
    if (res == 'permission_needed') {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF101420),
          title: const Text('Allow App Installs', style: TextStyle(color: AppTheme.text)),
          content: const Text(
            'Android requires enabling "Allow from this source" once for My Music to install APK updates.',
            style: TextStyle(color: AppTheme.muted),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Later', style: TextStyle(color: AppTheme.muted)),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await _updater.openInstallPermissionSettings();
              },
              child: const Text('Open Settings'),
            ),
          ],
        ),
      );
    }
  }

  void _showAvailableUpdateDialog(AndroidReleaseInfo rel) {
    _updateDialogOpen = true;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101420),
        title: Text('Update v${rel.version} Available', style: const TextStyle(color: AppTheme.text)),
        content: Text(
          rel.notes.isNotEmpty ? rel.notes : 'A new release of My Music is ready.',
          maxLines: 6,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppTheme.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Later', style: TextStyle(color: AppTheme.muted)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              unawaited(_updater.startBackgroundDownload());
            },
            child: const Text('Download & Update'),
          ),
        ],
      ),
    ).whenComplete(() => _updateDialogOpen = false);
  }

  void _showReadyToInstallDialog(AndroidReleaseInfo rel) {
    _updateDialogOpen = true;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101420),
        title: Text('Update v${rel.version} Ready', style: const TextStyle(color: AppTheme.text)),
        content: const Text(
          'Downloaded in background and verified. Install the update now?',
          style: TextStyle(color: AppTheme.muted, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () {
              _updater.deferUpdate(rel.version);
              Navigator.pop(ctx);
            },
            child: const Text('Later', style: TextStyle(color: AppTheme.muted)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _handleInstallTap();
            },
            child: const Text('Install now'),
          ),
        ],
      ),
    ).whenComplete(() => _updateDialogOpen = false);
  }

  @override
  void dispose() {
    _liveSearchTimer?.cancel();
    _errSub?.cancel();
    _auth.removeListener(_onAuthChanged);
    _updater.removeListener(_onUpdateChanged);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _go(String view, {String? id, String? extra}) {
    if (view == 'home') {
      HapticFeedback.selectionClick();
      setState(() {
        _overlayStack.clear();
        _searchOverlayOpen = false;
      });
      _searchFocus.unfocus();
      return;
    }
    if (view == 'search') {
      _openSearchOverlay();
      return;
    }
    if (view == 'library') {
      unawaited(context.read<LibraryProvider>().syncFromCloud());
    }

    if (_overlayStack.isNotEmpty) {
      final top = _overlayStack.last;
      if (top.view == view && top.id == id && top.extra == extra) return;
    }
    setState(() {
      _searchOverlayOpen = false;
      _overlayStack.add(_NavRoute(view, id: id, extra: extra));
      if (_overlayStack.length > 30) _overlayStack.removeAt(0);
    });
    _searchFocus.unfocus();
  }

  void _navBack() {
    if (_searchOverlayOpen) {
      setState(() => _searchOverlayOpen = false);
      _searchFocus.unfocus();
      return;
    }
    if (_overlayStack.isNotEmpty) {
      setState(() => _overlayStack.removeLast());
    }
  }

  void _openSearchOverlay() {
    HapticFeedback.selectionClick();
    setState(() => _searchOverlayOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _submitSearch(String q) {
    _liveSearchTimer?.cancel();
    final trimmed = q.trim();
    if (trimmed.isEmpty) return;
    _searchCtrl.text = trimmed;
    context.read<SearchProvider>().executeSearch(trimmed);
  }

  void _showCreatePlaylistDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101420),
        title: const Text('New Playlist', style: TextStyle(color: AppTheme.text)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: AppTheme.text),
          decoration: const InputDecoration(
            hintText: 'Playlist name',
            hintStyle: TextStyle(color: AppTheme.muted),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.muted)),
          ),
          ElevatedButton(
            onPressed: () async {
              final name = ctrl.text.trim();
              if (name.isNotEmpty) {
                final pl = await context.read<LibraryProvider>().createPlaylist(name);
                if (ctx.mounted) Navigator.pop(ctx);
                _go('localpl', id: pl.id);
              } else {
                Navigator.pop(ctx);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Widget _buildOverlayView(_NavRoute route) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    Widget child;
    switch (route.view) {
      case 'new':
        child = NewScreen(
          embedded: true,
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
          onOpenYtPlaylist: (id) => _go('ytplaylist', id: id),
        );
        break;
      case 'library':
        child = LibraryScreen(
          embedded: true,
          onOpenPlaylist: (id) => _go('localpl', id: id),
          onNavigate: (v) => _go(v),
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
          onCreatePlaylist: _showCreatePlaylistDialog,
        );
        break;
      case 'liked':
        child = LikedSongsView(
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
        break;
      case 'recent':
        child = RecentlyPlayedView(
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
        break;
      case 'downloads':
        child = DownloadsView(
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
        break;
      case 'stats':
        child = WrappedScreen(
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
        break;
      case 'settings':
        child = const SettingsScreen();
        break;
      case 'browse':
        child = BrowseShelfView(
          shelf: _activeBrowseShelf ?? YtmHomeShelf(title: route.id ?? 'Discover'),
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
          onOpenYtPlaylist: (id) => _go('ytplaylist', id: id),
        );
        break;
      case 'album':
        child = AlbumDetailView(
          albumId: route.id ?? '',
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
        break;
      case 'artist':
        child = ArtistDetailView(
          artistId: route.id ?? '',
          fallbackName: route.extra,
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
          onOpenYtPlaylist: (id) => _go('ytplaylist', id: id),
        );
        break;
      case 'ytplaylist':
        child = YtPlaylistDetailView(
          playlistId: route.id ?? '',
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
        break;
      case 'localpl':
        final pls = context.watch<LibraryProvider>().playlists;
        final match = pls.where((p) => p.id == route.id).toList();
        if (match.isEmpty) {
          child = const Center(
            child: Text('Playlist not found.', style: TextStyle(color: AppTheme.muted)),
          );
        } else {
          child = PlaylistScreen(
            playlist: match.first,
            embedded: true,
            onDeleted: _navBack,
            onOpenAlbum: (id) => _go('album', id: id),
            onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
          );
        }
        break;
      default:
        child = const SizedBox.shrink();
    }

    final isLight = context.watch<ThemeProvider>().isLightMode;
    return Material(
      color: AppTheme.canvasBg(isLight),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: AppTheme.textPrimary(isLight),
                      size: 19,
                    ),
                    onPressed: _navBack,
                  ),
                  Text(
                    route.view.toUpperCase(),
                    style: TextStyle(
                      color: AppTheme.textMuted(isLight),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: 92 + bottomPad),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openNowPlayingSheet({int initialTab = 0}) async {
    final player = context.read<PlayerProvider>();
    final library = context.read<LibraryProvider>();
    if (player.currentTrack == null) {
      final seedQueue = _fallbackPlayQueue(library);
      if (seedQueue.isEmpty) return;
      unawaited(
        player.playTrack(
          seedQueue.first,
          queue: seedQueue,
          index: 0,
          contextTitle: library.isOfflineFilter ? 'Offline Library' : 'Quick Play',
        ),
      );
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => NowPlayingSheet(initialTab: initialTab),
    );
  }

  List<Track> _fallbackPlayQueue(LibraryProvider library) {
    if (library.isOfflineFilter) return library.downloaded;
    if (library.recents.isNotEmpty) return library.recents;
    if (library.favorites.isNotEmpty) return library.favorites;
    return YoutubeService.getCuratedTopHits();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final library = context.watch<LibraryProvider>();
    final accent = theme.accent;
    final isLight = theme.isLightMode;
    final lowRes = library.lowResourceMode;
    final overlay = _currentOverlay;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _navBack();
      },
      child: Scaffold(
        backgroundColor: isLight ? AppTheme.lightBg : const Color(0xFF0A0B0F),
        resizeToAvoidBottomInset: false,
        body: AuroraBackdrop(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Primary Home Window (edge-to-edge under native top status bar)
              HomeScreen(
                onNavigate: (v) => _go(v),
                onOpenAlbum: (id) => _go('album', id: id),
                onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
                onOpenYtPlaylist: (id) => _go('ytplaylist', id: id),
                onOpenBrowseShelf: (shelf) {
                  _activeBrowseShelf = shelf;
                  _go('browse', id: shelf.title);
                },
              ),

              if (overlay != null) Positioned.fill(child: _buildOverlayView(overlay)),

              // Floating Translucent 5-Button Playback Control Capsule (sole bottom anchor)
              Positioned(
                left: 16,
                right: 16,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FloatingPlaybackCapsule(
                      onOpenNowPlaying: () => _openNowPlayingSheet(initialTab: 0),
                      onOpenQueue: () => _openNowPlayingSheet(initialTab: 2),
                      onPlayFallback: () {
                        final player = context.read<PlayerProvider>();
                        final q = _fallbackPlayQueue(library);
                        if (q.isEmpty) return;
                        unawaited(
                          player.playTrack(
                            q.first,
                            queue: q,
                            index: 0,
                            contextTitle: library.isOfflineFilter ? 'Offline Library' : 'Quick Play',
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),

              // Full-Screen Frosted Search Overlay
              if (_searchOverlayOpen)
                Positioned.fill(
                  child: _buildFullScreenSearchOverlay(
                    accent: accent,
                    isLight: isLight,
                    lowRes: lowRes,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFullScreenSearchOverlay({
    required Color accent,
    required bool isLight,
    required bool lowRes,
  }) {
    final search = context.watch<SearchProvider>();
    final library = context.watch<LibraryProvider>();
    final player = context.read<PlayerProvider>();
    final q = _searchCtrl.text.trim().toLowerCase();
    final offlineMatches = library.downloaded
        .where((t) =>
            q.isEmpty ||
            t.title.toLowerCase().contains(q) ||
            t.artist.toLowerCase().contains(q))
        .take(4)
        .toList();

    Widget content = Material(
      color: (isLight ? AppTheme.lightBg : AppTheme.bg).withValues(alpha: 0.86),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 44,
                      decoration: AppTheme.liquidGlassDecoration(
                        borderRadius: 999,
                        isLight: isLight,
                        borderColor: accent.withValues(alpha: 0.55),
                      ),
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          Icon(Icons.search_rounded, color: accent, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              focusNode: _searchFocus,
                              style: TextStyle(
                                color: AppTheme.textPrimary(isLight),
                                fontSize: 14.5,
                              ),
                              textInputAction: TextInputAction.search,
                              onChanged: (v) {
                                search.onQueryChanged(v);
                                _liveSearchTimer?.cancel();
                                final trimmed = v.trim();
                                if (trimmed.length >= 2) {
                                  _liveSearchTimer = Timer(
                                    const Duration(milliseconds: 350),
                                    () {
                                      if (mounted && _searchCtrl.text.trim() == trimmed) {
                                        search.executeSearch(trimmed);
                                      }
                                    },
                                  );
                                }
                                setState(() {});
                              },
                              onSubmitted: _submitSearch,
                              decoration: InputDecoration(
                                hintText: 'Search songs, offline tracks, playlists…',
                                hintStyle: TextStyle(
                                  color: AppTheme.textMuted(isLight),
                                  fontSize: 13.5,
                                ),
                                border: InputBorder.none,
                                isDense: true,
                              ),
                            ),
                          ),
                          if (_searchCtrl.text.isNotEmpty)
                            IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                color: AppTheme.textMuted(isLight),
                                size: 18,
                              ),
                              onPressed: () {
                                _searchCtrl.clear();
                                search.clear();
                                setState(() {});
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      setState(() => _searchOverlayOpen = false);
                      _searchFocus.unfocus();
                    },
                    child: Text(
                      'Done',
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (offlineMatches.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'OFFLINE IN MUSIC/MY MUSIC',
                    style: TextStyle(
                      color: AppTheme.textMuted(isLight),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 62,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: offlineMatches.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final t = offlineMatches[i];
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        setState(() => _searchOverlayOpen = false);
                        unawaited(
                          player.playTrack(
                            t,
                            queue: offlineMatches,
                            index: i,
                            contextTitle: 'Offline Search',
                          ),
                        );
                      },
                      child: Container(
                        width: 210,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBg(isLight),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.borderSubtle(isLight)),
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: ThumbImage(url: t.thumb, size: 42),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    t.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppTheme.textPrimary(isLight),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    t.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppTheme.textMuted(isLight),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            Expanded(
              child: SearchScreen(
                onOpenAlbum: (id) => _go('album', id: id),
                onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
                onOpenYtPlaylist: (id) => _go('ytplaylist', id: id),
              ),
            ),
          ],
        ),
      ),
    );

    if (lowRes) return content;
    return BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
      child: content,
    );
  }
}

class FloatingPlaybackCapsule extends StatelessWidget {
  final VoidCallback onOpenNowPlaying;
  final VoidCallback onOpenQueue;
  final VoidCallback onPlayFallback;

  const FloatingPlaybackCapsule({
    super.key,
    required this.onOpenNowPlaying,
    required this.onOpenQueue,
    required this.onPlayFallback,
  });

  @override
  Widget build(BuildContext context) {
    final hasTrack = context.select<PlayerProvider, bool>((p) => p.currentTrack != null);
    final isPlaying = context.select<PlayerProvider, bool>((p) => p.isPlaying);
    final isLoading = context.select<PlayerProvider, bool>((p) => p.isLoading);
    final shuffleEnabled = context.select<PlayerProvider, bool>((p) => p.shuffleEnabled);
    final isLight = context.select<ThemeProvider, bool>((t) => t.isLightMode);
    final accent = context.select<ThemeProvider, Color>((t) => t.accent);
    final player = context.read<PlayerProvider>();

    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final playFill = isLight ? const Color(0xFF0F172A) : Colors.white;
    final playInk = isLight ? Colors.white : const Color(0xFF0A0B0F);

    return RepaintBoundary(
      key: const Key('floating_playback_capsule'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpenNowPlaying,
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) < -180) {
            onOpenNowPlaying();
          }
        },
        child: Container(
          height: 68,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isLight ? 0.14 : 0.45),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: isLight
                      ? const Color(0xCCFFFFFF)
                      : const Color(0x8E14161D),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isLight
                        ? Colors.black.withValues(alpha: 0.08)
                        : Colors.white.withValues(alpha: 0.14),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      key: const Key('capsule_shuffle_btn'),
                      tooltip: 'Shuffle',
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: Icon(
                        Icons.shuffle_rounded,
                        size: 22,
                        color: shuffleEnabled ? accent : fg.withValues(alpha: 0.88),
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        unawaited(player.toggleShuffle());
                      },
                    ),
                    IconButton(
                      key: const Key('capsule_prev_btn'),
                      tooltip: 'Previous Track',
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: Icon(
                        Icons.skip_previous_rounded,
                        size: 27,
                        color: fg,
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        unawaited(player.previous());
                      },
                    ),
                    GestureDetector(
                      key: const Key('capsule_play_btn'),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        if (hasTrack) {
                          unawaited(player.togglePlay());
                        } else {
                          onPlayFallback();
                        }
                      },
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: playFill,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.28),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Center(
                          child: isLoading
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: playInk,
                                  ),
                                )
                              : Icon(
                                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  color: playInk,
                                  size: 29,
                                ),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('capsule_next_btn'),
                      tooltip: 'Next Track',
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: Icon(
                        Icons.skip_next_rounded,
                        size: 27,
                        color: fg,
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        unawaited(player.next());
                      },
                    ),
                    IconButton(
                      key: const Key('capsule_queue_btn'),
                      tooltip: 'Queue & Up Next',
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: Icon(
                        Icons.queue_music_rounded,
                        size: 23,
                        color: fg.withValues(alpha: 0.90),
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        onOpenQueue();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
