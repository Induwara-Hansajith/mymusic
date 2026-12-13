import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/player_provider.dart';
import 'equalizer_screen.dart';
import '../../providers/library_provider.dart';
import '../../providers/search_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/app_update_service.dart';
import '../../services/audio_player_service.dart';
import '../../services/auth_sync_service.dart';
import '../theme.dart';
import '../widgets/aurora_backdrop.dart';
import '../widgets/auth_modal.dart';
import '../widgets/import_playlist_modal.dart';
import '../widgets/mini_player.dart';
import 'browse_screens.dart';
import 'collection_screens.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'playlist_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'wrapped_screen.dart';

class _NavRoute {
  final String view; // liked, recent, downloads, localpl, album, artist, ytplaylist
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
  static const int _tabSearch = 1;
  static const int _tabLibrary = 2;
  static const int _tabStats = 3;
  static const int _tabSettings = 4;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final AuthSyncService _auth = AuthSyncService();
  final AppUpdateService _updater = AppUpdateService();

  int _activeTab = _tabHome;
  final List<List<_NavRoute>> _tabStacks = [[], [], [], [], []];
  bool _showSuggestions = false;
  StreamSubscription<String?>? _errSub;
  bool _updateDialogOpen = false;
  Timer? _liveSearchTimer;

  _NavRoute? get _currentOverlay {
    final stack = _tabStacks[_activeTab];
    return stack.isNotEmpty ? stack.last : null;
  }

  bool get _canGoBack => _tabStacks[_activeTab].isNotEmpty;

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
    _searchFocus.addListener(() {
      if (mounted) {
        setState(() {
          _showSuggestions = _searchFocus.hasFocus && _searchCtrl.text.trim().isNotEmpty;
        });
      }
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
    } else if (res != 'ok') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res), behavior: SnackBarBehavior.floating),
      );
    }
  }

  void _showAvailableUpdateDialog(AndroidReleaseInfo rel) {
    _updateDialogOpen = true;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101420),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppTheme.glassBorder),
        ),
        title: const Text('A new version is available', style: TextStyle(color: AppTheme.text)),
        content: Text(
          'My Music v${rel.version} is available. Download quietly in the background without interrupting your music?',
          style: const TextStyle(color: AppTheme.muted, height: 1.4),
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
            onPressed: () {
              Navigator.pop(ctx);
              _updater.startBackgroundDownload();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Downloading v${rel.version} in background…'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppTheme.glassBorder),
        ),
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
      _showSuggestions = false;
    });
    _searchFocus.unfocus();
  }

  void _go(String view, {String? id, String? extra}) {
    if (view == 'home') {
      _selectTab(_tabHome, popToRoot: true);
      return;
    }
    if (view == 'search') {
      _selectTab(_tabSearch, popToRoot: true);
      return;
    }
    if (view == 'library') {
      _selectTab(_tabLibrary, popToRoot: true);
      return;
    }
    if (view == 'stats') {
      _selectTab(_tabStats, popToRoot: true);
      return;
    }
    if (view == 'settings') {
      _selectTab(_tabSettings, popToRoot: true);
      return;
    }

    final stack = _tabStacks[_activeTab];
    if (stack.isNotEmpty) {
      final top = stack.last;
      if (top.view == view && top.id == id && top.extra == extra) return;
    }
    setState(() {
      stack.add(_NavRoute(view, id: id, extra: extra));
      if (stack.length > 30) stack.removeAt(0);
      _showSuggestions = false;
    });
    _searchFocus.unfocus();
  }

  void _navBack() {
    if (_showSuggestions) {
      setState(() => _showSuggestions = false);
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

  void _submitSearch(String q) {
    _liveSearchTimer?.cancel();
    final trimmed = q.trim();
    if (trimmed.isEmpty) return;
    _searchCtrl.text = trimmed;
    context.read<SearchProvider>().executeSearch(trimmed);
    _selectTab(_tabSearch, popToRoot: true);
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
    switch (route.view) {
      case 'liked':
        return LikedSongsView(
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
      case 'recent':
        return RecentlyPlayedView(
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
      case 'downloads':
        return DownloadsView(
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
      case 'album':
        return AlbumDetailView(
          albumId: route.id ?? '',
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
      case 'artist':
        return ArtistDetailView(
          artistId: route.id ?? '',
          fallbackName: route.extra,
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
          onOpenYtPlaylist: (id) => _go('ytplaylist', id: id),
        );
      case 'ytplaylist':
        return YtPlaylistDetailView(
          playlistId: route.id ?? '',
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
      case 'localpl':
        final pls = context.watch<LibraryProvider>().playlists;
        final match = pls.where((p) => p.id == route.id).toList();
        if (match.isEmpty) {
          return const Center(
            child: Text('Playlist not found.', style: TextStyle(color: AppTheme.muted)),
          );
        }
        return PlaylistScreen(
          playlist: match.first,
          embedded: true,
          onDeleted: _navBack,
          onOpenAlbum: (id) => _go('album', id: id),
          onOpenArtist: (id, name) => _go('artist', id: id, extra: name),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final search = context.watch<SearchProvider>();
    final theme = context.watch<ThemeProvider>();
    final library = context.watch<LibraryProvider>();
    final accent = theme.accent;
    final legacy = theme.legacyMode;
    final lowRes = library.lowResourceMode;
    final overlay = _currentOverlay;

    final Color syncDotColor;
    switch (_auth.syncStatus) {
      case CloudSyncStatus.synced:
        syncDotColor = const Color(0xFF34D399);
      case CloudSyncStatus.syncing:
        syncDotColor = const Color(0xFFFBBF24);
      case CloudSyncStatus.offline:
      case CloudSyncStatus.error:
        syncDotColor = const Color(0xFFF87171);
      case CloudSyncStatus.idle:
        syncDotColor = AppTheme.muted;
    }

    return PopScope(
      canPop: !_showSuggestions && _tabStacks[_activeTab].isEmpty && _activeTab == _tabHome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _navBack();
        }
      },
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: AppTheme.bg,
        resizeToAvoidBottomInset: false,
        drawer: _buildSidebarDrawer(accent, theme.accentLight),
        body: AuroraBackdrop(
          child: SafeArea(
            bottom: false,
            child: Stack(
              children: [
                Column(
                  children: [
                    // Clean Mobile Topbar (Liquid Glass capsule when !legacy, classic bar in Legacy Mode)
                    Padding(
                      padding: legacy
                          ? EdgeInsets.zero
                          : const EdgeInsets.fromLTRB(10, 6, 10, 4),
                      child: (() {
                        final topRow = Row(
                          children: [
                            IconButton(
                              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                              padding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                _canGoBack
                                    ? Icons.arrow_back_ios_new_rounded
                                    : Icons.menu_rounded,
                                color: AppTheme.text,
                                size: _canGoBack ? 19 : 22,
                              ),
                              tooltip: _canGoBack ? 'Back' : 'Menu',
                              onPressed: _canGoBack
                                  ? _navBack
                                  : () => _scaffoldKey.currentState?.openDrawer(),
                            ),
                            const SizedBox(width: 2),
                            Expanded(
                              child: TapRegion(
                                groupId: 'mobileSearch',
                                onTapOutside: (_) {
                                  if (_showSuggestions || _searchFocus.hasFocus) {
                                    setState(() => _showSuggestions = false);
                                    _searchFocus.unfocus();
                                  }
                                },
                                child: Container(
                                  height: 39,
                                  decoration: legacy
                                      ? BoxDecoration(
                                          color: Colors.white.withValues(alpha: 0.06),
                                          borderRadius: BorderRadius.circular(999),
                                          border: Border.all(
                                            color: _searchFocus.hasFocus ? accent : AppTheme.glassBorder,
                                          ),
                                        )
                                      : AppTheme.liquidGlassDecoration(
                                          borderRadius: 999,
                                          tint: Colors.white.withValues(alpha: 0.06),
                                          borderColor: _searchFocus.hasFocus
                                              ? accent.withValues(alpha: 0.85)
                                              : Colors.white.withValues(alpha: 0.22),
                                        ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: _searchCtrl,
                                          focusNode: _searchFocus,
                                          style: const TextStyle(color: AppTheme.text, fontSize: 13.5),
                                          textInputAction: TextInputAction.search,
                                          onChanged: (v) {
                                            search.onQueryChanged(v);
                                            _liveSearchTimer?.cancel();
                                            final trimmed = v.trim();
                                            if (_activeTab == _tabSearch && trimmed.length >= 2) {
                                              _liveSearchTimer = Timer(
                                                const Duration(milliseconds: 450),
                                                () {
                                                  if (!mounted) return;
                                                  if (_searchCtrl.text.trim() == trimmed) {
                                                    search.executeSearch(trimmed);
                                                  }
                                                },
                                              );
                                            }
                                            setState(() => _showSuggestions = trimmed.isNotEmpty);
                                          },
                                          onSubmitted: _submitSearch,
                                          decoration: const InputDecoration(
                                            hintText: 'Search songs, albums, artists…',
                                            hintStyle: TextStyle(color: AppTheme.muted, fontSize: 13),
                                            border: InputBorder.none,
                                            isDense: true,
                                            contentPadding:
                                                EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                          ),
                                        ),
                                      ),
                                      if (_searchCtrl.text.isNotEmpty)
                                        IconButton(
                                          constraints:
                                              const BoxConstraints(minWidth: 28, minHeight: 28),
                                          padding: EdgeInsets.zero,
                                          tooltip: 'Clear search',
                                          icon: const Icon(Icons.close_rounded,
                                              color: AppTheme.muted, size: 17),
                                          onPressed: () {
                                            _liveSearchTimer?.cancel();
                                            _searchCtrl.clear();
                                            search.clear();
                                            setState(() => _showSuggestions = false);
                                          },
                                        ),
                                      IconButton(
                                        constraints:
                                            const BoxConstraints(minWidth: 30, minHeight: 30),
                                        padding: EdgeInsets.zero,
                                        visualDensity: VisualDensity.compact,
                                        tooltip: 'Search',
                                        icon: const Icon(Icons.search_rounded,
                                            color: AppTheme.muted, size: 19),
                                        onPressed: () => _submitSearch(_searchCtrl.text),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Builder(
                              builder: (ctx) {
                                final pState = ctx.select<PlayerProvider, ({bool is8d, bool isBass, bool isDj})>((p) {
                                  final f8d = p.dj8DMode != 'off';
                                  final fBass = p.djBassPunch || p.djBassBoost > 0.05;
                                  final fDj = f8d || fBass || p.djFilter.abs() > 0.05 || p.djReverbPreset != 'off';
                                  return (is8d: f8d, isBass: fBass, isDj: fDj);
                                });
                                final isDj = pState.isDj;
                                final tag = pState.is8d ? '8D' : (pState.isBass ? 'BASS' : null);
                                return InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () {
                                    HapticFeedback.lightImpact();
                                    Navigator.of(ctx).push(
                                      MaterialPageRoute(builder: (_) => const EqualizerScreen(initialTab: 0)),
                                    );
                                  },
                                  child: Container(
                                    height: 34,
                                    padding: EdgeInsets.symmetric(horizontal: tag != null ? 8 : 7),
                                    decoration: legacy
                                        ? BoxDecoration(
                                            color: isDj
                                                ? accent.withValues(alpha: 0.24)
                                                : Colors.white.withValues(alpha: 0.06),
                                            borderRadius: BorderRadius.circular(999),
                                            border: Border.all(
                                              color: isDj ? accent : AppTheme.glassBorder,
                                            ),
                                          )
                                        : AppTheme.liquidGlassDecoration(
                                            borderRadius: 999,
                                            tint: isDj ? accent.withValues(alpha: 0.28) : null,
                                            borderColor: isDj ? accent : null,
                                          ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.headphones_rounded,
                                          size: 16,
                                          color: isDj ? theme.accentLight : AppTheme.text,
                                        ),
                                        if (tag != null) ...[
                                          const SizedBox(width: 4),
                                          Text(
                                            tag,
                                            style: TextStyle(
                                              color: theme.accentLight,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 6),
                            GestureDetector(
                              onTap: () => showDesktopAuthModal(context),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                                decoration: legacy
                                    ? BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.06),
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(color: AppTheme.glassBorder),
                                      )
                                    : AppTheme.liquidGlassDecoration(borderRadius: 999),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircleAvatar(
                                      radius: 12,
                                      backgroundColor: accent.withValues(alpha: 0.28),
                                      backgroundImage: _auth.avatarUrl.isNotEmpty
                                          ? NetworkImage(_auth.avatarUrl)
                                          : null,
                                      onBackgroundImageError:
                                          _auth.avatarUrl.isNotEmpty ? (_, _) {} : null,
                                      child: _auth.avatarUrl.isEmpty
                                          ? const Icon(Icons.person_outline_rounded,
                                              size: 15, color: AppTheme.text)
                                          : null,
                                    ),
                                    const SizedBox(width: 5),
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: syncDotColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                        if (legacy) {
                          return Container(
                            height: 58,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: topRow,
                          );
                        }
                        return AppTheme.liquidGlassSurface(
                          borderRadius: 24,
                          strong: true,
                          tint: AppTheme.panelCard.withValues(alpha: 0.72),
                          enableBlur: false,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          child: topRow,
                        );
                      })(),
                    ),

                    // Main Content Area (preserves scroll/state across root tabs)
                    Expanded(
                      child: Stack(
                        children: [
                          Visibility(
                            visible: overlay == null,
                            maintainState: true,
                            child: IndexedStack(
                              index: _activeTab,
                              children: [
                                HomeScreen(
                                  onNavigate: (v) => _go(v),
                                  onOpenAlbum: (id) => _go('album', id: id),
                                  onOpenArtist: (id, name) =>
                                      _go('artist', id: id, extra: name),
                                  onOpenYtPlaylist: (id) => _go('ytplaylist', id: id),
                                ),
                                SearchScreen(
                                  onOpenAlbum: (id) => _go('album', id: id),
                                  onOpenArtist: (id, name) =>
                                      _go('artist', id: id, extra: name),
                                  onOpenYtPlaylist: (id) => _go('ytplaylist', id: id),
                                ),
                                LibraryScreen(
                                  onOpenPlaylist: (id) => _go('localpl', id: id),
                                  onNavigate: (v) => _go(v),
                                  onOpenAlbum: (id) => _go('album', id: id),
                                  onOpenArtist: (id, name) =>
                                      _go('artist', id: id, extra: name),
                                  onCreatePlaylist: _showCreatePlaylistDialog,
                                ),
                                WrappedScreen(
                                  onOpenArtist: (id, name) =>
                                      _go('artist', id: id, extra: name),
                                ),
                                const SettingsScreen(),
                              ],
                            ),
                          ),
                          if (overlay != null) Positioned.fill(child: _buildOverlayView(overlay)),
                        ],
                      ),
                    ),

                    // Docked / Floating Player Bar + Bottom Navigation Bar
                    const MiniPlayer(includeBottomSafeArea: false),
                    _buildBottomNavBar(accent, theme.accentLight, legacy, lowRes),
                  ],
                ),

                // Autocomplete Suggestions Dropdown
                if (_showSuggestions && search.suggestions.isNotEmpty)
                  Positioned(
                    top: 56,
                    left: 50,
                    right: 50,
                    child: TapRegion(
                      groupId: 'mobileSearch',
                      child: Material(
                      color: const Color(0xF0101520),
                      borderRadius: BorderRadius.circular(12),
                      elevation: 14,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.glassBorder),
                        ),
                        constraints: const BoxConstraints(maxHeight: 260),
                        child: ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(6),
                          itemCount: search.suggestions.length,
                          itemBuilder: (_, i) {
                            final sug = search.suggestions[i];
                            return InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => _submitSearch(sug),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                child: Row(
                                  children: [
                                    const Icon(Icons.search_rounded,
                                        color: AppTheme.muted, size: 15),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        sug,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            color: AppTheme.text, fontSize: 13.5),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNavBar(
    Color accent,
    Color accentLight,
    bool legacy,
    bool lowRes,
  ) {
    final hasOverlay = _currentOverlay != null;
    final items = <(int, IconData, IconData, String)>[
      (_tabHome, Icons.home_outlined, Icons.home_rounded, 'Home'),
      (_tabSearch, Icons.search_rounded, Icons.search_rounded, 'Search'),
      (_tabLibrary, Icons.library_music_outlined, Icons.library_music_rounded, 'Library'),
      (_tabStats, Icons.bar_chart_rounded, Icons.bar_chart_rounded, 'Stats'),
      (_tabSettings, Icons.settings_outlined, Icons.settings_rounded, 'Settings'),
    ];

    final navRow = SizedBox(
      height: legacy ? 60 : 58,
      child: Row(
        children: items.map((item) {
          final idx = item.$1;
          final active = !hasOverlay && _activeTab == idx;
          return Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => _selectTab(idx),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 4),
                    decoration: BoxDecoration(
                      gradient: active
                          ? LinearGradient(
                              colors: [
                                (legacy ? accent : Colors.white)
                                    .withValues(alpha: legacy ? 0.28 : 0.24),
                                accent.withValues(alpha: legacy ? 0.12 : 0.18),
                              ],
                            )
                          : null,
                      borderRadius: BorderRadius.circular(999),
                      border: active
                          ? Border.all(
                              color: (legacy ? accent : Colors.white)
                                  .withValues(alpha: 0.36),
                            )
                          : null,
                      boxShadow: (!legacy && active)
                          ? [
                              BoxShadow(
                                color: accent.withValues(alpha: 0.30),
                                blurRadius: 12,
                              ),
                            ]
                          : null,
                    ),
                    child: Icon(
                      active ? item.$3 : item.$2,
                      color: active ? accentLight : AppTheme.muted,
                      size: 20,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.$4,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: active ? Colors.white : AppTheme.muted,
                      fontSize: 10.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );

    if (legacy) {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppTheme.playerbarBg.withValues(alpha: 0.94),
              const Color(0xFF07090E),
            ],
          ),
          border: const Border(top: BorderSide(color: AppTheme.glassBorder)),
        ),
        child: SafeArea(top: false, child: navRow),
      );
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
        child: AppTheme.liquidGlassSurface(
          borderRadius: 28,
          strong: true,
          elevated: true,
          tint: AppTheme.playerbarBg.withValues(alpha: 0.80),
          glowColor: accent,
          enableBlur: false,
          child: navRow,
        ),
      ),
    );
  }

  /// Slide-out Sidebar Drawer (Playlists, Quick Collections, Settings)
  Widget _buildSidebarDrawer(Color accent, Color accentLight) {
    final playlists = context.watch<LibraryProvider>().playlists;
    return Drawer(
      width: 270,
      backgroundColor: AppTheme.sidebarBg,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Brand Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          accent,
                          AppTheme.accentDarkFromHue(context.read<ThemeProvider>().hue),
                        ],
                      ),
                    ),
                    child: const Icon(Icons.music_note_rounded, color: Colors.white, size: 17),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'My Music',
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppTheme.glassBorder),
                    ),
                    child: Text(
                      'v${_updater.currentVersion}',
                      style: const TextStyle(color: AppTheme.muted, fontSize: 10.5),
                    ),
                  ),
                ],
              ),
            ),

            _sidebarNavItem('home', Icons.home_rounded, 'Home', accentLight,
                active: _currentOverlay == null && _activeTab == _tabHome),
            _sidebarNavItem('search', Icons.search_rounded, 'Search', accentLight,
                active: _currentOverlay == null && _activeTab == _tabSearch),
            _sidebarNavItem('library', Icons.library_music_rounded, 'Library', accentLight,
                active: _currentOverlay == null && _activeTab == _tabLibrary),
            _sidebarNavItem('liked', Icons.favorite_rounded, 'Liked Songs', accentLight,
                active: _currentOverlay?.view == 'liked'),
            _sidebarNavItem('recent', Icons.history_rounded, 'Recently Played', accentLight,
                active: _currentOverlay?.view == 'recent'),
            _sidebarNavItem('downloads', Icons.download_rounded, 'Downloads', accentLight,
                active: _currentOverlay?.view == 'downloads'),
            _sidebarNavItem('stats', Icons.bar_chart_rounded, 'Stats', accentLight,
                active: _currentOverlay == null && _activeTab == _tabStats),
            _sidebarNavItem('settings', Icons.settings_rounded, 'Settings', accentLight,
                active: _currentOverlay == null && _activeTab == _tabSettings),

            // Playlists Header + Import & Create buttons
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 10, 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'PLAYLISTS',
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                        padding: EdgeInsets.zero,
                        tooltip: 'Import playlist (Spotify, YouTube, CSV)',
                        icon: const Icon(Icons.file_download_outlined,
                            color: AppTheme.muted, size: 18),
                        onPressed: () {
                          Navigator.pop(context);
                          showImportPlaylistModal(
                            context,
                            onImported: (plId) => _go('localpl', id: plId),
                          );
                        },
                      ),
                      IconButton(
                        constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                        padding: EdgeInsets.zero,
                        tooltip: 'New playlist',
                        icon: const Icon(Icons.add_rounded, color: AppTheme.muted, size: 20),
                        onPressed: () {
                          Navigator.pop(context);
                          _showCreatePlaylistDialog();
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),

            Expanded(
              child: playlists.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                      child: Text('No playlists yet',
                          style: TextStyle(color: AppTheme.muted, fontSize: 12.5)),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      itemCount: playlists.length,
                      itemBuilder: (_, i) {
                        final pl = playlists[i];
                        final active =
                            _currentOverlay?.view == 'localpl' && _currentOverlay?.id == pl.id;
                        return ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          tileColor: active ? AppTheme.bg3 : Colors.transparent,
                          leading: Icon(Icons.music_note_rounded,
                              color: active ? accent : AppTheme.muted, size: 17),
                          title: Text(
                            pl.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: active ? AppTheme.text : AppTheme.muted,
                              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                              fontSize: 13.5,
                            ),
                          ),
                          onTap: () {
                            Navigator.pop(context);
                            _go('localpl', id: pl.id);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sidebarNavItem(
    String view,
    IconData icon,
    String label,
    Color accentLight, {
    required bool active,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        tileColor: active ? AppTheme.bg3 : Colors.transparent,
        leading: Icon(icon, color: active ? accentLight : AppTheme.muted, size: 20),
        title: Text(
          label,
          style: TextStyle(
            color: active ? AppTheme.text : AppTheme.muted,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            fontSize: 14,
          ),
        ),
        onTap: () {
          Navigator.pop(context);
          _go(view);
        },
      ),
    );
  }
}
