import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';
import 'package:audio_session/audio_session.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/app_update_service.dart';
import '../../services/audio_player_service.dart';
import '../../services/auth_sync_service.dart';
import '../../services/download_service.dart';
import '../../services/dynamic_lyrics_config.dart';
import '../../services/thumb_cache_manager.dart';
import '../../services/storage_service.dart';
import '../../services/notification_visualizer_service.dart';
import '../theme.dart';
import '../widgets/auth_modal.dart';
import '../widgets/desktop_widgets.dart';
import '../widgets/dynamic_lyrics_studio_v5.dart';
import '../widgets/region_picker_sheet.dart';
import 'equalizer_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with WidgetsBindingObserver {
  final AuthSyncService _auth = AuthSyncService();
  final ScrollController _scrollCtrl = ScrollController();
  final TextEditingController _customWpCtrl = TextEditingController();
  final TextEditingController _discordAppIdCtrl = TextEditingController();
  late String _selectedOutputName;
  bool _discordPresence = true;
  bool _discordShowTimestamps = true;
  bool _discordShowWhenPaused = false;
  bool _discordShowButtons = true;
  bool _batteryUnrestricted = true;

  static Set<String> get _validLyricsStyles => DynamicLyricsConfig.allValidLyricStyles;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final s = StorageService().getSettingsMap();
    _selectedOutputName = s['outputDeviceName']?.toString() ?? 'Default output · Auto-route';
    _discordPresence = s['discordPresence'] != false;
    _discordShowTimestamps = s['discordShowTimestamps'] != false;
    _discordShowWhenPaused = s['discordShowWhenPaused'] == true;
    _discordShowButtons = s['discordShowButtons'] != false;
    _discordAppIdCtrl.text = s['discordAppId']?.toString() ?? '';
    _customWpCtrl.text = s['wallpaper']?.toString() ?? '';
    _auth.addListener(_onAuthChanged);
    _refreshBatteryStatus();
  }

  Future<void> _refreshBatteryStatus() async {
    final ignored = await AudioPlayerService().isBatteryOptimizationIgnored();
    if (mounted && _batteryUnrestricted != ignored) {
      setState(() => _batteryUnrestricted = ignored);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshBatteryStatus();
    }
  }

  void _onAuthChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth.removeListener(_onAuthChanged);
    _scrollCtrl.dispose();
    _customWpCtrl.dispose();
    _discordAppIdCtrl.dispose();
    super.dispose();
  }

  Future<void> showOutputDeviceModal(BuildContext context) async {
    await showAudioOutputDeviceSheet(
      context,
      selectedName: _selectedOutputName,
      onSelected: (name) async {
        await StorageService().patchSettings({'outputDeviceName': name});
        if (mounted) setState(() => _selectedOutputName = name);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final theme = context.watch<ThemeProvider>();
    final isSignedIn = _auth.isSignedIn;

    return ListView(
      controller: _scrollCtrl,
      primary: false,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 6, bottom: 14),
          child: Text(
            'Settings',
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
        ),

        // 1. Account & Cloud Sync Card
        GlassContainer(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.cloud_outlined, color: theme.accentLight, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Account & Cloud Sync',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: theme.accent,
                    backgroundImage: _auth.avatarUrl.isNotEmpty
                        ? NetworkImage(_auth.avatarUrl)
                        : null,
                    onBackgroundImageError: _auth.avatarUrl.isNotEmpty ? (_, _) {} : null,
                    child: _auth.avatarUrl.isEmpty
                        ? Text(
                            isSignedIn && _auth.displayName.isNotEmpty
                                ? _auth.displayName[0].toUpperCase()
                                : 'G',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 17,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSignedIn ? _auth.displayName : 'Not signed in (Guest mode)',
                          style: const TextStyle(color: AppTheme.text, fontSize: 14.5, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isSignedIn
                              ? (_auth.userEmail ?? 'Connected to Supabase Cloud')
                              : 'Sign in with Google or Email to sync playlists & stats with Desktop',
                          style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isSignedIn ? AppTheme.bg3 : theme.accent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    ),
                    onPressed: () => showDesktopAuthModal(context),
                    child: Text(isSignedIn ? 'Manage' : 'Sign In'),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 1b. UI Experience & Legacy Mode Card
        GlassContainer(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, color: theme.accentLight, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'UI Experience & Legacy Mode',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: theme.legacyMode
                          ? Colors.white.withValues(alpha: 0.08)
                          : theme.accent.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: theme.legacyMode ? AppTheme.glassBorder : theme.accent,
                      ),
                    ),
                    child: Text(
                      theme.legacyMode ? 'Legacy UI' : 'Liquid Glass',
                      style: TextStyle(
                        color: theme.legacyMode ? AppTheme.muted : theme.accentLight,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Legacy Mode (Classic UI & Old Lyrics)',
                  style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  theme.legacyMode
                      ? 'Classic interface & old lyrics styles active (Dynamic Lyrics Engine disabled)'
                      : 'Liquid Glass UI & Dynamic Lyrics Studio v5 active. Turn on for the classic UI and old lyrics mode.',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                value: theme.legacyMode,
                activeThumbColor: Colors.white,
                activeTrackColor: theme.accent,
                onChanged: (v) async {
                  await theme.setLegacyMode(v);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        v
                            ? 'Legacy Mode enabled (Classic UI & Old Lyrics)'
                            : 'Liquid Glass UI & Dynamic Lyrics Studio v5 enabled',
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: theme.accent.withValues(alpha: 0.55)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: Icon(
                    theme.legacyMode ? Icons.water_drop_rounded : Icons.history_rounded,
                    size: 17,
                    color: theme.accentLight,
                  ),
                  label: Text(
                    theme.legacyMode ? 'Switch to Liquid Glass UI' : 'Switch to Legacy Mode',
                    style: const TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600),
                  ),
                  onPressed: () async {
                    final next = !theme.legacyMode;
                    await theme.setLegacyMode(next);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          next
                              ? 'Legacy Mode enabled (Classic UI & Old Lyrics)'
                              : 'Liquid Glass UI & Dynamic Lyrics Studio v5 enabled',
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 2. Audio Output Device Card
        GlassContainer(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.headphones_rounded, color: theme.accentLight, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Audio Output Device',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              InkWell(
                onTap: () => showOutputDeviceModal(context),
                borderRadius: BorderRadius.circular(10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Active Output Device',
                            style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _selectedOutputName,
                            style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      'Select ›',
                      style: TextStyle(color: theme.accentLight, fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 3. Audio DSP & Live DJ Studio Card
        GlassContainer(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.tune_rounded, color: theme.accentLight, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Audio DSP & Live DJ Studio',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '8D Spatial Audio, 10-Band EQ & Mix Deck',
                          style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Hardware-accelerated EQ, Bass Punch, DJ Filter Sweep & Speed',
                          style: TextStyle(color: AppTheme.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppTheme.glassBorder),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const EqualizerScreen()),
                    ),
                    child: const Text('Configure EQ', style: TextStyle(color: AppTheme.text)),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 4. Wallpaper & Backdrop Card (Exact Desktop Presets + Dim Slider)
        GlassContainer(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.wallpaper_rounded, color: theme.accentLight, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Wallpaper & Backdrop',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 76,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: AppTheme.wallpaperPresets.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (_, i) {
                    final wp = AppTheme.wallpaperPresets[i];
                    final url = wp['url']!;
                    final active = theme.wallpaper == url;
                    return GestureDetector(
                      onTap: () {
                        _customWpCtrl.text = url;
                        theme.setWallpaper(url);
                      },
                      child: Container(
                        width: 112,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: active ? theme.accent : AppTheme.glassBorder,
                            width: active ? 2 : 1,
                          ),
                          color: const Color(0xFF131722),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (url.isNotEmpty)
                                CachedNetworkImage(
                                  imageUrl: url,
                                  cacheManager: ThumbCacheManager(),
                                  fit: BoxFit.cover,
                                  placeholder: (_, __) => Container(color: AppTheme.bg3),
                                  errorWidget: (_, __, ___) => Container(color: AppTheme.bg3),
                                ),
                              Container(
                                alignment: Alignment.bottomLeft,
                                padding: const EdgeInsets.all(6),
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [Colors.transparent, Colors.black87],
                                  ),
                                ),
                                child: Text(
                                  wp['name']!,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customWpCtrl,
                      style: const TextStyle(color: AppTheme.text, fontSize: 12.5),
                      decoration: InputDecoration(
                        hintText: 'Custom wallpaper image URL...',
                        hintStyle: const TextStyle(color: AppTheme.muted, fontSize: 12),
                        filled: true,
                        fillColor: AppTheme.bg3,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: AppTheme.glassBorder),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppTheme.glassBorder),
                    ),
                    onPressed: () => theme.setWallpaper(_customWpCtrl.text.trim()),
                    child: const Text('Apply', style: TextStyle(color: AppTheme.text)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Backdrop Dimming',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.text, fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('${theme.wallpaperDim.round()}%', style: TextStyle(color: theme.accentLight, fontWeight: FontWeight.bold, fontSize: 12.5)),
                ],
              ),
              Slider(
                value: theme.wallpaperDim.clamp(0, 90),
                min: 0,
                max: 90,
                divisions: 18,
                activeColor: theme.accent,
                inactiveColor: AppTheme.line,
                onChanged: (v) => theme.setWallpaperDim(v),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 5. Appearance, Ambient Colors & Performance
        GlassContainer(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.palette_outlined, color: theme.accentLight, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Appearance & Performance',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Dynamic Ambient Colors', style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w600)),
                subtitle: const Text('Shift app accents & aurora orbs to match album art', style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                value: theme.ambientColors,
                activeThumbColor: Colors.white,
                activeTrackColor: theme.accent,
                onChanged: (v) {
                  theme.setAmbientColors(v);
                  if (v) theme.applyAccentFromThumb(context.read<PlayerProvider>().currentTrack?.thumb);
                },
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: AppTheme.accentPresets.map((p) {
                  final isSel = theme.accentHueSetting.toString() == p['hue'].toString();
                  final color = Color(p['color'] as int);
                  return ChoiceChip(
                    avatar: CircleAvatar(backgroundColor: color, radius: 7),
                    label: Text(p['name'] as String),
                    selected: isSel,
                    selectedColor: color.withValues(alpha: 0.25),
                    backgroundColor: AppTheme.bg3,
                    labelStyle: TextStyle(
                      color: isSel ? AppTheme.text : AppTheme.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) {
                      theme.setAccentHue(p['hue']);
                      if (p['hue'] == 'auto') {
                        theme.applyAccentFromThumb(context.read<PlayerProvider>().currentTrack?.thumb);
                      }
                    },
                  );
                }).toList(),
              ),
              const Divider(color: AppTheme.line, height: 22),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Low Resource Mode', style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w600)),
                subtitle: const Text('Disable animated aurora orbs to save battery & GPU', style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                value: library.lowResourceMode,
                activeThumbColor: Colors.white,
                activeTrackColor: theme.accent,
                onChanged: (v) => library.setLowResourceMode(v),
              ),
              const Divider(color: AppTheme.line, height: 22),
              ListTile(
                key: const ValueKey('settings_music_region_tile'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.public_rounded, color: theme.accentLight, size: 22),
                title: const Text('Music Region', style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w600)),
                subtitle: Text(
                  library.contentRegion == 'auto'
                      ? 'Auto · ${library.resolvedRegion.displayLabel}'
                      : library.resolvedRegion.displayLabel,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
                onTap: () => showRegionPickerSheet(
                  context,
                  accent: theme.accent,
                  isLight: theme.isLightMode,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 5b. Bandwidth, Audio Quality & Pre-Cache Card
        Selector<PlayerProvider, (String, String, String, int, int, int, bool)>(
          selector: (_, p) => (
            p.effectiveAudioQuality,
            p.audioQualityPreference,
            p.networkConnectionLabel,
            p.preCacheCount,
            p.preCachedBytes,
            p.preCachedTrackCount,
            p.isPreCaching,
          ),
          builder: (ctx, state, _) {
            final player = ctx.read<PlayerProvider>();
            final (eff, pref, netLabel, preCacheCnt, cachedBytes, cachedCnt, isCaching) = state;
            final effLabel = eff == 'low'
                ? 'Low (<=96 kbps)'
                : (eff == 'medium' ? 'Medium (160 kbps)' : 'High (Best)');
            final mode = pref == 'auto' ? 'Auto' : 'Fixed';
            final mb = (cachedBytes / (1024 * 1024)).toStringAsFixed(1);
            final caching = isCaching ? ' · caching…' : '';

            return GlassContainer(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.network_check_rounded, color: theme.accentLight, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Bandwidth, Quality & Pre-Cache',
                          style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$netLabel · $mode active: $effLabel',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Streaming Audio Quality',
                    style: TextStyle(color: AppTheme.text, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: const [
                      ('auto', 'Auto (Adaptive)'),
                      ('low', 'Low (Data Saver)'),
                      ('medium', 'Medium (Balanced)'),
                      ('high', 'High (Best)'),
                    ].map((opt) {
                      final isSel = pref == opt.$1;
                      return ChoiceChip(
                        label: Text(opt.$2),
                        selected: isSel,
                        selectedColor: theme.accent.withValues(alpha: 0.25),
                        backgroundColor: AppTheme.bg3,
                        labelStyle: TextStyle(
                          color: isSel ? AppTheme.text : AppTheme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) => player.setAudioQuality(opt.$1),
                      );
                    }).toList(),
                  ),
                  const Divider(color: AppTheme.line, height: 22),
                  const Text(
                    'Pre-Cache Upcoming Songs',
                    style: TextStyle(color: AppTheme.text, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Warm upcoming queue tracks ahead of time for zero-stutter skips',
                    style: TextStyle(color: AppTheme.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: const [
                      (0, 'Off'),
                      (5, 'Next 5'),
                      (10, 'Next 10'),
                    ].map((opt) {
                      final isSel = preCacheCnt == opt.$1;
                      return ChoiceChip(
                        label: Text(opt.$2),
                        selected: isSel,
                        selectedColor: theme.accent.withValues(alpha: 0.25),
                        backgroundColor: AppTheme.bg3,
                        labelStyle: TextStyle(
                          color: isSel ? AppTheme.text : AppTheme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) => player.setPreCacheCount(opt.$1),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Pre-cached: $cachedCnt track${cachedCnt == 1 ? '' : 's'} ($mb MB)$caching',
                          style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: cachedCnt == 0
                            ? null
                            : () => player.clearPreCache(),
                        child: const Text('Clear Cache'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),

        const SizedBox(height: 14),

        // 6. AutoMix & Transitions Card
        Selector<PlayerProvider, (bool, dynamic, int)>(
          selector: (_, p) => (p.autoMixEnabled, p.autoMixDuration, p.crossfadeDuration),
          builder: (ctx, state, _) {
            final player = ctx.read<PlayerProvider>();
            final (autoMixEnabled, autoMixDuration, crossfadeDuration) = state;
            return GlassContainer(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.auto_awesome_rounded, color: theme.accentLight, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'AutoMix & Song Transitions',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Enable AutoMix', style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w600)),
                    subtitle: const Text('Smooth Apple Music-style transitions between songs', style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                    value: autoMixEnabled,
                    activeThumbColor: Colors.white,
                    activeTrackColor: theme.accent,
                    onChanged: (v) => player.setAutoMixConfig(enabled: v),
                  ),
                  if (autoMixEnabled) ...[
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Transition Duration',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppTheme.text, fontSize: 13.5),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          autoMixDuration == 'auto'
                              ? 'Auto (Best Mix)'
                              : '${crossfadeDuration}s',
                          style: TextStyle(color: theme.accentLight, fontWeight: FontWeight.bold, fontSize: 12.5),
                        ),
                      ],
                    ),
                    Slider(
                      value: (autoMixDuration == 'auto' ? 6 : crossfadeDuration).toDouble().clamp(1, 15),
                      min: 1,
                      max: 15,
                      divisions: 14,
                      activeColor: theme.accent,
                      inactiveColor: AppTheme.line,
                      onChanged: (v) => player.setAutoMixConfig(
                        duration: v.round(),
                        crossfadeDuration: v.round(),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => player.setAutoMixConfig(duration: 'auto'),
                        child: Text('Reset to Auto (Best Mix)', style: TextStyle(color: theme.accentLight, fontSize: 12)),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),

        const SizedBox(height: 14),

        // 7. Lyrics & Visual Animation Style Card (All 11 Desktop Styles)
        GlassContainer(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.lyrics_outlined, color: theme.accentLight, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Lyrics & Visual Animation',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              (() {
                final legacy = theme.legacyMode;
                final rawStyle = _validLyricsStyles.contains(theme.lyricsStyle)
                    ? theme.lyricsStyle
                    : 'random';
                final effectiveVal = (legacy && DynamicLyricsConfig.isDynamicStudioStyle(rawStyle))
                    ? 'cinematic'
                    : rawStyle;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      key: ValueKey('settings_lyrics_${legacy ? 'legacy' : 'liquid'}_$effectiveVal'),
                      initialValue: effectiveVal,
                      isExpanded: true,
                      dropdownColor: const Color(0xFF101420),
                      style: const TextStyle(color: AppTheme.text, fontSize: 13.5),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: AppTheme.bg3,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(legacy ? 10 : 14),
                          borderSide: const BorderSide(color: AppTheme.glassBorder),
                        ),
                      ),
                      items: [
                        const DropdownMenuItem(value: 'random', child: Text('🔀 Auto-Randomize per Song')),
                        if (!legacy) ...[
                          const DropdownMenuItem(
                              value: 'dynamic-stage', child: Text('✨ Dynamic Studio v5 (Multilingual Custom)')),
                          ...DynamicLyricsConfig.v5Presets.map(
                            (p) => DropdownMenuItem(value: p.styleId, child: Text('✨ ${p.name}')),
                          ),
                          ...DynamicLyricsConfig.legacyPresets.map(
                            (p) => DropdownMenuItem(value: p.styleId, child: Text('🎨 ${p.name}')),
                          ),
                        ],
                        const DropdownMenuItem(
                            value: 'cinematic', child: Text('✨ Cinematic Story (My Music Cosmic Engine)')),
                        const DropdownMenuItem(
                            value: 'apple-music', child: Text('🎵 Apple Music Kinetic Blur')),
                        const DropdownMenuItem(
                            value: 'verci-visual', child: Text('✨ Verci Visual (Animated Emojis)')),
                        const DropdownMenuItem(
                            value: 'verci-chat', child: Text('💬 Verci iMessage Chat Bubbles')),
                        const DropdownMenuItem(
                            value: 'verci-notifications',
                            child: Text('📱 Verci Lock-Screen Notifications')),
                        const DropdownMenuItem(
                            value: 'verci-fisheye', child: Text('👁️ Verci 3D Fisheye Stack')),
                        const DropdownMenuItem(value: 'verci-code', child: Text('💻 Verci Code Terminal')),
                        const DropdownMenuItem(
                            value: 'verci-constellation', child: Text('🌌 Verci Constellation Stars')),
                        const DropdownMenuItem(
                            value: 'neon-pulse', child: Text('⚡ Neon Synthwave Pulse')),
                        const DropdownMenuItem(
                            value: 'vinyl-sleeve', child: Text('💿 Editorial Vinyl Liner')),
                        const DropdownMenuItem(value: 'waveform-beat', child: Text('📊 Rhythmic Beat Bars')),
                        const DropdownMenuItem(
                            value: 'glass-focus', child: Text('🫧 Liquid Glass Spotlight')),
                        const DropdownMenuItem(value: 'karaoke', child: Text('🎤 Classic Karaoke')),
                        const DropdownMenuItem(value: 'minimal', child: Text('📄 Minimalist Clean')),
                      ],
                      onChanged: (v) {
                        if (v != null) theme.setLyricsStyle(v);
                      },
                    ),
                    const SizedBox(height: 10),
                    if (!legacy)
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: theme.accent.withValues(alpha: 0.55)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: Icon(Icons.auto_awesome_rounded, size: 17, color: theme.accentLight),
                          label: const Text(
                            'Customize Dynamic Lyrics Studio v5',
                            style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600),
                          ),
                          onPressed: () => showDynamicStudioCustomizerSheet(
                            context,
                            initialConfig: theme.dynamicLyricsConfig,
                            albumAccent: theme.accent,
                            onApply: (next, {styleId}) => theme.setDynamicLyricsConfig(
                              next,
                              styleId: styleId ?? 'dynamic-stage',
                            ),
                          ),
                        ),
                      )
                    else
                      const Text(
                        'Legacy Mode active: using classic lyrics modes without Dynamic Lyrics Studio v5.',
                        style: TextStyle(color: AppTheme.muted, fontSize: 12),
                      ),
                  ],
                );
              })(),
              const Divider(color: AppTheme.line, height: 22),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Lock-Screen Notification Lyrics',
                  style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Display live synced lyrics inside the lock-screen & notification panel',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                value: theme.notifLyrics,
                activeThumbColor: Colors.white,
                activeTrackColor: theme.accent,
                onChanged: (v) => theme.setNotifLyrics(v),
              ),
              const SizedBox(height: 8),
              const Text(
                'Lock-Screen & Notification Visualizer',
                style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                key: ValueKey(
                  'settings_notif_viz_${NotificationVisualizerService.validModes.contains(theme.notifViz) ? theme.notifViz : 'random'}',
                ),
                initialValue: NotificationVisualizerService.validModes.contains(theme.notifViz)
                    ? theme.notifViz
                    : 'random',
                isExpanded: true,
                dropdownColor: const Color(0xFF101420),
                style: const TextStyle(color: AppTheme.text, fontSize: 13.5),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppTheme.bg3,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AppTheme.glassBorder),
                  ),
                ),
                items: const [
                  DropdownMenuItem(value: 'random', child: Text('🔀 Randomize Visualizers')),
                  DropdownMenuItem(value: 'particles', child: Text('✨ Cosmic Particles')),
                  DropdownMenuItem(value: 'stardust', child: Text('🌟 Stardust Nebula')),
                  DropdownMenuItem(value: 'bokeh', child: Text('🫧 Ambient Bokeh')),
                  DropdownMenuItem(value: 'waves', child: Text('〰️ Aurora Waves')),
                  DropdownMenuItem(value: 'bars', child: Text('📊 Beat Spectrum Bars')),
                  DropdownMenuItem(value: 'off', child: Text('🖼️ Album Art Only (Off)')),
                ],
                onChanged: (v) {
                  if (v != null) theme.setNotifViz(v);
                },
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 8. App Updates & Background Downloads (Desktop parity)
        ListenableBuilder(
          listenable: Listenable.merge([AppUpdateService(), DownloadService()]),
          builder: (_, _) {
            final upd = AppUpdateService();
            final dl = DownloadService();
            final rel = upd.availableRelease;

            String statusLabel = 'v${upd.currentVersion} · Up to date';
            Color statusColor = const Color(0xFF34D399);
            if (upd.status == UpdateStatus.checking) {
              statusLabel = 'Checking GitHub Releases…';
              statusColor = AppTheme.muted;
            } else if (upd.status == UpdateStatus.downloading) {
              final mbDone = (upd.bytesDownloaded / (1024 * 1024)).toStringAsFixed(1);
              final mbTotal = upd.bytesTotal > 0
                  ? (upd.bytesTotal / (1024 * 1024)).toStringAsFixed(1)
                  : '?';
              final pct = (upd.progress * 100).round();
              statusLabel = 'Downloading v${rel?.version ?? ''} · $pct% ($mbDone/$mbTotal MB)';
              statusColor = theme.accentLight;
            } else if (upd.status == UpdateStatus.downloaded && rel != null) {
              statusLabel = 'v${rel.version} ready to install';
              statusColor = const Color(0xFF34D399);
            } else if (upd.status == UpdateStatus.available && rel != null) {
              statusLabel = 'Update v${rel.version} available';
              statusColor = theme.accentLight;
            } else if (upd.status == UpdateStatus.error) {
              statusLabel = upd.errorMessage ?? 'Update check failed';
              statusColor = Colors.redAccent;
            }

            return GlassContainer(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.system_update_rounded, color: theme.accentLight, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'App Updates & Background Downloads',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: statusColor.withValues(alpha: 0.45)),
                          ),
                          child: Text(
                            statusLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: statusColor, fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      if (dl.activeCount > 0) ...[
                        const SizedBox(width: 8),
                        Text(
                          '${dl.activeCount} song${dl.activeCount == 1 ? '' : 's'} downloading',
                          style: TextStyle(color: theme.accentLight, fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Check & download updates automatically',
                      style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Checks GitHub Releases at startup and every 6h; downloads APK in Android background without interrupting playback.',
                      style: TextStyle(color: AppTheme.muted, fontSize: 12),
                    ),
                    value: upd.autoUpdateEnabled,
                    activeThumbColor: Colors.white,
                    activeTrackColor: theme.accent,
                    onChanged: (v) => upd.setAutoUpdate(v),
                  ),
                  if (upd.status == UpdateStatus.downloading) ...[
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: upd.progress > 0 ? upd.progress : null,
                        minHeight: 4,
                        backgroundColor: AppTheme.bg3,
                        color: theme.accent,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      if (upd.status == UpdateStatus.downloaded && rel != null)
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: theme.accent,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                            ),
                            icon: const Icon(Icons.install_mobile_rounded, size: 18),
                            label: Text('Install v${rel.version}'),
                            onPressed: () async {
                              final res = await upd.installDownloadedApk();
                              if (!context.mounted) return;
                              if (res == 'permission_needed') {
                                showDialog(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    backgroundColor: const Color(0xFF101420),
                                    title: const Text('Allow APK Install', style: TextStyle(color: AppTheme.text)),
                                    content: const Text(
                                      'Enable "Allow from this source" for My Music in Android settings, then return and tap Install.',
                                      style: TextStyle(color: AppTheme.muted),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('Cancel', style: TextStyle(color: AppTheme.muted)),
                                      ),
                                      ElevatedButton(
                                        onPressed: () async {
                                          Navigator.pop(ctx);
                                          await upd.openInstallPermissionSettings();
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
                            },
                          ),
                        )
                      else if (upd.status == UpdateStatus.available && rel != null)
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: theme.accent,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                            ),
                            icon: const Icon(Icons.download_rounded, size: 18),
                            label: Text('Download v${rel.version}'),
                            onPressed: () => upd.startBackgroundDownload(),
                          ),
                        )
                      else if (upd.status == UpdateStatus.downloading)
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: AppTheme.glassBorder),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                            ),
                            onPressed: () => upd.cancelDownload(),
                            child: const Text('Cancel download', style: TextStyle(color: AppTheme.muted)),
                          ),
                        )
                      else
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: AppTheme.glassBorder),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 17, color: AppTheme.text),
                            label: Text(
                              upd.status == UpdateStatus.checking ? 'Checking…' : 'Check for updates',
                              style: const TextStyle(color: AppTheme.text),
                            ),
                            onPressed: upd.status == UpdateStatus.checking
                                ? null
                                : () => upd.checkForUpdate(manual: true),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),

        const SizedBox(height: 14),

        // 8b. Background Playback & Battery Survival
        GlassContainer(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.battery_saver_rounded, color: theme.accentLight, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Background Playback & Battery',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: (_batteryUnrestricted
                              ? const Color(0xFF34D399)
                              : Colors.amberAccent)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: (_batteryUnrestricted
                                ? const Color(0xFF34D399)
                                : Colors.amberAccent)
                            .withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      _batteryUnrestricted
                          ? 'Unrestricted · Protected from Power Manager'
                          : 'Battery Optimized · Android may stop music',
                      style: TextStyle(
                        color: _batteryUnrestricted
                            ? const Color(0xFF34D399)
                            : Colors.amberAccent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'If music pauses when the screen is locked or when switching apps, allow Unrestricted battery usage so Android and OEM power managers keep audio and Wi-Fi alive.',
                style: TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!_batteryUnrestricted)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.accent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                      ),
                      icon: const Icon(Icons.shield_outlined, size: 17),
                      label: const Text('Allow Unrestricted'),
                      onPressed: () async {
                        await AudioPlayerService().requestIgnoreBatteryOptimization();
                        await Future<void>.delayed(const Duration(milliseconds: 350));
                        await _refreshBatteryStatus();
                      },
                    ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppTheme.glassBorder),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 16, color: AppTheme.text),
                    label: const Text('App Battery Settings', style: TextStyle(color: AppTheme.text)),
                    onPressed: () => AudioPlayerService().openBatterySettings(),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 9. Discord Rich Presence & Sources
        GlassContainer(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.sports_esports_rounded, color: theme.accentLight, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Discord Rich Presence & Sources',
                      style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Discord Rich Presence', style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w600)),
                subtitle: const Text(
                  'Syncs with Cloud Account; Desktop connects live over local Discord IPC',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                value: _discordPresence,
                activeThumbColor: Colors.white,
                activeTrackColor: theme.accent,
                onChanged: (v) {
                  setState(() => _discordPresence = v);
                  StorageService().patchSettings({'discordPresence': v});
                  AuthSyncService().scheduleAutoPush();
                },
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _discordAppIdCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(color: AppTheme.text, fontSize: 12.5),
                      decoration: InputDecoration(
                        hintText: 'Discord Application ID (17-22 digits)',
                        hintStyle: const TextStyle(color: AppTheme.muted, fontSize: 12),
                        filled: true,
                        fillColor: AppTheme.bg3,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: AppTheme.glassBorder),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(side: const BorderSide(color: AppTheme.glassBorder)),
                    onPressed: () {
                      final raw = _discordAppIdCtrl.text.trim();
                      final clean = DynamicLyricsConfig.sanitizeDiscordAppId(raw);
                      if (raw.isNotEmpty && clean.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Discord Application ID must be 17 to 22 digits')),
                        );
                        return;
                      }
                      _discordAppIdCtrl.text = clean;
                      StorageService().patchSettings({'discordAppId': clean});
                      AuthSyncService().scheduleAutoPush();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(clean.isEmpty ? 'Cleared Discord App ID' : 'Saved & synced Discord App ID')),
                      );
                    },
                    child: const Text('Save ID', style: TextStyle(color: AppTheme.text)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  icon: Icon(Icons.open_in_new_rounded, size: 15, color: theme.accentLight),
                  label: Text('Open Discord Developer Portal', style: TextStyle(color: theme.accentLight, fontSize: 12)),
                  onPressed: () => launchUrl(
                    Uri.parse('https://discord.com/developers/applications'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show Song Progress Timer', style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
                value: _discordShowTimestamps,
                activeThumbColor: Colors.white,
                activeTrackColor: theme.accent,
                onChanged: (v) {
                  setState(() => _discordShowTimestamps = v);
                  StorageService().patchSettings({'discordShowTimestamps': v});
                  AuthSyncService().scheduleAutoPush();
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show Status While Paused', style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
                value: _discordShowWhenPaused,
                activeThumbColor: Colors.white,
                activeTrackColor: theme.accent,
                onChanged: (v) {
                  setState(() => _discordShowWhenPaused = v);
                  StorageService().patchSettings({'discordShowWhenPaused': v});
                  AuthSyncService().scheduleAutoPush();
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show Action Buttons', style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
                value: _discordShowButtons,
                activeThumbColor: Colors.white,
                activeTrackColor: theme.accent,
                onChanged: (v) {
                  setState(() => _discordShowButtons = v);
                  StorageService().patchSettings({'discordShowButtons': v});
                  AuthSyncService().scheduleAutoPush();
                },
              ),
              const Divider(color: AppTheme.line, height: 18),
              const Text(
                'Song Sources: YouTube Music Innertube + 320 kbps Akamai CDN fallback · High-res artwork',
                style: TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Shared Output Device Modal triggered from both Settings and Player Bar headphone icon.
Future<void> showAudioOutputDeviceSheet(
  BuildContext context, {
  required String selectedName,
  required Future<void> Function(String name) onSelected,
}) async {
  List<AudioDevice> devices = [];
  try {
    final session = await AudioSession.instance;
    final allDevs = await session.getDevices();
    devices = allDevs.where((d) => d.isOutput).toList();
  } catch (e) {
    debugPrint('[OutputDeviceSheet] getDevices error: $e');
  }
  if (!context.mounted) return;
  final accent = context.read<ThemeProvider>().accent;

  await showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        color: Color(0xFF101420),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: AppTheme.glassBorder)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Audio Output Device',
                style: TextStyle(color: AppTheme.text, fontSize: 18, fontWeight: FontWeight.bold),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${devices.isEmpty ? 1 : devices.length} available',
                  style: TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Route music to your phone speaker, Bluetooth earbuds, or wired headphones.',
            style: TextStyle(color: AppTheme.muted, fontSize: 12.5),
          ),
          const SizedBox(height: 14),
          _deviceTile(
            name: 'Default System Routing',
            desc: 'Auto-routes to Bluetooth, headphones, or speaker',
            icon: Icons.speaker_group_rounded,
            selected: selectedName.startsWith('Default'),
            accent: accent,
            onTap: () async {
              try {
                final manager = AndroidAudioManager();
                await manager.setSpeakerphoneOn(false);
                await manager.clearCommunicationDevice();
                await manager.setMode(AndroidAudioHardwareMode.normal);
              } catch (_) {}
              await onSelected('Default output · Auto-route');
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
          const SizedBox(height: 8),
          if (devices.isNotEmpty)
            ...devices.map((d) {
              final t = d.type.name.toLowerCase();
              final isSpeaker = t.contains('speaker');
              final isHead = t.contains('head');
              final isBt = t.contains('bluetooth') || t.contains('ble');
              final label = d.name.isNotEmpty ? d.name : 'Audio Device';
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _deviceTile(
                  name: label,
                  desc: isSpeaker
                      ? 'Built-in Speaker'
                      : (isHead ? 'Wired Headphones' : (isBt ? 'Bluetooth Audio' : 'Audio Output')),
                  icon: isSpeaker
                      ? Icons.volume_up_rounded
                      : (isHead ? Icons.headphones_rounded : (isBt ? Icons.bluetooth_audio_rounded : Icons.speaker_rounded)),
                  selected: selectedName == label,
                  accent: accent,
                  onTap: () async {
                    try {
                      final manager = AndroidAudioManager();
                      if (isSpeaker) {
                        await manager.setMode(AndroidAudioHardwareMode.inCommunication);
                        await manager.setSpeakerphoneOn(true);
                      } else {
                        await manager.setMode(AndroidAudioHardwareMode.inCommunication);
                        await manager.setSpeakerphoneOn(false);
                        final comm = await manager.getAvailableCommunicationDevices();
                        if (comm.isNotEmpty) {
                          final match = comm.firstWhere(
                            (c) => c.productName == d.name || c.id.toString() == d.id,
                            orElse: () => comm.first,
                          );
                          await manager.setCommunicationDevice(match);
                        }
                      }
                    } catch (_) {}
                    await onSelected(label);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
              );
            })
          else
            _deviceTile(
              name: 'Phone Speaker',
              desc: 'Force output through built-in loudspeaker',
              icon: Icons.volume_up_rounded,
              selected: selectedName == 'Phone Speaker',
              accent: accent,
              onTap: () async {
                try {
                  final manager = AndroidAudioManager();
                  await manager.setMode(AndroidAudioHardwareMode.inCommunication);
                  await manager.setSpeakerphoneOn(true);
                } catch (_) {}
                await onSelected('Phone Speaker');
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
        ],
      ),
    ),
  );
}

Widget _deviceTile({
  required String name,
  required String desc,
  required IconData icon,
  required bool selected,
  required Color accent,
  required VoidCallback onTap,
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: selected ? accent.withValues(alpha: 0.14) : AppTheme.bg3,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: selected ? accent : AppTheme.glassBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: selected ? accent : AppTheme.panel,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: selected ? Colors.white : AppTheme.muted, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(color: AppTheme.text, fontWeight: FontWeight.bold, fontSize: 13.5)),
                Text(desc, style: const TextStyle(color: AppTheme.muted, fontSize: 11.5)),
              ],
            ),
          ),
          if (selected) Icon(Icons.check_circle_rounded, color: accent, size: 20),
        ],
      ),
    ),
  );
}
