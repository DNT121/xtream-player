import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class ExternalSubtitle {
  const ExternalSubtitle({
    required this.id,
    required this.language,
    required this.displayLanguage,
    required this.name,
    required this.downloadUrl,
    required this.format,
    required this.source,
    this.isHearingImpaired = false,
    this.ratingOutOf10 = 0,
    this.voteCount = 0,
    this.downloadCount = 0,
    this.badCount = 0,
    this.isFeatured = false,
    this.encoding,
    this.matchedBy,
    this.rankScore = 0,
  });

  final String id;
  final String language; // 'ar' or 'it'
  final String displayLanguage; // 'Arabic' or 'Italian'
  final String name;
  final String downloadUrl;
  final String format; // 'srt', 'ass', 'vtt', 'zip', 'gz'
  final String source; // 'OpenSubtitles', 'OS-v3', 'SubDL', 'Wyzie'
  final bool isHearingImpaired;
  final double ratingOutOf10; // normalized 0..10
  final int voteCount;
  final int downloadCount;
  final int badCount;
  final bool isFeatured;
  final String? encoding;
  final String? matchedBy; // 'imdbid', 'tmdb', 'query', etc.
  final double rankScore; // composite quality score 0..100

  double get ratingOutOf5 => ratingOutOf10 / 2.0;

  ExternalSubtitle copyWithScore(double score) => ExternalSubtitle(
        id: id,
        language: language,
        displayLanguage: displayLanguage,
        name: name,
        downloadUrl: downloadUrl,
        format: format,
        source: source,
        isHearingImpaired: isHearingImpaired,
        ratingOutOf10: ratingOutOf10,
        voteCount: voteCount,
        downloadCount: downloadCount,
        badCount: badCount,
        isFeatured: isFeatured,
        encoding: encoding,
        matchedBy: matchedBy,
        rankScore: score,
      );
}

class SubtitleSearchResult {
  const SubtitleSearchResult({
    required this.items,
    this.errors = const [],
    this.resolvedImdbId,
  });

  final List<ExternalSubtitle> items;
  final List<String> errors;
  final String? resolvedImdbId;
}

class SubtitleService {
  SubtitleService({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 25),
              headers: const {'User-Agent': 'XtreamPlayer/1.0'},
            ));

  final Dio _dio;
  final Map<String, String> _imdbCache = {};

  /// IMDb-style Bayesian prior parameters (0..10 scale).
  /// `priorVotes = 20` ensures a 5.0/5 (10/10) file with 2 votes scores lower
  /// than a 4.3/5 (8.6/10) file backed by 100+ votes!
  static const double bayesianPriorRating = 6.8;
  static const double bayesianPriorVotes = 20.0;

  /// Computes a composite 0..100 quality score for ranking subtitles best → worst.
  ///
  /// Breakdown:
  /// - Bayesian weighted rating (0..45 pts): trusts high vote counts over 1–2 vote outliers
  /// - Log-scaled downloads (0..25 pts): community adoption without letting spam dominate
  /// - Match & technical quality (0..12 pts): IMDb/TMDB exact match, resolution match, UTF-8
  /// - Curation & cleanliness (0..10 pts): featured flag, non-HI preference, human vs AI
  /// - Bad-report / low-rating penalty (up to -35 pts): pushes broken/mis-synced subs down
  static double computeRankScore(
    ExternalSubtitle sub, {
    String? targetQuality, // e.g. '4K', 'FHD', 'HD', 'SD'
    bool targetIsHevc = false,
  }) {
    // 1. Bayesian weighted rating (0..45 pts)
    final v = sub.voteCount > 0 ? sub.voteCount.toDouble() : 0.0;
    final r = sub.ratingOutOf10.clamp(0.0, 10.0);
    final hasValidRating = v > 0 && r > 0;
    final bayesianRating = hasValidRating
        ? (v * r + bayesianPriorVotes * bayesianPriorRating) /
            (v + bayesianPriorVotes)
        : bayesianPriorRating;
    final ratingPts = (bayesianRating / 10.0) * 45.0;

    // 2. Logarithmic download popularity (0..25 pts)
    // 10 DL ≈ 4.7 | 1k DL ≈ 13.6 | 10k DL ≈ 18.2 | 100k DL ≈ 22.7
    final dlPts = sub.downloadCount > 0
        ? (math.log(sub.downloadCount + 1) / math.ln10 / 5.5).clamp(0.0, 1.0) * 25.0
        : 4.0; // neutral small floor for sources that omit download counts (OS-v3/Wyzie)

    // 3. Match, resolution & encoding metadata (0..12 pts)
    var metaPts = 0.0;
    if (sub.matchedBy == 'imdbid' || sub.matchedBy == 'tmdb') {
      metaPts += 5.0;
    } else if (sub.matchedBy == 'query') {
      metaPts += 1.5;
    }

    final lowerName = sub.name.toLowerCase();
    final qUpper = (targetQuality ?? '').toUpperCase();
    if (qUpper.isNotEmpty) {
      if (qUpper.startsWith('4K') &&
          (lowerName.contains('2160p') || lowerName.contains('4k') || lowerName.contains('uhd'))) {
        metaPts += 4.0;
      } else if (qUpper == 'FHD' && lowerName.contains('1080p')) {
        metaPts += 4.0;
      } else if (qUpper == 'HD' && (lowerName.contains('720p') || lowerName.contains('web'))) {
        metaPts += 3.0;
      } else if (lowerName.contains('web') || lowerName.contains('bluray') || lowerName.contains('brrip')) {
        metaPts += 2.0;
      }
    } else if (lowerName.contains('web-dl') || lowerName.contains('amzn') || lowerName.contains('bluray')) {
      metaPts += 2.5;
    }

    if (targetIsHevc && (lowerName.contains('hevc') || lowerName.contains('x265') || lowerName.contains('h.265'))) {
      metaPts += 1.0;
    }

    final encUpper = (sub.encoding ?? '').toUpperCase();
    if (encUpper.contains('UTF') || sub.source == 'OS-v3') {
      metaPts += 2.0;
    }
    if (sub.format == 'srt' || sub.format == 'gz' || sub.format == 'ass') {
      metaPts += 1.0;
    }
    metaPts = metaPts.clamp(0.0, 12.0);

    // 4. Curation & cleanliness (0..10 pts)
    var cleanPts = 0.0;
    if (sub.isFeatured) cleanPts += 6.0;
    if (!sub.isHearingImpaired) cleanPts += 4.0;
    if (lowerName.contains('machine') || lowerName.contains('auto-translate') || lowerName.contains('(ai)')) {
      cleanPts -= 3.0;
    }

    // 5. Penalties for bad reports or strongly downvoted subtitles
    var penalty = 0.0;
    if (sub.badCount > 0) {
      penalty += (sub.badCount * 8.0).clamp(0.0, 35.0);
    }
    if (hasValidRating && sub.voteCount >= 5 && r < 5.0) {
      penalty += ((5.0 - r) * 3.0).clamp(0.0, 15.0);
    }

    return (ratingPts + dlPts + metaPts + cleanPts - penalty).clamp(0.0, 100.0);
  }

  /// Searches **zero-API-key** open subtitle sources (OpenSubtitles REST +
  /// OpenSubtitles v3 via Cinemeta IMDb lookup) PLUS optional **SubDL** /
  /// **Wyzie Subs**, and ranks every result best → worst.
  Future<SubtitleSearchResult> search({
    String? tmdbId,
    required String title,
    int? year,
    bool isSeries = false,
    int? season,
    int? episode,
    List<String> languages = const ['ar', 'it'],
    String subdlApiKey = '',
    String wyzieApiKey = '',
    String? targetQuality,
    bool targetIsHevc = false,
  }) async {
    final items = <ExternalSubtitle>[];
    final errors = <String>[];
    final cleanTmdb = tmdbId?.trim() ?? '';
    final hasTmdb = cleanTmdb.isNotEmpty && cleanTmdb != '0';
    final futures = <Future<void>>[];

    String? imdbId;
    try {
      imdbId = await resolveImdbId(
        title: title,
        year: year,
        isSeries: isSeries,
      );
    } catch (_) {}

    for (final lang in languages) {
      futures.add(
        _searchOpenSubtitlesRest(
          imdbId: imdbId,
          title: title,
          year: year,
          isSeries: isSeries,
          season: season,
          episode: episode,
          language: lang,
        ).then(items.addAll).catchError((Object e) {
          errors.add('OpenSubtitles ($lang): ${_friendlyError(e)}');
        }),
      );
    }

    if (imdbId != null && imdbId.isNotEmpty) {
      futures.add(
        _searchOpenSubtitlesV3(
          imdbId: imdbId,
          isSeries: isSeries,
          season: season,
          episode: episode,
          languages: languages,
        ).then(items.addAll).catchError((Object e) {
          errors.add('OS-v3: ${_friendlyError(e)}');
        }),
      );
    }

    if (subdlApiKey.trim().isNotEmpty) {
      futures.add(
        _searchSubdl(
          apiKey: subdlApiKey.trim(),
          tmdbId: hasTmdb ? cleanTmdb : null,
          title: title,
          year: year,
          isSeries: isSeries,
          season: season,
          episode: episode,
          languages: languages,
        ).then(items.addAll).catchError((Object e) {
          errors.add('SubDL: ${_friendlyError(e)}');
        }),
      );
    }

    if (wyzieApiKey.trim().isNotEmpty && hasTmdb) {
      futures.add(
        _searchWyzie(
          apiKey: wyzieApiKey.trim(),
          tmdbId: cleanTmdb,
          isSeries: isSeries,
          season: season,
          episode: episode,
          languages: languages,
        ).then(items.addAll).catchError((Object e) {
          errors.add('Wyzie: ${_friendlyError(e)}');
        }),
      );
    }

    await Future.wait(futures);

    // Deduplicate identical download URLs
    final seenUrls = <String>{};
    final ranked = <ExternalSubtitle>[];
    for (final s in items) {
      if (seenUrls.add(s.downloadUrl)) {
        final score = computeRankScore(
          s,
          targetQuality: targetQuality,
          targetIsHevc: targetIsHevc,
        );
        ranked.add(s.copyWithScore(score));
      }
    }

    // Rank strictly best → worst by composite quality score (tie-break: votes, then downloads)
    ranked.sort((a, b) {
      final sc = b.rankScore.compareTo(a.rankScore);
      if (sc != 0) return sc;
      final vc = b.voteCount.compareTo(a.voteCount);
      if (vc != 0) return vc;
      return b.downloadCount.compareTo(a.downloadCount);
    });

    final visibleErrors = ranked.isNotEmpty ? const <String>[] : errors;
    return SubtitleSearchResult(
      items: ranked,
      errors: visibleErrors,
      resolvedImdbId: imdbId,
    );
  }

  /// Resolves an IMDb ID (`ttXXXXXXX`) from Stremio's free Cinemeta catalog.
  Future<String?> resolveImdbId({
    required String title,
    int? year,
    required bool isSeries,
  }) async {
    final cacheKey = '${isSeries ? "s" : "m"}|${title.toLowerCase()}|${year ?? 0}';
    if (_imdbCache.containsKey(cacheKey)) return _imdbCache[cacheKey];

    final type = isSeries ? 'series' : 'movie';
    final candidates = _buildTitleCandidates(title);

    for (final query in candidates) {
      final encoded = Uri.encodeComponent(query);
      final resp = await _dio.get<dynamic>(
        'https://v3-cinemeta.strem.io/catalog/$type/top/search=$encoded.json',
      );
      final data =
          resp.data is Map ? Map<String, dynamic>.from(resp.data as Map) : null;
      final metas = data?['metas'];
      if (metas is! List || metas.isEmpty) continue;

      String? bestId;
      for (final raw in metas) {
        if (raw is! Map) continue;
        final id = raw['id']?.toString() ?? '';
        if (!id.startsWith('tt')) continue;
        bestId ??= id;

        final rel = raw['releaseInfo']?.toString() ?? '';
        if (year != null && rel.contains(year.toString())) {
          _imdbCache[cacheKey] = id;
          return id;
        }
      }
      if (bestId != null) {
        _imdbCache[cacheKey] = bestId;
        return bestId;
      }
    }
    return null;
  }

  Future<List<ExternalSubtitle>> _searchOpenSubtitlesRest({
    required String? imdbId,
    required String title,
    required int? year,
    required bool isSeries,
    required int? season,
    required int? episode,
    required String language,
  }) async {
    final subLang = language == 'ar' ? 'ara' : 'ita';
    final segments = <String>[];

    if (isSeries) {
      if (episode != null && episode > 0) segments.add('episode-$episode');
      if (imdbId != null && imdbId.startsWith('tt')) {
        segments.add('imdbid-${imdbId.substring(2)}');
      } else {
        segments.add('query-${Uri.encodeComponent(_cleanSearchTitle(title))}');
      }
      if (season != null && season > 0) segments.add('season-$season');
    } else {
      if (imdbId != null && imdbId.startsWith('tt')) {
        segments.add('imdbid-${imdbId.substring(2)}');
      } else {
        segments.add('query-${Uri.encodeComponent(_cleanSearchTitle(title))}');
      }
    }
    segments.add('sublanguageid-$subLang');

    final url = 'https://rest.opensubtitles.org/search/${segments.join("/")}';
    final resp = await _dio.get<dynamic>(
      url,
      options: Options(headers: const {'User-Agent': 'TemporaryUserAgent'}),
    );

    if (resp.data is! List) return const [];
    final out = <ExternalSubtitle>[];
    // Evaluate up to 40 candidates so Bayesian ranking doesn't miss a high-vote gem
    for (final raw in (resp.data as List).take(40)) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final dlUrl = (m['SubDownloadLink']?.toString() ?? '').trim();
      if (dlUrl.isEmpty) continue;

      final fileName = (m['SubFileName']?.toString() ?? '').trim();
      final hi = m['SubHearingImpaired']?.toString() == '1';
      final fmt = (m['SubFormat']?.toString() ?? 'srt').toLowerCase();
      final rating = double.tryParse(m['SubRating']?.toString() ?? '') ?? 0.0;
      final votes = int.tryParse(m['SubSumVotes']?.toString() ?? '') ?? 0;
      final downloads = int.tryParse(m['SubDownloadsCnt']?.toString() ?? '') ?? 0;
      final bad = int.tryParse(m['SubBad']?.toString() ?? '') ?? 0;
      final featured = m['SubFeatured']?.toString() == '1';
      final encoding = m['SubEncoding']?.toString().trim();
      final matchedBy = m['MatchedBy']?.toString().trim().toLowerCase();

      out.add(ExternalSubtitle(
        id: 'osr_${sha1.convert(utf8.encode(dlUrl)).toString().substring(0, 10)}',
        language: language,
        displayLanguage: language == 'ar' ? 'Arabic' : 'Italian',
        name: fileName.isNotEmpty ? fileName : 'Subtitle ($fmt)',
        downloadUrl: dlUrl,
        format: dlUrl.toLowerCase().endsWith('.gz') ? 'gz' : fmt,
        source: 'OpenSubtitles',
        isHearingImpaired: hi,
        ratingOutOf10: rating,
        voteCount: votes,
        downloadCount: downloads,
        badCount: bad,
        isFeatured: featured,
        encoding: encoding,
        matchedBy: matchedBy,
      ));
    }
    return out;
  }

  Future<List<ExternalSubtitle>> _searchOpenSubtitlesV3({
    required String imdbId,
    required bool isSeries,
    required int? season,
    required int? episode,
    required List<String> languages,
  }) async {
    final resource = (isSeries && season != null && episode != null)
        ? 'series/$imdbId:$season:$episode.json'
        : 'movie/$imdbId.json';

    final resp = await _dio.get<dynamic>(
      'https://opensubtitles-v3.strem.io/subtitles/$resource',
    );
    final data =
        resp.data is Map ? Map<String, dynamic>.from(resp.data as Map) : null;
    final subs = data?['subtitles'];
    if (subs is! List) return const [];

    final out = <ExternalSubtitle>[];
    for (final raw in subs) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final langNorm =
          _normalizeLang((m['lang']?.toString() ?? '').toLowerCase());
      if (!languages.contains(langNorm)) continue;
      final url = (m['url']?.toString() ?? '').trim();
      if (url.isEmpty) continue;
      final id = m['id']?.toString() ?? url;

      out.add(ExternalSubtitle(
        id: 'osv3_${sha1.convert(utf8.encode(id)).toString().substring(0, 10)}',
        language: langNorm,
        displayLanguage: langNorm == 'ar' ? 'Arabic' : 'Italian',
        name: '${langNorm == "ar" ? "Arabic" : "Italian"} (UTF-8 SRT #${out.where((x) => x.language == langNorm).length + 1})',
        downloadUrl: url,
        format: 'srt',
        source: 'OS-v3',
        encoding: 'UTF-8',
        matchedBy: 'imdbid',
      ));
    }
    return out;
  }

  Future<List<ExternalSubtitle>> _searchSubdl({
    required String apiKey,
    String? tmdbId,
    required String title,
    int? year,
    required bool isSeries,
    int? season,
    int? episode,
    required List<String> languages,
  }) async {
    final params = <String, dynamic>{
      'api_key': apiKey,
      'type': isSeries ? 'tv' : 'movie',
      'languages': languages.map((l) => l.toUpperCase()).join(','),
      'subs_per_page': 20,
    };

    if (tmdbId != null) {
      params['tmdb_id'] = tmdbId;
    } else {
      params['film_name'] = _cleanSearchTitle(title);
      if (year != null && year > 1900) params['year'] = year;
    }
    if (isSeries) {
      if (season != null && season > 0) params['season_number'] = season;
      if (episode != null && episode > 0) params['episode_number'] = episode;
    }

    final resp = await _dio.get<dynamic>(
      'https://api.subdl.com/api/v1/subtitles',
      queryParameters: params,
    );

    final data =
        resp.data is Map ? Map<String, dynamic>.from(resp.data as Map) : null;
    if (data == null) return const [];
    if (data['status'] != true) {
      final err = data['error']?.toString() ?? 'Request rejected';
      throw Exception(err);
    }

    final rawSubs = data['subtitles'];
    if (rawSubs is! List) return const [];

    final out = <ExternalSubtitle>[];
    for (final raw in rawSubs) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final rawUrl = (m['url']?.toString() ?? '').trim();
      if (rawUrl.isEmpty) continue;
      final fullUrl = rawUrl.startsWith('http')
          ? rawUrl
          : 'https://dl.subdl.com${rawUrl.startsWith('/') ? '' : '/'}$rawUrl';
      final normLang =
          _normalizeLang((m['language']?.toString() ?? '').trim().toLowerCase());
      if (!languages.contains(normLang)) continue;

      final releaseName =
          (m['release_name']?.toString().trim().isNotEmpty == true)
              ? m['release_name'].toString().trim()
              : (m['name']?.toString().trim() ?? 'Subtitle');

      out.add(ExternalSubtitle(
        id: 'subdl_${sha1.convert(utf8.encode(fullUrl)).toString().substring(0, 10)}',
        language: normLang,
        displayLanguage: normLang == 'ar' ? 'Arabic' : 'Italian',
        name: releaseName,
        downloadUrl: fullUrl,
        format: fullUrl.toLowerCase().endsWith('.zip') ? 'zip' : 'srt',
        source: 'SubDL',
        isHearingImpaired: m['hi'] == true,
        matchedBy: tmdbId != null ? 'tmdb' : 'query',
      ));
    }
    return out;
  }

  Future<List<ExternalSubtitle>> _searchWyzie({
    required String apiKey,
    required String tmdbId,
    required bool isSeries,
    int? season,
    int? episode,
    required List<String> languages,
  }) async {
    final params = <String, dynamic>{
      'id': tmdbId,
      'language': languages.join(','),
      'key': apiKey,
    };
    if (isSeries) {
      if (season != null && season > 0) params['season'] = season;
      if (episode != null && episode > 0) params['episode'] = episode;
    }

    final resp = await _dio.get<dynamic>(
      'https://sub.wyzie.io/search',
      queryParameters: params,
    );

    if (resp.data is! List) return const [];
    final out = <ExternalSubtitle>[];
    for (final raw in resp.data as List) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final url = (m['url']?.toString() ?? '').trim();
      if (url.isEmpty) continue;
      final langNorm =
          _normalizeLang((m['language']?.toString() ?? '').toLowerCase());
      if (!languages.contains(langNorm)) continue;

      final fmt = (m['format']?.toString().trim().toLowerCase() ?? 'srt');
      final display = m['display']?.toString().trim() ??
          (langNorm == 'ar' ? 'Arabic' : 'Italian');
      final subSource = m['source']?.toString().trim();

      out.add(ExternalSubtitle(
        id: 'wyzie_${sha1.convert(utf8.encode(url)).toString().substring(0, 10)}',
        language: langNorm,
        displayLanguage: langNorm == 'ar' ? 'Arabic' : 'Italian',
        name: subSource != null && subSource.isNotEmpty
            ? '$display ($subSource)'
            : display,
        downloadUrl: url,
        format: fmt.isEmpty ? 'srt' : fmt,
        source: 'Wyzie',
        isHearingImpaired: m['isHearingImpaired'] == true,
        encoding: m['encoding']?.toString(),
        matchedBy: 'tmdb',
      ));
    }
    return out;
  }

  /// Downloads the subtitle file (decompressing `.gz` or `.zip` cleanly)
  /// and saves it next to a downloaded video as `<videoBase>.<lang>.<ext>`
  /// so VLC, mpv, Kodi, Plex, and this app auto-detect it automatically.
  Future<String> downloadNextToVideo(
    ExternalSubtitle sub,
    String videoFilePath, {
    int? season,
    int? episode,
  }) async {
    final tempPath = await downloadToLocal(
      sub,
      season: season,
      episode: episode,
    );
    final ext = p.extension(tempPath).toLowerCase();
    final dir = p.dirname(videoFilePath);
    final baseName = p.basenameWithoutExtension(videoFilePath);
    await Directory(dir).create(recursive: true);
    final sidecarPath = p.join(dir, '$baseName.${sub.language}$ext');
    await File(tempPath).copy(sidecarPath);
    return sidecarPath;
  }

  /// Finds any matching sidecar subtitle files next to a local video file
  /// (e.g. `Movie.ar.srt`, `Movie.it.srt`, `Movie.srt`).
  static List<String> findSidecarSubtitles(String videoFilePath) {
    final file = File(videoFilePath);
    final dir = file.parent;
    if (!dir.existsSync()) return const [];
    final base = p.basenameWithoutExtension(videoFilePath).toLowerCase();
    final found = <String>[];
    try {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final ext = p.extension(entity.path).toLowerCase();
        if (!_isSubtitleExtension(ext)) continue;
        final nameLower = p.basenameWithoutExtension(entity.path).toLowerCase();
        if (nameLower == base || nameLower.startsWith('$base.')) {
          found.add(entity.path);
        }
      }
    } catch (_) {}
    found.sort();
    return found;
  }

  /// Downloads the subtitle file (decompressing `.gz` or `.zip` cleanly)
  /// and returns a local path ready for `libmpv`.
  Future<String> downloadToLocal(
    ExternalSubtitle sub, {
    int? season,
    int? episode,
  }) async {
    final dir = await getApplicationSupportDirectory();
    final subDir = Directory(p.join(dir.path, 'subtitles'));
    await subDir.create(recursive: true);

    final resp = await _dio.get<List<int>>(
      sub.downloadUrl,
      options: Options(
        responseType: ResponseType.bytes,
        headers: const {'User-Agent': 'TemporaryUserAgent'},
      ),
    );
    final bytes = resp.data;
    if (bytes == null || bytes.isEmpty) {
      throw Exception('Empty subtitle file received.');
    }

    final isGzip = sub.format == 'gz' ||
        (bytes.length >= 2 && bytes[0] == 0x1F && bytes[1] == 0x8B);
    if (isGzip) {
      final decoded = GZipCodec().decode(bytes);
      final outPath = p.join(subDir.path, '${sub.id}.srt');
      await File(outPath).writeAsBytes(decoded, flush: true);
      return outPath;
    }

    final isZip = sub.format == 'zip' ||
        (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B);
    if (isZip) {
      final archive = ZipDecoder().decodeBytes(bytes);
      final candidates = archive.files
          .where((f) =>
              f.isFile &&
              _isSubtitleExtension(p.extension(f.name).toLowerCase()))
          .toList();

      if (candidates.isEmpty) {
        throw Exception('ZIP archive contained no .srt/.ass/.vtt file.');
      }

      ArchiveFile picked = candidates.first;
      if (candidates.length > 1 && season != null && episode != null) {
        final sStr = season.toString().padLeft(2, '0');
        final eStr = episode.toString().padLeft(2, '0');
        final epRegex = RegExp(
          's0*$season[._ -]?e0*$episode\\b|s${sStr}e$eStr|${season}x$eStr',
          caseSensitive: false,
        );
        picked = candidates.firstWhere(
          (f) => epRegex.hasMatch(f.name),
          orElse: () => candidates.first,
        );
      }

      final ext = p.extension(picked.name).toLowerCase();
      final outPath = p.join(subDir.path, '${sub.id}$ext');
      await File(outPath).writeAsBytes(picked.content, flush: true);
      return outPath;
    }

    final ext = _isSubtitleExtension('.${sub.format}') ? '.${sub.format}' : '.srt';
    final outPath = p.join(subDir.path, '${sub.id}$ext');
    await File(outPath).writeAsBytes(bytes, flush: true);
    return outPath;
  }

  List<String> _buildTitleCandidates(String rawTitle) {
    final cleaned = _cleanSearchTitle(rawTitle);
    final result = <String>[];
    final words = cleaned.split(RegExp(r'\s+'));

    if (words.length >= 4) {
      final firstWord = words.first.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (firstWord.length >= 3) {
        for (var i = 2; i < words.length; i++) {
          final w = words[i].toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
          if (w == firstWord) {
            result.add(words.sublist(i).join(' '));
            break;
          }
        }
      }
    }

    result.add(cleaned);

    if (cleaned.contains(' - ')) {
      final parts = cleaned.split(' - ').map((s) => s.trim()).where((s) => s.length >= 3);
      result.addAll(parts);
    }

    final seen = <String>{};
    return result.where((s) => s.trim().length >= 2 && seen.add(s.toLowerCase())).toList();
  }

  static bool _isSubtitleExtension(String ext) =>
      ext == '.srt' || ext == '.ass' || ext == '.ssa' || ext == '.vtt';

  static String _normalizeLang(String raw) {
    if (raw == 'ar' || raw == 'ara' || raw.startsWith('ar-') || raw.contains('arab')) {
      return 'ar';
    }
    if (raw == 'it' || raw == 'ita' || raw.startsWith('it-') || raw.contains('ital')) {
      return 'it';
    }
    return raw;
  }

  static String _cleanSearchTitle(String raw) {
    return raw.split(' — ').first.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _friendlyError(Object e) {
    if (e is DioException) {
      final code = e.response?.statusCode;
      if (code == 401 || code == 403) return 'Invalid or missing API key ($code)';
      if (code == 429) return 'Daily rate limit reached (429)';
      if (code != null) return 'HTTP $code';
      return e.message ?? 'Network error';
    }
    return e.toString().replaceFirst('Exception: ', '');
  }
}
