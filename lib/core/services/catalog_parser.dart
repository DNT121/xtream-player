import '../models/media_models.dart';

class ParsedTitle {
  const ParsedTitle({
    required this.cleanTitle,
    this.qualityBadge,
    this.languageTag,
    this.countryCode,
    this.isHevc = false,
    this.is3d = false,
    this.isFinished = false,
    this.year,
    this.extraTags = const [],
    this.isDivider = false,
  });

  final String cleanTitle;
  final String? qualityBadge;
  final String? languageTag;
  final String? countryCode;
  final bool isHevc;
  final bool is3d;
  final bool isFinished;
  final int? year;
  final List<String> extraTags;
  final bool isDivider;
}

class CatalogParser {
  static final _pipeTokenRegex = RegExp(r'\|([^|]{1,40})\|');
  static final _bracketTokenRegex = RegExp(r'\[(4K\+?|UHD|FHD|HD|SD|3D|HEVC|VF|VOSTFR|MULTI|FR|AR|DZ|US|UK|EN)\]', caseSensitive: false);
  static final _yearParenRegex = RegExp(r'\(((?:19|20)\d{2})(?:\s+(MULTI|MULLTI|VOSTFR|VF))?\)', caseSensitive: false);
  static final _trailingLiveQualityRegex = RegExp(r'\b(4K|UHD|FHD|HD|SD|LOW)\b', caseSensitive: false);
  static final _dividerCharRegex = RegExp(r'[▼▲▀▄■█▬━═]{2,}|-{4,}|={4,}|\*{4,}');
  static final _yearStandaloneRegex = RegExp(r'\b((?:19|20)\d{2})\b');
  static final _normalizeKeyRegex = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  static const _knownCountryCodes = {
    'AF', 'AL', 'AR', 'AT', 'AU', 'BE', 'BG', 'BR', 'CA', 'CH', 'CN', 'CS',
    'DE', 'DK', 'DZ', 'EG', 'EN', 'ES', 'EU', 'FI', 'FR', 'GB', 'GR', 'HR',
    'HU', 'IE', 'IL', 'IN', 'IR', 'IT', 'JP', 'KR', 'KW', 'LB', 'MA', 'MX',
    'NL', 'NO', 'PL', 'PT', 'RO', 'RS', 'RU', 'SA', 'SE', 'TN', 'TR', 'UA',
    'UK', 'US', 'USA',
  };

  /// Detects decorative provider separator channels like:
  ///   ▼-▼-|ES| ESPAGNE |ES|-▼-▼
  ///   ▀▄ USA ▀▄ beIN SPORTS ▄▀▄
  ///   ------▼|CA|-CHAINES.CANADIENNES-|CA|▼------
  static bool isDividerName(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return true;
    return _dividerCharRegex.hasMatch(s) ||
        s.startsWith('▼') ||
        s.startsWith('▀') ||
        s.startsWith('▄') ||
        s.startsWith('---') ||
        s.startsWith('###');
  }

  static String cleanDividerLabel(String raw) {
    var s = raw
        .replaceAll(RegExp(r'[▼▲▀▄■█▬━═\-_*#]+'), ' ')
        .replaceAll(_pipeTokenRegex, ' ')
        .replaceAll(RegExp(r'\.'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.isEmpty) return raw.trim();
    return s;
  }

  static ParsedTitle parseVodOrSeries(String rawName) {
    var s = rawName.replaceAll('\u00A0', ' ').trim();
    String? quality;
    String? language;
    String? country;
    var isHevc = false;
    var is3d = false;
    var isFinished = false;
    int? year;
    final extraTags = <String>[];

    // 1. Extract pipe-delimited tags like |FHD|, |4K+|, |HEVC|, |FIN|, |Morgan Freeman|
    s = s.replaceAllMapped(_pipeTokenRegex, (m) {
      final token = (m.group(1) ?? '').trim();
      final upper = token.toUpperCase();
      if (upper == '4K+' || upper == '4K' || upper == 'UHD') {
        quality ??= upper == 'UHD' ? '4K' : upper;
        return ' ';
      }
      if (upper == 'FHD' || upper == 'HD' || upper == 'SD') {
        quality ??= upper;
        return ' ';
      }
      if (upper == '3D') {
        is3d = true;
        return ' ';
      }
      if (upper == 'HEVC' || upper == 'H265' || upper == 'X265') {
        isHevc = true;
        return ' ';
      }
      if (upper == 'FIN' || upper == 'END' || upper == 'COMPLETE') {
        isFinished = true;
        return ' ';
      }
      if (upper == 'MULTI' || upper == 'MULLTI') {
        language ??= 'MULTI';
        return ' ';
      }
      if (upper == 'VOSTFR' || upper == 'VF') {
        language ??= upper;
        return ' ';
      }
      if (_knownCountryCodes.contains(upper)) {
        country ??= upper;
        return ' ';
      }
      if (token.isNotEmpty) {
        extraTags.add(token);
      }
      return ' ';
    });

    // 2. Remove stray trailing pipe artifacts like "|HEVC||"
    s = s.replaceAll(RegExp(r'\s*\|\s*'), ' ');

    // 3. Extract bracket tags [4K], [FHD], etc.
    s = s.replaceAllMapped(_bracketTokenRegex, (m) {
      final upper = (m.group(1) ?? '').toUpperCase();
      if (upper == '4K+' || upper == '4K' || upper == 'UHD') {
        quality ??= upper == 'UHD' ? '4K' : upper;
      } else if (upper == 'FHD' || upper == 'HD' || upper == 'SD') {
        quality ??= upper;
      } else if (upper == '3D') {
        is3d = true;
      } else if (upper == 'HEVC') {
        isHevc = true;
      } else if (upper == 'MULTI' || upper == 'VOSTFR' || upper == 'VF') {
        language ??= upper;
      } else if (_knownCountryCodes.contains(upper)) {
        country ??= upper;
      }
      return ' ';
    });

    // 4. Parse "(2025 MULTI)" or "(2025)" year tags cleanly
    s = s.replaceAllMapped(_yearParenRegex, (m) {
      final y = int.tryParse(m.group(1) ?? '');
      if (y != null && y >= 1900 && y <= 2035) {
        year ??= y;
      }
      final lang = (m.group(2) ?? '').toUpperCase();
      if (lang.isNotEmpty) {
        language ??= lang == 'MULLTI' ? 'MULTI' : lang;
      }
      return ' ';
    });

    // 5. Fallback standalone year extraction (don't strip from title, e.g. "2029")
    if (year == null) {
      final ym = _yearStandaloneRegex.firstMatch(s);
      if (ym != null) {
        final y = int.tryParse(ym.group(1) ?? '');
        if (y != null && y >= 1920 && y <= 2035) year = y;
      }
    }

    // 6. Clean inline trailing quality markers when obvious (e.g. "Madres paralelas HD")
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (quality == null) {
      final m = RegExp(r'\s+(4K|FHD|HD|SD)$', caseSensitive: false).firstMatch(s);
      if (m != null) {
        quality = m.group(1)!.toUpperCase();
        s = s.substring(0, m.start).trim();
      }
    }

    if (s.isEmpty) s = rawName.trim();

    return ParsedTitle(
      cleanTitle: s,
      qualityBadge: quality,
      languageTag: language,
      countryCode: country,
      isHevc: isHevc,
      is3d: is3d,
      isFinished: isFinished,
      year: year,
      extraTags: extraTags,
    );
  }

  static ParsedTitle parseLiveChannel(String rawName) {
    final trimmed = rawName.replaceAll('\u00A0', ' ').trim();
    if (isDividerName(trimmed)) {
      return ParsedTitle(
        cleanTitle: cleanDividerLabel(trimmed),
        isDivider: true,
      );
    }

    var s = trimmed;
    String? country;
    String? quality;
    final tags = <String>[];

    // Pipe prefix like |FR| TF1 FHD or |DAZN LIGUE 1+| La chaine FHD
    s = s.replaceAllMapped(_pipeTokenRegex, (m) {
      final token = (m.group(1) ?? '').trim();
      final upper = token.toUpperCase();
      if (_knownCountryCodes.contains(upper)) {
        country ??= upper == 'USA' ? 'US' : upper;
        return ' ';
      }
      if (upper == '4K' || upper == 'FHD' || upper == 'HD' || upper == 'SD') {
        quality ??= upper;
        return ' ';
      }
      return '$token ';
    });

    // Bracket tags [4K], [HD]
    s = s.replaceAllMapped(_bracketTokenRegex, (m) {
      final upper = (m.group(1) ?? '').toUpperCase();
      if (upper == '4K+' || upper == '4K' || upper == 'UHD') {
        quality ??= '4K';
      } else if (upper == 'FHD' || upper == 'HD' || upper == 'SD') {
        quality ??= upper;
      } else if (_knownCountryCodes.contains(upper)) {
        country ??= upper;
      }
      return ' ';
    });

    // Useful parenthetical markers
    for (final marker in ['50 FPS', 'DOUBLE AUDIO', 'LIVE MATCH ONLY', 'LOW']) {
      if (s.toUpperCase().contains('($marker)')) {
        tags.add(marker);
        s = s.replaceAll(RegExp('\\(${RegExp.escape(marker)}\\)', caseSensitive: false), ' ');
      }
    }

    // Quality token inside live name
    if (quality == null) {
      final qm = _trailingLiveQualityRegex.firstMatch(s);
      if (qm != null) {
        final q = qm.group(1)!.toUpperCase();
        if (q == '4K' || q == 'UHD') {
          quality = '4K';
        } else if (q == 'LOW') {
          tags.add('LOW');
        } else {
          quality = q;
        }
      }
    }

    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.isEmpty) s = trimmed;

    return ParsedTitle(
      cleanTitle: s,
      qualityBadge: quality,
      countryCode: country,
      extraTags: tags,
    );
  }

  /// Generates a stable grouping key so duplicate |SD| / |FHD| / |4K| / |VOSTFR|
  /// versions of the same Movie or Series collapse into one card.
  static String buildGroupKey({
    required MediaType type,
    required String cleanTitle,
    int? year,
    String? tmdbId,
  }) {
    final prefix = type == MediaType.vod ? 'vod' : 'series';
    final cleanTmdb = tmdbId?.trim() ?? '';
    if (cleanTmdb.isNotEmpty && cleanTmdb != '0' && cleanTmdb.toLowerCase() != 'null') {
      return '${prefix}_tmdb_$cleanTmdb';
    }
    final normalized = cleanTitle
        .toLowerCase()
        .replaceAll(_normalizeKeyRegex, '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    final y = year?.toString() ?? '0';
    return '${prefix}_t_${normalized}_$y';
  }

  static List<VodGroup> groupVodItems(List<VodItem> items) {
    final map = <String, List<VodItem>>{};
    for (final item in items) {
      map.putIfAbsent(item.groupKey, () => []).add(item);
    }
    final groups = <VodGroup>[];
    for (final entry in map.entries) {
      final list = entry.value
        ..sort((a, b) {
          final qr = b.qualityRank.compareTo(a.qualityRank);
          if (qr != 0) return qr;
          final aMulti = a.languageTag == 'MULTI' ? 1 : 0;
          final bMulti = b.languageTag == 'MULTI' ? 1 : 0;
          if (bMulti != aMulti) return bMulti - aMulti;
          return b.addedTs.compareTo(a.addedTs);
        });
      groups.add(VodGroup(groupKey: entry.key, primary: list.first, versions: list));
    }
    return groups;
  }

  static List<SeriesGroup> groupSeriesItems(List<SeriesItem> items) {
    final map = <String, List<SeriesItem>>{};
    for (final item in items) {
      map.putIfAbsent(item.groupKey, () => []).add(item);
    }
    final groups = <SeriesGroup>[];
    for (final entry in map.entries) {
      final list = entry.value
        ..sort((a, b) {
          final qr = b.qualityRank.compareTo(a.qualityRank);
          if (qr != 0) return qr;
          final aMulti = a.languageTag == 'MULTI' ? 1 : 0;
          final bMulti = b.languageTag == 'MULTI' ? 1 : 0;
          if (bMulti != aMulti) return bMulti - aMulti;
          return b.lastModifiedTs.compareTo(a.lastModifiedTs);
        });
      groups.add(SeriesGroup(groupKey: entry.key, primary: list.first, versions: list));
    }
    return groups;
  }
}
