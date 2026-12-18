import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../services/storage_service.dart';
import '../services/audio_player_service.dart';
import '../services/auth_sync_service.dart';
import '../services/dynamic_lyrics_config.dart';
import '../ui/theme.dart';

class ThemeProvider extends ChangeNotifier {
  final StorageService _storage = StorageService();
  final Map<String, ({double primary, double secondary, Color exact})> _paletteCache = {};

  double _hue = AppTheme.defaultOrchidHue;
  double _secondaryHue = 314.0;
  Color? _sampledAccent;
  dynamic _accentHueSetting = 'auto';
  bool _ambientColors = true;
  bool _isLightMode = false;
  String _wallpaper = '';
  double _wallpaperDim = 60.0;
  String _lyricsStyle = 'random';
  DynamicLyricsConfig _dynamicLyricsConfig = DynamicLyricsConfig.defaults;
  String _viz = 'liquid';
  String _fsViz = 'stardust';
  bool _notifLyrics = true;
  String _notifViz = 'random';
  bool _legacyMode = false;

  ThemeProvider() {
    load();
  }

  double get hue => _hue;
  double get secondaryHue => _secondaryHue;
  dynamic get accentHueSetting => _accentHueSetting;
  bool get ambientColors => _ambientColors;
  bool get isLightMode => _isLightMode;
  String get themeMode => _isLightMode ? 'light' : 'dark';
  String get wallpaper => _wallpaper;
  double get wallpaperDim => _wallpaperDim;
  String get lyricsStyle => _lyricsStyle;
  DynamicLyricsConfig get dynamicLyricsConfig => _dynamicLyricsConfig;
  String get viz => _viz;
  String get fsViz => _fsViz;
  bool get notifLyrics => _notifLyrics;
  String get notifViz => _notifViz;
  bool get legacyMode => _legacyMode;

  Color get accent => _sampledAccent ?? AppTheme.accentFromHue(_hue);
  Color get accentContrast => AppTheme.contrastInkFor(accent);
  Color get accentLight => AppTheme.accentLightFromHue(_hue);
  Color get accentDark => AppTheme.accentDarkFromHue(_hue);
  Color get accent2 => AppTheme.accentFromHue(_secondaryHue);

  Color get canvasBg => AppTheme.canvasBg(_isLightMode);
  Color get cardBg => AppTheme.cardBg(_isLightMode);
  Color get textPrimary => AppTheme.textPrimary(_isLightMode);
  Color get textMuted => AppTheme.textMuted(_isLightMode);
  Color get borderSubtle => AppTheme.borderSubtle(_isLightMode);

  void load() {
    final s = _storage.getSettingsMap();
    _accentHueSetting = s['accentHue'] ?? 'auto';
    _ambientColors = s['ambientColors'] != false;
    _isLightMode = s['themeMode'] == 'light';
    _wallpaper = s['wallpaper'] as String? ?? '';
    _wallpaperDim = (s['wallpaperDim'] as num?)?.toDouble() ?? 60.0;
    _lyricsStyle = s['lyricsStyle'] as String? ?? 'random';
    _dynamicLyricsConfig = DynamicLyricsConfig.fromJson(s['dynamicLyricsConfig']);
    _viz = s['viz'] as String? ?? 'liquid';
    _fsViz = s['fsViz'] as String? ?? 'stardust';
    _notifLyrics = s['notifLyrics'] != false;
    _notifViz = s['notifViz'] as String? ?? 'random';
    _legacyMode = s['legacyMode'] == true;

    if (!_ambientColors && _accentHueSetting is num) {
      _hue = (_accentHueSetting as num).toDouble();
      _secondaryHue = (_hue + 40) % 360;
      _sampledAccent = null;
    } else if (_accentHueSetting is num) {
      _hue = (_accentHueSetting as num).toDouble();
      _secondaryHue = (_hue + 40) % 360;
      _sampledAccent = null;
    } else {
      _hue = AppTheme.defaultOrchidHue;
      _secondaryHue = 314.0;
      _sampledAccent = null;
    }
    notifyListeners();
  }

  Future<void> setThemeMode(String mode) async {
    final nextLight = mode == 'light';
    if (_isLightMode == nextLight) return;
    _isLightMode = nextLight;
    await _storage.patchSettings({'themeMode': _isLightMode ? 'light' : 'dark'});
    AuthSyncService().scheduleAutoPush();
    notifyListeners();
  }

  Future<void> toggleThemeMode() => setThemeMode(_isLightMode ? 'dark' : 'light');

  Future<void> setWallpaper(String url) async {
    _wallpaper = url;
    await _storage.patchSettings({'wallpaper': url});
    AuthSyncService().scheduleAutoPush();
    notifyListeners();
  }

  Future<void> setWallpaperDim(double dim) async {
    _wallpaperDim = dim.clamp(0.0, 95.0);
    await _storage.patchSettings({'wallpaperDim': _wallpaperDim});
    AuthSyncService().scheduleAutoPush();
    notifyListeners();
  }

  Future<void> setAmbientColors(bool enabled) async {
    _ambientColors = enabled;
    await _storage.patchSettings({'ambientColors': enabled});
    AuthSyncService().scheduleAutoPush();
    if (!enabled) {
      _hue = AppTheme.defaultOrchidHue;
      _secondaryHue = 314.0;
      _sampledAccent = null;
    }
    notifyListeners();
  }

  Future<void> setAccentHue(dynamic hueSetting) async {
    _accentHueSetting = hueSetting;
    _sampledAccent = null;
    if (hueSetting == 'auto') {
      _ambientColors = true;
      await _storage.patchSettings({
        'accentHue': 'auto',
        'ambientColors': true,
      });
    } else {
      _ambientColors = false;
      _hue = (hueSetting as num).toDouble();
      _secondaryHue = (_hue + 40) % 360;
      await _storage.patchSettings({
        'accentHue': hueSetting,
        'ambientColors': false,
      });
    }
    notifyListeners();
  }

  Future<void> setLegacyMode(bool enabled) async {
    if (_legacyMode == enabled) return;
    _legacyMode = enabled;
    await _storage.patchSettings({'legacyMode': enabled});
    AuthSyncService().scheduleAutoPush();
    notifyListeners();
  }

  Future<void> setLyricsStyle(String style) async {
    _lyricsStyle = style;
    final preset = DynamicLyricsConfig.getPresetByStyleId(style);
    if (preset != null) {
      _dynamicLyricsConfig = preset.config.copyWith(presetName: preset.name, outline: false);
      await _storage.patchSettings({
        'lyricsStyle': style,
        'dynamicLyricsConfig': _dynamicLyricsConfig.toJson(),
      });
    } else {
      await _storage.patchSettings({'lyricsStyle': style});
    }
    AuthSyncService().scheduleAutoPush();
    notifyListeners();
  }

  Future<void> setDynamicLyricsConfig(
    DynamicLyricsConfig config, {
    String? styleId,
  }) async {
    _dynamicLyricsConfig = config.copyWith(outline: false);
    if (styleId != null && DynamicLyricsConfig.allValidLyricStyles.contains(styleId)) {
      _lyricsStyle = styleId;
    }
    await _storage.patchSettings({
      if (styleId != null) 'lyricsStyle': _lyricsStyle,
      'dynamicLyricsConfig': _dynamicLyricsConfig.toJson(),
    });
    AuthSyncService().scheduleAutoPush();
    notifyListeners();
  }

  Future<void> setViz(String v) async {
    _viz = v;
    await _storage.patchSettings({'viz': v});
    notifyListeners();
  }

  Future<void> setFsViz(String v) async {
    _fsViz = v;
    await _storage.patchSettings({'fsViz': v});
    notifyListeners();
  }

  Future<void> setNotifLyrics(bool on) async {
    _notifLyrics = on;
    await _storage.patchSettings({'notifLyrics': on});
    AudioPlayerService().reloadFromSyncedSettings();
    notifyListeners();
  }

  Future<void> setNotifViz(String mode) async {
    _notifViz = mode;
    await _storage.patchSettings({'notifViz': mode});
    AudioPlayerService().reloadFromSyncedSettings();
    notifyListeners();
  }

  /// Sets an exact vibrant color directly (used in tests or preset previews).
  void applyExactAccentForTest(Color color) {
    final hsl = HSLColor.fromColor(color);
    _hue = hsl.hue;
    _secondaryHue = (_hue + 42.0) % 360;
    _sampledAccent = color;
    notifyListeners();
  }

  /// Extracts dominant rich color from RGBA pixels, ignoring near-black, near-white,
  /// and washed-out gray tones, falling back to calm orchid purple when empty.
  static ({double primary, double secondary, Color exact})? extractPaletteFromRgba(
    List<int> bytes,
  ) {
    final bins = List<double>.filled(36, 0.0);
    final binR = List<double>.filled(36, 0.0);
    final binG = List<double>.filled(36, 0.0);
    final binB = List<double>.filled(36, 0.0);
    final binW = List<double>.filled(36, 0.0);

    for (int i = 0; i + 3 < bytes.length; i += 4) {
      final r = bytes[i] / 255.0;
      final g = bytes[i + 1] / 255.0;
      final b = bytes[i + 2] / 255.0;
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final d = maxC - minC;
      final light = (maxC + minC) / 2.0;
      final sat = maxC == minC ? 0.0 : d / (1.0 - (2.0 * light - 1.0).abs()).clamp(0.001, 1.0);
      // Ignore near-black, near-white, and washed-out gray tones
      if (d < 0.14 || sat < 0.20 || light < 0.08 || light > 0.90 || maxC < 0.14 || minC > 0.88) {
        continue;
      }

      double h;
      if (maxC == r) {
        h = ((g - b) / d) % 6;
      } else if (maxC == g) {
        h = (b - r) / d + 2;
      } else {
        h = (r - g) / d + 4;
      }
      h = (h * 60 + 360) % 360;
      final weight = sat * sat * maxC;
      final bin = ((h / 10).floor()) % 36;
      bins[bin] += weight;
      binR[bin] += bytes[i] * weight;
      binG[bin] += bytes[i + 1] * weight;
      binB[bin] += bytes[i + 2] * weight;
      binW[bin] += weight;
    }

    int bestBin = 0;
    double bestScore = -1;
    for (int b = 0; b < 36; b++) {
      if (bins[b] > bestScore) {
        bestScore = bins[b];
        bestBin = b;
      }
    }

    if (bestScore <= 0 || binW[bestBin] <= 0) return null;

    final primary = bestBin * 10.0 + 5.0;
    int secBin = bestBin;
    double secScore = -1;
    for (int b = 0; b < 36; b++) {
      final dist = math.min((b - bestBin).abs(), 36 - (b - bestBin).abs());
      if (dist >= 4 && bins[b] > secScore) {
        secScore = bins[b];
        secBin = b;
      }
    }
    final sec = secScore > 0 ? secBin * 10.0 + 5.0 : (primary + 42.0) % 360;
    final avgR = (binR[bestBin] / binW[bestBin]).round().clamp(0, 255);
    final avgG = (binG[bestBin] / binW[bestBin]).round().clamp(0, 255);
    final avgB = (binB[bestBin] / binW[bestBin]).round().clamp(0, 255);

    return (
      primary: primary,
      secondary: sec,
      exact: Color.fromARGB(255, avgR, avgG, avgB),
    );
  }

  /// Samples pixels of album cover artwork and shifts the UI hue & aurora orbs,
  /// falling back to calm orchid purple when artwork cannot be sampled.
  Future<void> applyAccentFromThumb(String? thumbUrl) async {
    if (!_ambientColors || _accentHueSetting != 'auto') return;
    if (thumbUrl == null || thumbUrl.isEmpty) {
      _hue = AppTheme.defaultOrchidHue;
      _secondaryHue = 314.0;
      _sampledAccent = null;
      notifyListeners();
      return;
    }

    if (_paletteCache.containsKey(thumbUrl)) {
      final cached = _paletteCache[thumbUrl]!;
      _hue = cached.primary;
      _secondaryHue = cached.secondary;
      _sampledAccent = cached.exact;
      notifyListeners();
      return;
    }

    try {
      final resp = await http
          .get(Uri.parse(thumbUrl))
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
        _fallbackToOrchid();
        return;
      }

      final codec = await ui.instantiateImageCodec(
        resp.bodyBytes,
        targetWidth: 24,
        targetHeight: 24,
      );
      final frame = await codec.getNextFrame();
      final bd = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      if (bd == null) {
        _fallbackToOrchid();
        return;
      }

      final parsed = extractPaletteFromRgba(bd.buffer.asUint8List());
      if (parsed != null) {
        _paletteCache[thumbUrl] = parsed;
        _hue = parsed.primary;
        _secondaryHue = parsed.secondary;
        _sampledAccent = parsed.exact;
        notifyListeners();
      } else {
        _fallbackToOrchid();
      }
    } catch (_) {
      _fallbackToOrchid();
    }
  }

  void _fallbackToOrchid() {
    _hue = AppTheme.defaultOrchidHue;
    _secondaryHue = 314.0;
    _sampledAccent = null;
    notifyListeners();
  }
}
