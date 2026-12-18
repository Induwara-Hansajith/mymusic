import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'services/media_handler.dart';
import 'services/audio_player_service.dart';
import 'services/storage_service.dart';
import 'services/auth_sync_service.dart';
import 'services/app_update_service.dart';
import 'services/download_service.dart';
import 'providers/player_provider.dart';
import 'providers/library_provider.dart';
import 'providers/search_provider.dart';
import 'providers/theme_provider.dart';
import 'ui/theme.dart';
import 'ui/screens/main_screen.dart';
import 'ui/widgets/loading_splash_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: AppTheme.bg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  await StorageService().init();
  unawaited(MediaNotificationBridge.init());
  unawaited(
    const MethodChannel('com.induw.mymusic/native')
        .invokeMethod('requestNotificationPermission')
        .catchError((_) => null),
  );

  unawaited(AuthSyncService().init());
  unawaited(DownloadService().init());
  unawaited(AppUpdateService().init());

  runApp(const MyMusicApp(showSplash: true));
}

class MyMusicApp extends StatefulWidget {
  const MyMusicApp({super.key, this.showSplash = false});

  final bool showSplash;

  @override
  State<MyMusicApp> createState() => _MyMusicAppState();
}

class _MyMusicAppState extends State<MyMusicApp> with WidgetsBindingObserver {
  final ThemeProvider _themeProvider = ThemeProvider();
  final LibraryProvider _libraryProvider = LibraryProvider();
  final PlayerProvider _playerProvider = PlayerProvider();
  final SearchProvider _searchProvider = SearchProvider();
  String? _lastAccentedTrackId;
  late bool _splashVisible;

  @override
  void initState() {
    super.initState();
    _splashVisible = widget.showSplash;
    WidgetsBinding.instance.addObserver(this);
    DownloadService().onDownloadCompleted = () {
      _libraryProvider.refreshDownloaded();
      AuthSyncService().scheduleAutoPush();
    };
    AuthSyncService().startPeriodicSync();
    AudioPlayerService().onFavoritesChanged = () {
      _libraryProvider.refreshFavorites();
    };
    AuthSyncService().onLibrarySynced = () {
      _libraryProvider.load();
      _playerProvider.reloadSyncedSettings();
      _themeProvider.load();
      AudioPlayerService().refreshNotificationState();
    };
    _playerProvider.addListener(_onPlayerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onPlayerChanged();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      AudioPlayerService().setAppForeground(true);
      unawaited(AuthSyncService().syncNowIfDue());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      AudioPlayerService().setAppForeground(false);
      unawaited(AudioPlayerService().saveSessionNow());
    }
  }

  void _onPlayerChanged() {
    final t = _playerProvider.currentTrack;
    if (t != null && t.id != _lastAccentedTrackId) {
      _lastAccentedTrackId = t.id;
      _themeProvider.applyAccentFromThumb(t.thumb);
    }
  }

  @override
  void dispose() {
    AuthSyncService().stopPeriodicSync();
    WidgetsBinding.instance.removeObserver(this);
    AudioPlayerService().onFavoritesChanged = null;
    _playerProvider.removeListener(_onPlayerChanged);
    _themeProvider.dispose();
    _libraryProvider.dispose();
    _playerProvider.dispose();
    _searchProvider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _themeProvider),
        ChangeNotifierProvider.value(value: _libraryProvider),
        ChangeNotifierProvider.value(value: _playerProvider),
        ChangeNotifierProvider.value(value: _searchProvider),
        ChangeNotifierProvider.value(value: DownloadService()),
      ],
      child: Consumer<ThemeProvider>(
        builder: (_, theme, _) => MaterialApp(
          title: 'My Music',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.buildTheme(theme.hue),
          home: Stack(
            fit: StackFit.expand,
            children: [
              const MainScreen(),
              if (_splashVisible)
                LoadingSplashOverlay(
                  onDismissed: () {
                    if (mounted) setState(() => _splashVisible = false);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
