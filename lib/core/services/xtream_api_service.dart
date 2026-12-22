import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../models/media_models.dart';
import '../models/xtream_account.dart';
import 'catalog_parser.dart';

class XtreamAuthException implements Exception {
  XtreamAuthException(this.message);
  final String message;

  @override
  String toString() => message;
}

class XtreamApiService {
  XtreamApiService({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 90),
              headers: const {
                'User-Agent': 'AnotherXtreamDesktop/1.0',
                'Accept': 'application/json',
              },
            ));

  final Dio _dio;

  /// Accepts either a base URL (`http://host:port`), a full `player_api.php`
  /// URL, or a full `get.php` M3U link and extracts normalized credentials.
  static ({String serverUrl, String username, String password}) parseConnectionInput({
    required String rawUrl,
    required String username,
    required String password,
  }) {
    var url = rawUrl.trim();
    if (url.isEmpty) {
      throw XtreamAuthException('Server URL cannot be empty.');
    }
    if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(url)) {
      url = 'http://$url';
    }

    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      throw XtreamAuthException('Invalid server URL format.');
    }

    var resolvedUser = username.trim();
    var resolvedPass = password;
    if (resolvedUser.isEmpty && uri.queryParameters.containsKey('username')) {
      resolvedUser = uri.queryParameters['username']!.trim();
    }
    if (resolvedPass.isEmpty && uri.queryParameters.containsKey('password')) {
      resolvedPass = uri.queryParameters['password']!;
    }

    var path = uri.path.replaceAll(RegExp(r'/+$'), '');
    for (final suffix in ['/player_api.php', '/get.php', '/xmltv.php']) {
      if (path.toLowerCase().endsWith(suffix)) {
        path = path.substring(0, path.length - suffix.length);
        break;
      }
    }
    final portPart = uri.hasPort ? ':${uri.port}' : '';
    final serverUrl = '${uri.scheme}://${uri.host}$portPart$path'
        .replaceAll(RegExp(r'/+$'), '');

    if (resolvedUser.isEmpty) {
      throw XtreamAuthException('Username cannot be empty.');
    }
    if (resolvedPass.isEmpty) {
      throw XtreamAuthException('Password cannot be empty.');
    }

    return (
      serverUrl: serverUrl,
      username: resolvedUser,
      password: resolvedPass,
    );
  }

  static String accountIdFor(String serverUrl, String username) {
    return sha1.convert(utf8.encode('$serverUrl|$username')).toString().substring(0, 12);
  }

  Future<XtreamAccount> authenticate({
    required String rawUrl,
    required String username,
    required String password,
    String? displayName,
    String preferredLiveFormat = 'm3u8',
  }) async {
    final parsed = parseConnectionInput(
      rawUrl: rawUrl,
      username: username,
      password: password,
    );

    final uri = Uri.parse('${parsed.serverUrl}/player_api.php').replace(
      queryParameters: {
        'username': parsed.username,
        'password': parsed.password,
      },
    );

    Response<dynamic> resp;
    try {
      resp = await _dio.get<dynamic>(uri.toString());
    } on DioException catch (e) {
      if (e.response?.statusCode == 401 || e.response?.statusCode == 403) {
        throw XtreamAuthException('Invalid credentials or access denied (${e.response?.statusCode}).');
      }
      throw XtreamAuthException('Could not connect to server: ${e.message ?? e.type.name}');
    }

    final data = _asMap(resp.data);
    final userInfo = _asMap(data['user_info']);
    final serverInfo = _asMap(data['server_info']);
    final auth = userInfo['auth']?.toString() ?? '0';
    if (auth != '1') {
      final status = userInfo['status']?.toString() ?? 'Rejected';
      throw XtreamAuthException('Authentication failed (status: $status).');
    }

    final allowedFormats = (userInfo['allowed_output_formats'] is List)
        ? (userInfo['allowed_output_formats'] as List)
            .map((e) => e.toString().toLowerCase())
            .toList()
        : <String>['m3u8', 'ts'];

    final chosenFormat = allowedFormats.contains(preferredLiveFormat)
        ? preferredLiveFormat
        : (allowedFormats.contains('m3u8')
            ? 'm3u8'
            : (allowedFormats.isNotEmpty ? allowedFormats.first : 'ts'));

    return XtreamAccount(
      id: accountIdFor(parsed.serverUrl, parsed.username),
      name: (displayName?.trim().isNotEmpty ?? false)
          ? displayName!.trim()
          : Uri.parse(parsed.serverUrl).host,
      serverUrl: parsed.serverUrl,
      username: parsed.username,
      password: parsed.password,
      status: userInfo['status']?.toString() ?? 'Active',
      isTrial: userInfo['is_trial']?.toString() == '1',
      activeConnections: _asInt(userInfo['active_cons']),
      maxConnections: _asInt(userInfo['max_connections'], fallback: 1),
      allowedOutputFormats: allowedFormats,
      expiresAt: _parseUnixDate(userInfo['exp_date']),
      createdAt: _parseUnixDate(userInfo['created_at']),
      serverTimezone: serverInfo['timezone']?.toString(),
      preferredLiveFormat: chosenFormat,
    );
  }

  Future<List<MediaCategory>> fetchCategories(
    XtreamAccount account,
    MediaType type,
  ) async {
    final action = switch (type) {
      MediaType.live => 'get_live_categories',
      MediaType.vod => 'get_vod_categories',
      MediaType.series => 'get_series_categories',
    };
    final list = await _getList(account.playerApiUrl(action: action));
    return list.map((raw) {
      final m = _asMap(raw);
      return MediaCategory(
        id: m['category_id']?.toString() ?? '',
        name: m['category_name']?.toString().trim() ?? 'Unnamed',
        type: type,
        parentId: m['parent_id']?.toString(),
      );
    }).where((c) => c.id.isNotEmpty).toList();
  }

  Future<List<LiveChannel>> fetchLiveStreams(XtreamAccount account) async {
    final list = await _getList(account.playerApiUrl(action: 'get_live_streams'));
    final channels = <LiveChannel>[];
    for (final raw in list) {
      final m = _asMap(raw);
      final streamId = _asInt(m['stream_id']);
      if (streamId <= 0) continue;
      final rawName = m['name']?.toString() ?? '';
      final parsed = CatalogParser.parseLiveChannel(rawName);
      channels.add(LiveChannel(
        streamId: streamId,
        rawName: rawName,
        cleanName: parsed.cleanTitle,
        categoryId: m['category_id']?.toString() ?? '',
        num: _asInt(m['num']),
        iconUrl: _cleanUrl(m['stream_icon']),
        epgChannelId: _cleanString(m['epg_channel_id']),
        tvArchive: m['tv_archive']?.toString() == '1',
        tvArchiveDurationDays: _asInt(m['tv_archive_duration']),
        qualityBadge: parsed.qualityBadge,
        countryCode: parsed.countryCode,
        isDivider: parsed.isDivider,
        tags: parsed.extraTags,
        addedTs: _asInt(m['added']),
      ));
    }
    return channels;
  }

  Future<List<VodItem>> fetchVodStreams(XtreamAccount account) async {
    final list = await _getList(account.playerApiUrl(action: 'get_vod_streams'));
    final movies = <VodItem>[];
    for (final raw in list) {
      final m = _asMap(raw);
      final streamId = _asInt(m['stream_id']);
      if (streamId <= 0) continue;
      final rawName = m['name']?.toString() ?? '';
      final parsed = CatalogParser.parseVodOrSeries(rawName);
      final tmdbId = _cleanString(m['tmdb']);
      final year = _asIntNullable(m['year']) ?? parsed.year;
      final ext = (m['container_extension']?.toString().trim().toLowerCase() ?? 'mkv');
      movies.add(VodItem(
        streamId: streamId,
        rawName: rawName,
        cleanName: parsed.cleanTitle,
        groupKey: CatalogParser.buildGroupKey(
          type: MediaType.vod,
          cleanTitle: parsed.cleanTitle,
          year: year,
          tmdbId: tmdbId,
        ),
        categoryId: m['category_id']?.toString() ?? '',
        containerExtension: ext.isEmpty ? 'mkv' : ext,
        posterUrl: _cleanUrl(m['stream_icon']),
        rating: _asDouble(m['rating']),
        year: year,
        tmdbId: tmdbId,
        addedTs: _asInt(m['added']),
        qualityBadge: parsed.qualityBadge,
        languageTag: parsed.languageTag,
        isHevc: parsed.isHevc,
        is3d: parsed.is3d,
        countryCode: parsed.countryCode,
        extraTags: parsed.extraTags,
      ));
    }
    return movies;
  }

  Future<List<SeriesItem>> fetchSeries(XtreamAccount account) async {
    final list = await _getList(account.playerApiUrl(action: 'get_series'));
    final result = <SeriesItem>[];
    for (final raw in list) {
      final m = _asMap(raw);
      final seriesId = _asInt(m['series_id']);
      if (seriesId <= 0) continue;
      final rawName = m['name']?.toString() ?? '';
      final parsed = CatalogParser.parseVodOrSeries(rawName);
      final tmdbId = _cleanString(m['tmdb']);
      final releaseDate = _cleanString(m['releaseDate']);
      final year = _extractYear(releaseDate) ?? parsed.year;
      result.add(SeriesItem(
        seriesId: seriesId,
        rawName: rawName,
        cleanName: parsed.cleanTitle,
        groupKey: CatalogParser.buildGroupKey(
          type: MediaType.series,
          cleanTitle: parsed.cleanTitle,
          year: year,
          tmdbId: tmdbId,
        ),
        categoryId: m['category_id']?.toString() ?? '',
        coverUrl: _cleanUrl(m['cover']),
        plot: _cleanString(m['plot']),
        cast: _cleanString(m['cast']),
        director: _cleanString(m['director']),
        genre: _cleanString(m['genre']),
        releaseDate: releaseDate,
        year: year,
        rating: _asDouble(m['rating']),
        tmdbId: tmdbId,
        lastModifiedTs: _asInt(m['last_modified']),
        qualityBadge: parsed.qualityBadge,
        languageTag: parsed.languageTag,
        isHevc: parsed.isHevc,
        isFinished: parsed.isFinished,
        countryCode: parsed.countryCode,
        extraTags: parsed.extraTags,
      ));
    }
    return result;
  }

  Future<VodDetail?> fetchVodDetail(XtreamAccount account, int vodId) async {
    try {
      final resp = await _dio.get<dynamic>(
        account.playerApiUrl(
          action: 'get_vod_info',
          extraParams: {'vod_id': vodId.toString()},
        ),
      );
      final data = _asMap(resp.data);
      final info = _asMap(data['info']);
      final movieData = _asMap(data['movie_data']);
      final backdrops = info['backdrop_path'];
      String? backdropUrl;
      if (backdrops is List && backdrops.isNotEmpty) {
        backdropUrl = _cleanUrl(backdrops.first);
      } else if (backdrops is String) {
        backdropUrl = _cleanUrl(backdrops);
      }

      return VodDetail(
        streamId: vodId,
        plot: _cleanString(info['plot']) ?? _cleanString(info['description']),
        cast: _cleanString(info['cast']) ?? _cleanString(info['actors']),
        director: _cleanString(info['director']),
        genre: _cleanString(info['genre']),
        releaseDate: _cleanString(info['releasedate']) ?? _cleanString(info['release_date']),
        duration: _cleanString(info['duration']),
        durationSecs: _asInt(info['duration_secs']),
        rating: _asDouble(info['rating']),
        backdropUrl: backdropUrl ?? _cleanUrl(info['movie_image']),
        trailer: _cleanString(info['youtube_trailer']),
        containerExtension: _cleanString(movieData['container_extension']),
      );
    } catch (_) {
      return null;
    }
  }

  Future<SeriesDetail?> fetchSeriesDetail(
    XtreamAccount account,
    int seriesId,
  ) async {
    try {
      final resp = await _dio.get<dynamic>(
        account.playerApiUrl(
          action: 'get_series_info',
          extraParams: {'series_id': seriesId.toString()},
        ),
      );
      final data = _asMap(resp.data);
      final info = _asMap(data['info']);
      final seasonCovers = <int, String>{};
      final seasonNames = <int, String>{};

      if (data['seasons'] is List) {
        for (final s in data['seasons'] as List) {
          final sm = _asMap(s);
          final sn = _asInt(sm['season_number']);
          final cover = _cleanUrl(sm['cover']);
          final name = _cleanString(sm['name']);
          if (cover != null) seasonCovers[sn] = cover;
          if (name != null) seasonNames[sn] = name;
        }
      }

      final seasons = <SeriesSeason>[];
      final rawEpisodes = data['episodes'];
      if (rawEpisodes is Map) {
        final keys = rawEpisodes.keys.map((k) => k.toString()).toList()
          ..sort((a, b) => (int.tryParse(a) ?? 0).compareTo(int.tryParse(b) ?? 0));
        for (final key in keys) {
          final seasonNum = int.tryParse(key) ?? 0;
          final list = rawEpisodes[key];
          if (list is! List) continue;
          final eps = <EpisodeItem>[];
          for (final e in list) {
            final em = _asMap(e);
            final einfo = _asMap(em['info']);
            final id = em['id']?.toString() ?? '';
            if (id.isEmpty) continue;
            final epNum = _asInt(em['episode_num'], fallback: eps.length + 1);
            final ext = (em['container_extension']?.toString().trim().toLowerCase() ?? 'mkv');
            eps.add(EpisodeItem(
              id: id,
              episodeNum: epNum,
              seasonNum: seasonNum,
              title: _cleanString(em['title']) ?? 'Episode $epNum',
              containerExtension: ext.isEmpty ? 'mkv' : ext,
              plot: _cleanString(einfo['plot']),
              duration: _cleanString(einfo['duration']),
              durationSecs: _asInt(einfo['duration_secs']),
              coverUrl: _cleanUrl(einfo['movie_image']) ?? seasonCovers[seasonNum],
              rating: _asDouble(einfo['rating']),
            ));
          }
          eps.sort((a, b) => a.episodeNum.compareTo(b.episodeNum));
          seasons.add(SeriesSeason(
            seasonNumber: seasonNum,
            name: seasonNames[seasonNum] ?? 'Season $seasonNum',
            episodes: eps,
            coverUrl: seasonCovers[seasonNum],
          ));
        }
      }

      final backdrops = info['backdrop_path'];
      String? backdropUrl;
      if (backdrops is List && backdrops.isNotEmpty) {
        backdropUrl = _cleanUrl(backdrops.first);
      }

      return SeriesDetail(
        seriesId: seriesId,
        seasons: seasons,
        plot: _cleanString(info['plot']),
        cast: _cleanString(info['cast']),
        director: _cleanString(info['director']),
        genre: _cleanString(info['genre']),
        releaseDate: _cleanString(info['releaseDate']) ?? _cleanString(info['releasedate']),
        rating: _asDouble(info['rating']),
        backdropUrl: backdropUrl ?? _cleanUrl(info['cover']),
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<EpgEntry>> fetchShortEpg(
    XtreamAccount account,
    int streamId, {
    int limit = 12,
  }) async {
    try {
      final resp = await _dio.get<dynamic>(
        account.playerApiUrl(
          action: 'get_short_epg',
          extraParams: {
            'stream_id': streamId.toString(),
            'limit': limit.toString(),
          },
        ),
      );
      final data = _asMap(resp.data);
      final listings = data['epg_listings'];
      if (listings is! List) return const [];

      final entries = <EpgEntry>[];
      for (final item in listings) {
        final m = _asMap(item);
        final start = _parseUnixDate(m['start_timestamp']) ??
            DateTime.tryParse(m['start']?.toString() ?? '');
        final end = _parseUnixDate(m['stop_timestamp']) ??
            DateTime.tryParse(m['end']?.toString() ?? '');
        if (start == null || end == null) continue;
        entries.add(EpgEntry(
          channelId: m['channel_id']?.toString() ?? streamId.toString(),
          title: _decodeMaybeBase64(m['title']?.toString() ?? ''),
          description: _decodeMaybeBase64(m['description']?.toString() ?? ''),
          start: start,
          end: end,
          hasArchive: m['has_archive']?.toString() == '1',
        ));
      }
      entries.sort((a, b) => a.start.compareTo(b.start));
      return entries;
    } catch (_) {
      return const [];
    }
  }

  Future<String> downloadXmltv(XtreamAccount account, String destPath) async {
    final file = File(destPath);
    await file.parent.create(recursive: true);
    await _dio.download(
      account.xmltvUrl,
      destPath,
      options: Options(receiveTimeout: const Duration(minutes: 2)),
    );
    return destPath;
  }

  Future<List<dynamic>> _getList(String url) async {
    final resp = await _dio.get<dynamic>(url);
    final data = resp.data;
    if (data is List) return data;
    if (data is String) {
      final decoded = jsonDecode(data);
      if (decoded is List) return decoded;
    }
    return const [];
  }

  static Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return <String, dynamic>{};
  }

  static int _asInt(dynamic v, {int fallback = 0}) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString().trim() ?? '') ?? fallback;
  }

  static int? _asIntNullable(dynamic v) {
    if (v == null) return null;
    final parsed = int.tryParse(v.toString().trim());
    return (parsed != null && parsed > 0) ? parsed : null;
  }

  static double _asDouble(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString().trim() ?? '') ?? 0;
  }

  static String? _cleanString(dynamic v) {
    final s = v?.toString().trim() ?? '';
    if (s.isEmpty || s.toLowerCase() == 'null' || s == '0') return null;
    return s;
  }

  static String? _cleanUrl(dynamic v) {
    final s = _cleanString(v);
    if (s == null) return null;
    if (s.startsWith('http://') || s.startsWith('https://')) return s;
    return null;
  }

  static DateTime? _parseUnixDate(dynamic v) {
    final s = v?.toString().trim() ?? '';
    if (s.isEmpty || s == '0' || s.toLowerCase() == 'null') return null;
    final ts = int.tryParse(s);
    if (ts == null || ts <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ts * 1000, isUtc: true).toLocal();
  }

  static int? _extractYear(String? raw) {
    if (raw == null) return null;
    final m = RegExp(r'(19|20)\d{2}').firstMatch(raw);
    return m != null ? int.tryParse(m.group(0)!) : null;
  }

  static String _decodeMaybeBase64(String input) {
    final s = input.trim();
    if (s.isEmpty) return '';
    try {
      // Xtream short EPG returns base64-encoded UTF-8 titles/descriptions
      final bytes = base64Decode(s);
      return utf8.decode(bytes, allowMalformed: true).trim();
    } catch (_) {
      return s;
    }
  }
}
