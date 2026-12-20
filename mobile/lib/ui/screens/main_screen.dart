import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../models/ytm_models.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/app_update_service.dart';
import '../../services/audio_player_service.dart';
import '../../services/auth_sync_service.dart';
import '../theme.dart';
import '../widgets/aurora_backdrop.dart';
import '../widgets/mini_player.dart';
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
  static const int _tabHome = 0;
  static const int _tabNew = 1;
  static const int _tabLibrary = 2;

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final AuthSyncService _auth = AuthSyncService();
  final AppUpdateService _updater = AppUpdateService();

  int _activeTab = _tabHome;
  final List<List<_NavRoute>> _tabStacks = [[], [], []];
  bool _searchOverlayOpen = false;
  StreamSubscription<String?>? _errSub;
  bool _updateDialogOpen = false;
  Timer? _liveSearchTimer;
  YtmHomeShelf? _activeBrowseShelf;

  _NavRoute? get _currentOverlay {
    final stack = _tabStacks[_activeTab];
    return stack.isNotEmpty ? stack.last : null;
  }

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

  void _selectTab(int index, {bool popToRoot = false}) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_activeTab == index || popToRoot) {
        _tabStacks[index].clear();
      }
      _activeTab = index;
      _searchOverlayOpen = false;
    });
    _searchFocus.unfocus();
    if (index == _tabLibrary) {
      unawaited(context.read<LibraryProvider>().syncFromCloud());
    }
  }

  void _go(String view, {String? id, String? extra}) {
    if (view == 'home') {
      _selectTab(_tabHome, popToRoot: true);
      return;
    }
    if (view == 'new') {
      _selectTab(_tabNew, popToRoot: true);
      return;
    }
    if (view == 'library') {
      _selectTab(_tabLibrary, popToRoot: true);
      return;
    }
    if (view == 'search') {
      _openSearchOverlay();
      return;
    }

    final stack = _tabStacks[_activeTab];
    if (stack.isNotEmpty) {
      final top = stack.last;
      if (top.view == view && top.id == id && top.extra == extra) return;
    }
    setState(() {
      _searchOverlayOpen = false;
      stack.add(_NavRoute(view, id: id, extra: extra));
      if (stack.length > 30) stack.removeAt(0);
    });
    _searchFocus.unfocus();
  }

  void _navBack() {
    if (_searchOverlayOpen) {
      setState(() => _searchOverlayOpen = false);
      _searchFocus.unfocus();
      return;
    }
    final stack = _tabStacks[_activeTab];
    if (stack.isNotEmpty) {
      setState(() => stack.removeLast());
      return;
    }
    if (_activeTab != _tabHome) {
      setState(() => _activeTab = _tabHome);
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
    _searchFocus.unfocus();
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
                padding: EdgeInsets.only(bottom: 148 + bottomPad),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.select<ThemeProvider, Color>((t) => t.accent);
    final isLight = context.select<ThemeProvider, bool>((t) => t.isLightMode);

    final overlay = _currentOverlay;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _navBack();
      },
      child: Scaffold(
        backgroundColor: AppTheme.canvasBg(isLight),
        resizeToAvoidBottomInset: false,
        body: AuroraBackdrop(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Primary 3-Tab Content (Home bleeds behind top status bar!)
              IndexedStack(
                index: _activeTab,
                children: [
                  RepaintBoundary(
                    child: HomeScreen(
                      onNavigate: (v) => _go(v),
                      onOpenAlbum: (id) => _go('album', id: id),
                      onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
                      onOpenYtPlaylist: (id) => _go('ytplaylist', id: id),
                      onOpenBrowseShelf: (shelf) {
                        _activeBrowseShelf = shelf;
                        _go('browse', id: shelf.title);
                      },
                    ),
                  ),
                  RepaintBoundary(
                    child: NewScreen(
                      onOpenAlbum: (id) => _go('album', id: id),
                      onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
                      onOpenYtPlaylist: (id) => _go('ytplaylist', id: id),
                    ),
                  ),
                  RepaintBoundary(
                    child: LibraryScreen(
                      onOpenPlaylist: (id) => _go('localpl', id: id),
                      onNavigate: (v) => _go(v),
                      onOpenAlbum: (id) => _go('album', id: id),
                      onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
                      onCreatePlaylist: _showCreatePlaylistDialog,
                    ),
                  ),
                ],
              ),

              Positioned.fill(
                child: RepaintBoundary(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: overlay != null
                        ? KeyedSubtree(
                            key: ValueKey('ov_${overlay.view}_${overlay.id ?? ''}'),
                            child: _buildOverlayView(overlay),
                          )
                        : const SizedBox.shrink(key: ValueKey('ov_none')),
                  ),
                ),
              ),

              // Full-Screen Frosted Search Overlay (below MiniPlayer & bottom dock)
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: _searchOverlayOpen
                      ? KeyedSubtree(
                          key: const ValueKey('search_ov_open'),
                          child: _buildFullScreenSearchOverlay(
                            accent: accent,
                            isLight: isLight,
                          ),
                        )
                      : const SizedBox.shrink(key: ValueKey('search_ov_closed')),
                ),
              ),

              // Floating Bottom Overlays: MiniPlayer Capsule + 3-Tab Bar + Detached Search Circle
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const MiniPlayer(includeBottomSafeArea: false),
                    const SizedBox(height: 6),
                    _buildBottomAppleBar(
                      accent: accent,
                      isLight: isLight,
                      hasOverlay: overlay != null || _searchOverlayOpen,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomAppleBar({
    required Color accent,
    required bool isLight,
    required bool hasOverlay,
  }) {
    final contrastInk = AppTheme.contrastInkFor(accent);
    final items = <(int, IconData, IconData, String)>[
      (_tabHome, Icons.home_outlined, Icons.home_rounded, 'Home'),
      (_tabNew, Icons.auto_awesome_outlined, Icons.auto_awesome_rounded, 'New'),
      (_tabLibrary, Icons.library_music_outlined, Icons.library_music_rounded, 'Library'),
    ];

    final navRow = SizedBox(
      height: 58,
      child: Row(
        children: items.map((item) {
          final idx = item.$1;
          final active = !hasOverlay && _activeTab == idx;
          return Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(26),
              onTap: () => _selectTab(idx),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    color: active ? accent.withValues(alpha: isLight ? 0.20 : 0.28) : Colors.transparent,
                    borderRadius: BorderRadius.circular(22),
                    border: active
                        ? Border.all(color: accent.withValues(alpha: 0.45))
                        : null,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        active ? item.$3 : item.$2,
                        color: active ? accent : AppTheme.textMuted(isLight),
                        size: 20,
                      ),
                      const SizedBox(height: 1),
                      Text(
                        item.$4,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: active ? AppTheme.textPrimary(isLight) : AppTheme.textMuted(isLight),
                          fontSize: 10.5,
                          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );

    final searchCircle = GestureDetector(
      key: const Key('detached_search_button'),
      onTap: _openSearchOverlay,
      child: _searchOverlayOpen
          ? Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: isLight ? 0.30 : 0.42),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Icon(
                Icons.search_rounded,
                color: contrastInk,
                size: 24,
              ),
            )
          : AppTheme.liquidGlassSurface(
              borderRadius: 999,
              isLight: isLight,
              tint: isLight
                  ? AppTheme.lightPlayerbarBg.withValues(alpha: 0.94)
                  : AppTheme.playerbarBg.withValues(alpha: 0.92),
              glowColor: accent,
              strong: true,
              elevated: true,
              enableBlur: false,
              child: SizedBox(
                width: 58,
                height: 58,
                child: Icon(
                  Icons.search_rounded,
                  color: AppTheme.textPrimary(isLight),
                  size: 24,
                ),
              ),
            ),
    );

    return RepaintBoundary(
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: AppTheme.liquidGlassSurface(
                  borderRadius: 999,
                  isLight: isLight,
                  tint: isLight
                      ? AppTheme.lightPlayerbarBg.withValues(alpha: 0.94)
                      : AppTheme.playerbarBg.withValues(alpha: 0.92),
                  glowColor: accent,
                  strong: true,
                  elevated: true,
                  enableBlur: false,
                  child: navRow,
                ),
              ),
              const SizedBox(width: 10),
              searchCircle,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFullScreenSearchOverlay({
    required Color accent,
    required bool isLight,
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

    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final searchBottomPad =
        keyboardInset > 0 ? keyboardInset + 24 : 148 + bottomPad;

    Widget content = Material(
      color: (isLight ? AppTheme.lightBg : AppTheme.bg).withValues(alpha: 0.95),
      child: SafeArea(
        bottom: false,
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
                bottomPadding: searchBottomPad,
              ),
            ),
          ],
        ),
      ),
    );

    return RepaintBoundary(child: content);
  }
}
