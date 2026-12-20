import 'dart:ui';

class MusicRegion {
  final String code;
  final String name;
  final String gl;
  final List<String> queries;

  const MusicRegion({
    required this.code,
    required this.name,
    required this.gl,
    required this.queries,
  });

  String get displayLabel => code == 'GLOBAL' ? 'Global' : '$name ($code)';
}

class RegionService {
  static final RegExp _blockedShelfRe = RegExp(
    r'^(?:tamil\s+hits|indian\s+music)(?:\s|$|[·\-:])',
    caseSensitive: false,
  );

  static final RegExp _isoCodeRe = RegExp(r'^[A-Z]{2}$');

  static const List<MusicRegion> presetRegions = [
    MusicRegion(
      code: 'GLOBAL',
      name: 'Global',
      gl: 'US',
      queries: ['top global hits 2026', 'trending songs worldwide 2026'],
    ),
    MusicRegion(
      code: 'LK',
      name: 'Sri Lanka',
      gl: 'LK',
      queries: ['top songs Sri Lanka', 'trending Sinhala songs 2026'],
    ),
    MusicRegion(
      code: 'US',
      name: 'United States',
      gl: 'US',
      queries: ['top hits USA 2026', 'trending pop songs US'],
    ),
    MusicRegion(
      code: 'IN',
      name: 'India',
      gl: 'IN',
      queries: ['top songs India 2026', 'trending songs India'],
    ),
    MusicRegion(
      code: 'GB',
      name: 'United Kingdom',
      gl: 'GB',
      queries: ['top songs UK 2026', 'UK chart hits 2026'],
    ),
    MusicRegion(
      code: 'CA',
      name: 'Canada',
      gl: 'CA',
      queries: ['top songs Canada 2026', 'trending Canada hits'],
    ),
    MusicRegion(
      code: 'AU',
      name: 'Australia',
      gl: 'AU',
      queries: ['top songs Australia 2026', 'Australian chart hits'],
    ),
    MusicRegion(
      code: 'SG',
      name: 'Singapore',
      gl: 'SG',
      queries: ['top songs Singapore 2026', 'trending Singapore music'],
    ),
    MusicRegion(
      code: 'MY',
      name: 'Malaysia',
      gl: 'MY',
      queries: ['top songs Malaysia 2026', 'trending Malaysia music'],
    ),
    MusicRegion(
      code: 'AE',
      name: 'UAE',
      gl: 'AE',
      queries: ['top songs UAE 2026', 'trending Arabic pop hits'],
    ),
    MusicRegion(
      code: 'PK',
      name: 'Pakistan',
      gl: 'PK',
      queries: ['top songs Pakistan 2026', 'trending Pakistani songs'],
    ),
    MusicRegion(
      code: 'BD',
      name: 'Bangladesh',
      gl: 'BD',
      queries: ['top songs Bangladesh 2026', 'trending Bangla songs'],
    ),
    MusicRegion(
      code: 'DE',
      name: 'Germany',
      gl: 'DE',
      queries: ['top songs Germany 2026', 'German chart hits'],
    ),
    MusicRegion(
      code: 'FR',
      name: 'France',
      gl: 'FR',
      queries: ['top songs France 2026', 'French chart hits'],
    ),
    MusicRegion(
      code: 'JP',
      name: 'Japan',
      gl: 'JP',
      queries: ['top songs Japan 2026', 'J-Pop hits 2026'],
    ),
    MusicRegion(
      code: 'KR',
      name: 'South Korea',
      gl: 'KR',
      queries: ['top songs Korea 2026', 'K-Pop hits 2026'],
    ),
    MusicRegion(
      code: 'BR',
      name: 'Brazil',
      gl: 'BR',
      queries: ['top songs Brazil 2026', 'trending Brazilian music'],
    ),
  ];

  static final Map<String, MusicRegion> _byCode = {
    for (final r in presetRegions) r.code: r,
  };

  /// Returns true for YTM home/explore shelves that should be hidden on mobile
  /// ("Tamil Hits" and "Indian Music", including deduped "· Mix N" variants).
  static bool isBlockedHomeShelfTitle(String title) {
    final clean = title.trim();
    if (clean.isEmpty) return false;
    return _blockedShelfRe.hasMatch(clean);
  }

  /// Normalizes a persisted content region setting (`'auto'`, `'GLOBAL'`, or ISO-2).
  static String normalizeSetting(Object? raw) {
    final clean = (raw ?? '').toString().trim().toUpperCase();
    if (clean.isEmpty || clean == 'AUTO') return 'auto';
    if (clean == 'GLOBAL') return 'GLOBAL';
    if (_isoCodeRe.hasMatch(clean)) return clean;
    return 'auto';
  }

  /// Detects a 2-letter ISO country code from the device locale, defaulting to `'US'`.
  static String detectLocaleRegionCode([String? localeCountryCode]) {
    final raw = (localeCountryCode ?? PlatformDispatcher.instance.locale.countryCode ?? '')
        .trim()
        .toUpperCase();
    if (_isoCodeRe.hasMatch(raw)) return raw;
    return 'US';
  }

  /// Resolves a setting (`'auto'`, `'GLOBAL'`, or ISO-2 code) to a [MusicRegion].
  static MusicRegion resolveRegion(
    String? setting, {
    String? localeCountryCode,
  }) {
    final norm = normalizeSetting(setting);
    final code = norm == 'auto'
        ? detectLocaleRegionCode(localeCountryCode)
        : norm;
    final preset = _byCode[code];
    if (preset != null) return preset;
    return MusicRegion(
      code: code,
      name: code,
      gl: code,
      queries: ['top songs $code 2026', 'trending songs $code'],
    );
  }

  static String shelfTitleFor(MusicRegion region) {
    return region.code == 'GLOBAL'
        ? 'Global top songs'
        : 'Top songs in ${region.name}';
  }
}