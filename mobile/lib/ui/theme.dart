import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/library_provider.dart';
import '../providers/theme_provider.dart';

class AppTheme {
  // Calm orchid purple fallback (#A855F7 -> hue 276)
  static const double defaultOrchidHue = 276.0;

  // Dark mode palette (default)
  static const Color bg = Color(0xFF07090E);
  static const Color bg2 = Color(0xFF0D1017);
  static const Color bg3 = Color(0x13FFFFFF);
  static const Color panel = Color(0xCC0E121C);
  static const Color panelCard = Color(0xB8141824);
  static const Color panelOpaque = Color(0xF00B0E16);
  static const Color sidebarBg = Color(0xEB0B0E16);
  static const Color playerbarBg = Color(0xEB0A0D14);
  static const Color line = Color(0x14FFFFFF);
  static const Color glassBorder = Color(0x1AFFFFFF);
  static const Color glassBorderHover = Color(0x38FFFFFF);
  static const Color text = Color(0xFFEEF2F8);
  static const Color muted = Color(0xFF95A0B5);

  // Light mode palette
  static const Color lightBg = Color(0xFFF3F5FA);
  static const Color lightBg2 = Color(0xFFFFFFFF);
  static const Color lightBg3 = Color(0x0F0F172A);
  static const Color lightPanel = Color(0xCCFFFFFF);
  static const Color lightPanelCard = Color(0xE8FFFFFF);
  static const Color lightPanelOpaque = Color(0xF5FFFFFF);
  static const Color lightPlayerbarBg = Color(0xE6FFFFFF);
  static const Color lightLine = Color(0x140F172A);
  static const Color lightGlassBorder = Color(0x1A0F172A);
  static const Color lightText = Color(0xFF111827);
  static const Color lightMuted = Color(0xFF4B5563);

  static const Color accent = Color(0xFFA855F7);
  static const Color accent2 = Color(0xFF7E22CE);
  static const Color accent3 = Color(0xFFEC4899);
  static const Color accentLight = Color(0xFFC084FC);
  static const Color accentDark = Color(0xFF7E22CE);
  static const Color accentPink = Color(0xFFEC4899);
  static const Color subtitle = Color(0xFFC084FC);

  static const Duration themeTransitionDuration = Duration(milliseconds: 660);

  static Color canvasBg(bool isLight) => isLight ? lightBg : bg;
  static Color cardBg(bool isLight) => isLight ? lightPanelCard : panelCard;
  static Color glassOverlayBg(bool isLight) => isLight ? lightPanel : panel;
  static Color textPrimary(bool isLight) => isLight ? lightText : text;
  static Color textMuted(bool isLight) => isLight ? lightMuted : muted;
  static Color borderSubtle(bool isLight) => isLight ? lightGlassBorder : glassBorder;

  /// Picks deep dark ink (#0B0D14) or crisp white (#FFFFFF) whichever
  /// achieves stronger WCAG contrast against [background].
  static Color contrastInkFor(Color background) {
    final lum = background.computeLuminance();
    const darkInk = Color(0xFF0B0D14);
    final lumDark = darkInk.computeLuminance();
    final contrastWithWhite = 1.05 / (lum + 0.05);
    final contrastWithDark = (lum + 0.05) / (lumDark + 0.05);
    return contrastWithDark >= contrastWithWhite ? darkInk : Colors.white;
  }

  static const List<Map<String, String>> wallpaperPresets = [
    {'id': 'none', 'name': 'None (Default)', 'url': ''},
    {
      'id': 'dark_studio',
      'name': 'Dark Studio',
      'url':
          'https://images.unsplash.com/photo-1598488035139-bdbb2231ce04?q=80&w=1600',
    },
    {
      'id': 'cyber_neon',
      'name': 'Cyber Neon',
      'url':
          'https://images.unsplash.com/photo-1508739773434-c26b3d09e071?q=80&w=1600',
    },
    {
      'id': 'sunset_waves',
      'name': 'Sunset Waves',
      'url':
          'https://images.unsplash.com/photo-1507525428034-b723cf961d3e?q=80&w=1600',
    },
    {
      'id': 'vinyl_lounge',
      'name': 'Vinyl Lounge',
      'url':
          'https://images.unsplash.com/photo-1539185441755-769473a23570?q=80&w=1600',
    },
  ];

  static const List<Map<String, dynamic>> accentPresets = [
    {'id': 'auto', 'name': 'Album Dynamic', 'hue': 'auto', 'color': 0xFFA855F7},
    {'id': 'violet', 'name': 'Orchid', 'hue': 276, 'color': 0xFFA855F7},
    {'id': 'cyan', 'name': 'Cyber Cyan', 'hue': 190, 'color': 0xFF06B6D4},
    {'id': 'emerald', 'name': 'Emerald', 'hue': 155, 'color': 0xFF10B981},
    {'id': 'orange', 'name': 'Amber Gold', 'hue': 38, 'color': 0xFFF59E0B},
    {'id': 'rose', 'name': 'Rose', 'hue': 340, 'color': 0xFFF43F5E},
  ];

  static Color accentFromHue(double hue) {
    return HSLColor.fromAHSL(1.0, hue % 360, 0.84, 0.62).toColor();
  }

  static Color accentLightFromHue(double hue) {
    return HSLColor.fromAHSL(1.0, hue % 360, 0.86, 0.74).toColor();
  }

  static Color accentDarkFromHue(double hue) {
    return HSLColor.fromAHSL(1.0, hue % 360, 0.78, 0.46).toColor();
  }

  static ThemeData buildTheme(double hue, {bool isLight = false, Color? exactAccent}) {
    final primary = exactAccent ?? accentFromHue(hue);
    final secondary = accentLightFromHue(hue);
    final onPrimary = contrastInkFor(primary);
    final scaffold = canvasBg(isLight);
    final surface = isLight ? lightPanelOpaque : panelOpaque;
    final fg = textPrimary(isLight);
    final sub = textMuted(isLight);
    final border = borderSubtle(isLight);

    return ThemeData(
      brightness: isLight ? Brightness.light : Brightness.dark,
      scaffoldBackgroundColor: scaffold,
      primaryColor: primary,
      fontFamily: 'Roboto',
      colorScheme: (isLight ? const ColorScheme.light() : const ColorScheme.dark()).copyWith(
        primary: primary,
        onPrimary: onPrimary,
        secondary: secondary,
        surface: surface,
        onSurface: fg,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: fg,
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isLight ? const Color(0xFFFFFFFF) : const Color(0xFF101420),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isLight ? const Color(0xFFFFFFFF) : const Color(0xFF141926),
        contentTextStyle: TextStyle(color: fg, fontSize: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: border),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      textTheme: (isLight ? ThemeData.light() : ThemeData.dark()).textTheme.apply(
        bodyColor: fg,
        displayColor: fg,
      ),
      hintColor: sub,
    );
  }

  static ThemeData get darkTheme => buildTheme(defaultOrchidHue, isLight: false);

  static bool isLegacyMode(BuildContext context) {
    try {
      return Provider.of<ThemeProvider>(context).legacyMode;
    } catch (_) {
      return false;
    }
  }

  static bool isLightMode(BuildContext context) {
    try {
      return Provider.of<ThemeProvider>(context).isLightMode;
    } catch (_) {
      return false;
    }
  }

  static bool isLowResourceMode(BuildContext context) {
    try {
      return Provider.of<LibraryProvider>(context).lowResourceMode;
    } catch (_) {
      return false;
    }
  }

  static BoxDecoration liquidGlassDecoration({
    double borderRadius = 20,
    Color? tint,
    Color? borderColor,
    Color? glowColor,
    bool elevated = false,
    bool strong = false,
    bool isLight = false,
  }) {
    final baseTint = tint ??
        (isLight
            ? (strong ? const Color(0xDCFFFFFF) : const Color(0xCCFFFFFF))
            : const Color(0x8E101524));
    return BoxDecoration(
      borderRadius: BorderRadius.circular(borderRadius),
      color: baseTint,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isLight
            ? [
                Colors.white.withValues(alpha: strong ? 0.92 : 0.84),
                Colors.white.withValues(alpha: strong ? 0.70 : 0.60),
              ]
            : [
                Colors.white.withValues(alpha: strong ? 0.22 : 0.14),
                Colors.white.withValues(alpha: strong ? 0.045 : 0.025),
                Colors.white.withValues(alpha: strong ? 0.11 : 0.07),
              ],
      ),
      border: Border.all(
        color: borderColor ??
            (isLight
                ? const Color(0x1A0F172A)
                : Colors.white.withValues(alpha: strong ? 0.28 : 0.18)),
        width: 1.05,
      ),
      boxShadow: [
        BoxShadow(
          color: (isLight ? const Color(0xFF0F172A) : Colors.black)
              .withValues(alpha: isLight ? (elevated ? 0.12 : 0.06) : (elevated ? 0.42 : 0.26)),
          blurRadius: elevated ? 26 : 16,
          offset: Offset(0, elevated ? 10 : 6),
        ),
        if (glowColor != null)
          BoxShadow(
            color: glowColor.withValues(alpha: isLight ? 0.18 : 0.24),
            blurRadius: 20,
            spreadRadius: -2,
          ),
      ],
    );
  }

  static Widget liquidGlassSurface({
    required Widget child,
    double borderRadius = 20,
    Color? tint,
    Color? borderColor,
    Color? glowColor,
    double blurSigma = 12,
    bool enableBlur = false,
    bool elevated = false,
    bool strong = false,
    bool isLight = false,
    EdgeInsetsGeometry? padding,
  }) {
    final radius = BorderRadius.circular(borderRadius);
    final box = AnimatedContainer(
      duration: themeTransitionDuration,
      curve: Curves.easeOutCubic,
      padding: padding,
      decoration: liquidGlassDecoration(
        borderRadius: borderRadius,
        tint: tint,
        borderColor: borderColor,
        glowColor: glowColor,
        elevated: elevated,
        strong: strong,
        isLight: isLight,
      ),
      child: child,
    );
    if (!enableBlur) {
      return ClipRRect(borderRadius: radius, child: box);
    }
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: box,
      ),
    );
  }
}
