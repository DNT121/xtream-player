import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/media_models.dart';
import 'catalog_parser.dart';

class LocalDbService {
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final dbPath = p.join(dir.path, 'xtream_player_cache.db');
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE categories (
            account_id TEXT NOT NULL,
            type TEXT NOT NULL,
            category_id TEXT NOT NULL,
            category_name TEXT NOT NULL,
            parent_id TEXT,
            item_count INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (account_id, type, category_id)
          )
        ''');

        await db.execute('''
          CREATE TABLE live_channels (
            account_id TEXT NOT NULL,
            stream_id INTEGER NOT NULL,
            raw_name TEXT NOT NULL,
            clean_name TEXT NOT NULL,
            category_id TEXT NOT NULL,
            num INTEGER NOT NULL DEFAULT 0,
            icon_url TEXT,
            epg_channel_id TEXT,
            tv_archive INTEGER NOT NULL DEFAULT 0,
            tv_archive_duration INTEGER NOT NULL DEFAULT 0,
            quality_badge TEXT,
            country_code TEXT,
            is_divider INTEGER NOT NULL DEFAULT 0,
            tags TEXT,
            added_ts INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (account_id, stream_id)
          )
        ''');
        await db.execute('CREATE INDEX idx_live_cat ON live_channels(account_id, category_id)');
        await db.execute('CREATE INDEX idx_live_name ON live_channels(account_id, clean_name)');

        await db.execute('''
          CREATE TABLE vod_streams (
            account_id TEXT NOT NULL,
            stream_id INTEGER NOT NULL,
            raw_name TEXT NOT NULL,
            clean_name TEXT NOT NULL,
            group_key TEXT NOT NULL,
            category_id TEXT NOT NULL,
            container_ext TEXT NOT NULL,
            poster_url TEXT,
            rating REAL NOT NULL DEFAULT 0,
            year INTEGER,
            tmdb_id TEXT,
            added_ts INTEGER NOT NULL DEFAULT 0,
            quality_badge TEXT,
            language_tag TEXT,
            is_hevc INTEGER NOT NULL DEFAULT 0,
            is_3d INTEGER NOT NULL DEFAULT 0,
            country_code TEXT,
            extra_tags TEXT,
            PRIMARY KEY (account_id, stream_id)
          )
        ''');
        await db.execute('CREATE INDEX idx_vod_cat ON vod_streams(account_id, category_id)');
        await db.execute('CREATE INDEX idx_vod_group ON vod_streams(account_id, group_key)');
        await db.execute('CREATE INDEX idx_vod_added ON vod_streams(account_id, added_ts DESC)');

        await db.execute('''
          CREATE TABLE series_items (
            account_id TEXT NOT NULL,
            series_id INTEGER NOT NULL,
            raw_name TEXT NOT NULL,
            clean_name TEXT NOT NULL,
            group_key TEXT NOT NULL,
            category_id TEXT NOT NULL,
            cover_url TEXT,
            plot TEXT,
            cast_text TEXT,
            director TEXT,
            genre TEXT,
            release_date TEXT,
            year INTEGER,
            rating REAL NOT NULL DEFAULT 0,
            tmdb_id TEXT,
            last_modified_ts INTEGER NOT NULL DEFAULT 0,
            quality_badge TEXT,
            language_tag TEXT,
            is_hevc INTEGER NOT NULL DEFAULT 0,
            is_finished INTEGER NOT NULL DEFAULT 0,
            country_code TEXT,
            extra_tags TEXT,
            PRIMARY KEY (account_id, series_id)
          )
        ''');
        await db.execute('CREATE INDEX idx_series_cat ON series_items(account_id, category_id)');
        await db.execute('CREATE INDEX idx_series_group ON series_items(account_id, group_key)');
        await db.execute('CREATE INDEX idx_series_mod ON series_items(account_id, last_modified_ts DESC)');

        await db.execute('''
          CREATE TABLE favorites (
            account_id TEXT NOT NULL,
            fav_key TEXT NOT NULL,
            type TEXT NOT NULL,
            item_id TEXT NOT NULL,
            title TEXT NOT NULL,
            poster_url TEXT,
            subtitle TEXT,
            added_at TEXT NOT NULL,
            PRIMARY KEY (account_id, fav_key)
          )
        ''');

        await db.execute('''
          CREATE TABLE watch_history (
            account_id TEXT NOT NULL,
            hist_key TEXT NOT NULL,
            type TEXT NOT NULL,
            item_id TEXT NOT NULL,
            title TEXT NOT NULL,
            stream_url TEXT NOT NULL,
            poster_url TEXT,
            subtitle TEXT,
            watched_at TEXT NOT NULL,
            position_secs INTEGER NOT NULL DEFAULT 0,
            duration_secs INTEGER NOT NULL DEFAULT 0,
            container_ext TEXT,
            series_id INTEGER,
            season_num INTEGER,
            episode_num INTEGER,
            PRIMARY KEY (account_id, hist_key)
          )
        ''');

        await db.execute('''
          CREATE TABLE downloads (
            id TEXT PRIMARY KEY,
            url TEXT NOT NULL,
            file_path TEXT NOT NULL,
            title TEXT NOT NULL,
            type TEXT NOT NULL,
            subtitle TEXT,
            poster_url TEXT,
            status TEXT NOT NULL,
            received_bytes INTEGER NOT NULL DEFAULT 0,
            total_bytes INTEGER NOT NULL DEFAULT 0,
            error_message TEXT,
            created_at TEXT NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  Future<bool> hasCatalog(String accountId) async {
    final db = await database;
    final res = await db.rawQuery(
      'SELECT COUNT(*) as c FROM categories WHERE account_id = ?',
      [accountId],
    );
    final count = (res.first['c'] as int?) ?? 0;
    return count > 0;
  }

  Future<void> replaceCategories(
    String accountId,
    MediaType type,
    List<MediaCategory> categories,
    Map<String, int> counts,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'categories',
        where: 'account_id = ? AND type = ?',
        whereArgs: [accountId, type.name],
      );
      final batch = txn.batch();
      for (final c in categories) {
        batch.insert('categories', {
          'account_id': accountId,
          'type': type.name,
          'category_id': c.id,
          'category_name': c.name,
          'parent_id': c.parentId,
          'item_count': counts[c.id] ?? c.itemCount,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> replaceLiveChannels(String accountId, List<LiveChannel> items) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('live_channels', where: 'account_id = ?', whereArgs: [accountId]);
      final batch = txn.batch();
      for (final c in items) {
        batch.insert('live_channels', {
          'account_id': accountId,
          'stream_id': c.streamId,
          'raw_name': c.rawName,
          'clean_name': c.cleanName,
          'category_id': c.categoryId,
          'num': c.num,
          'icon_url': c.iconUrl,
          'epg_channel_id': c.epgChannelId,
          'tv_archive': c.tvArchive ? 1 : 0,
          'tv_archive_duration': c.tvArchiveDurationDays,
          'quality_badge': c.qualityBadge,
          'country_code': c.countryCode,
          'is_divider': c.isDivider ? 1 : 0,
          'tags': jsonEncode(c.tags),
          'added_ts': c.addedTs,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> replaceVodStreams(String accountId, List<VodItem> items) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('vod_streams', where: 'account_id = ?', whereArgs: [accountId]);
      final batch = txn.batch();
      for (final v in items) {
        batch.insert('vod_streams', {
          'account_id': accountId,
          'stream_id': v.streamId,
          'raw_name': v.rawName,
          'clean_name': v.cleanName,
          'group_key': v.groupKey,
          'category_id': v.categoryId,
          'container_ext': v.containerExtension,
          'poster_url': v.posterUrl,
          'rating': v.rating,
          'year': v.year,
          'tmdb_id': v.tmdbId,
          'added_ts': v.addedTs,
          'quality_badge': v.qualityBadge,
          'language_tag': v.languageTag,
          'is_hevc': v.isHevc ? 1 : 0,
          'is_3d': v.is3d ? 1 : 0,
          'country_code': v.countryCode,
          'extra_tags': jsonEncode(v.extraTags),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> replaceSeries(String accountId, List<SeriesItem> items) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('series_items', where: 'account_id = ?', whereArgs: [accountId]);
      final batch = txn.batch();
      for (final s in items) {
        batch.insert('series_items', {
          'account_id': accountId,
          'series_id': s.seriesId,
          'raw_name': s.rawName,
          'clean_name': s.cleanName,
          'group_key': s.groupKey,
          'category_id': s.categoryId,
          'cover_url': s.coverUrl,
          'plot': s.plot,
          'cast_text': s.cast,
          'director': s.director,
          'genre': s.genre,
          'release_date': s.releaseDate,
          'year': s.year,
          'rating': s.rating,
          'tmdb_id': s.tmdbId,
          'last_modified_ts': s.lastModifiedTs,
          'quality_badge': s.qualityBadge,
          'language_tag': s.languageTag,
          'is_hevc': s.isHevc ? 1 : 0,
          'is_finished': s.isFinished ? 1 : 0,
          'country_code': s.countryCode,
          'extra_tags': jsonEncode(s.extraTags),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<MediaCategory>> getCategories(String accountId, MediaType type) async {
    final db = await database;
    final rows = await db.query(
      'categories',
      where: 'account_id = ? AND type = ?',
      whereArgs: [accountId, type.name],
    );
    return rows
        .map((r) => MediaCategory(
              id: r['category_id'] as String,
              name: r['category_name'] as String,
              type: type,
              parentId: r['parent_id'] as String?,
              itemCount: (r['item_count'] as int?) ?? 0,
            ))
        .toList();
  }

  Future<List<LiveChannel>> queryLiveChannels({
    required String accountId,
    List<String>? categoryIds,
    String? search,
    bool hideDividers = false,
    int limit = 2000,
  }) async {
    final db = await database;
    final where = <String>['account_id = ?'];
    final args = <Object?>[accountId];

    if (categoryIds != null && categoryIds.isNotEmpty) {
      where.add('category_id IN (${List.filled(categoryIds.length, '?').join(',')})');
      args.addAll(categoryIds);
    }
    if (hideDividers) {
      where.add('is_divider = 0');
    }
    if (search != null && search.trim().isNotEmpty) {
      for (final token in _tokenizeSearch(search)) {
        final q = '%$token%';
        where.add('(LOWER(clean_name) LIKE ? OR LOWER(raw_name) LIKE ?)');
        args.addAll([q, q]);
      }
    }

    final rows = await db.query(
      'live_channels',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: _liveOrderBy(search),
      limit: limit,
    );
    return rows.map(_mapLive).toList();
  }

  Future<List<VodGroup>> queryVodGroups({
    required String accountId,
    List<String>? categoryIds,
    String? search,
    String? qualityFilter,
    String? extensionFilter,
    SortOption sort = SortOption.addedDesc,
    bool deduplicate = true,
    int limit = 600,
  }) async {
    final db = await database;
    final where = <String>['account_id = ?'];
    final args = <Object?>[accountId];

    if (categoryIds != null && categoryIds.isNotEmpty) {
      where.add('category_id IN (${List.filled(categoryIds.length, '?').join(',')})');
      args.addAll(categoryIds);
    }
    if (search != null && search.trim().isNotEmpty) {
      for (final token in _tokenizeSearch(search)) {
        final q = '%$token%';
        where.add(
          "(LOWER(clean_name) LIKE ? OR LOWER(raw_name) LIKE ? OR LOWER(COALESCE(extra_tags,'')) LIKE ? OR CAST(COALESCE(year,'') AS TEXT) LIKE ?)",
        );
        args.addAll([q, q, q, q]);
      }
    }
    if (qualityFilter != null && qualityFilter.isNotEmpty && qualityFilter != 'ALL') {
      if (qualityFilter == '3D') {
        where.add('is_3d = 1');
      } else if (qualityFilter == '4K') {
        where.add("(quality_badge = '4K' OR quality_badge = '4K+')");
      } else {
        where.add('quality_badge = ?');
        args.add(qualityFilter);
      }
    }
    if (extensionFilter != null && extensionFilter.isNotEmpty && extensionFilter != 'ALL') {
      where.add('LOWER(container_ext) = ?');
      args.add(extensionFilter.toLowerCase());
    }

    final orderBy = switch (sort) {
      SortOption.addedDesc => 'added_ts DESC, clean_name ASC',
      SortOption.ratingDesc => 'rating DESC, added_ts DESC',
      SortOption.nameAsc => 'clean_name ASC',
      SortOption.yearDesc => 'COALESCE(year, 0) DESC, rating DESC',
    };

    final fetchLimit = deduplicate ? limit * 3 : limit;
    final rows = await db.query(
      'vod_streams',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: orderBy,
      limit: fetchLimit,
    );
    final items = rows.map(_mapVod).toList();
    if (!deduplicate) {
      return items
          .map((v) => VodGroup(groupKey: 'vod_${v.streamId}', primary: v, versions: [v]))
          .toList();
    }

    final grouped = CatalogParser.groupVodItems(items);
    final queryLower = search?.trim().toLowerCase() ?? '';
    if (queryLower.isNotEmpty) {
      grouped.sort((a, b) {
        final ra = _searchRelevance(a.primary.cleanName, queryLower);
        final rb = _searchRelevance(b.primary.cleanName, queryLower);
        if (ra != rb) return ra.compareTo(rb);
        return b.primary.rating.compareTo(a.primary.rating);
      });
    } else {
      // Preserve sort order by primary item
      switch (sort) {
        case SortOption.addedDesc:
          grouped.sort((a, b) => b.primary.addedTs.compareTo(a.primary.addedTs));
        case SortOption.ratingDesc:
          grouped.sort((a, b) => b.primary.rating.compareTo(a.primary.rating));
        case SortOption.nameAsc:
          grouped.sort((a, b) => a.primary.cleanName.toLowerCase().compareTo(b.primary.cleanName.toLowerCase()));
        case SortOption.yearDesc:
          grouped.sort((a, b) => (b.primary.year ?? 0).compareTo(a.primary.year ?? 0));
      }
    }
    return grouped.length > limit ? grouped.sublist(0, limit) : grouped;
  }

  /// Fetch ALL duplicate quality/language versions for a movie across the whole server.
  Future<VodGroup?> getVodGroupByKey(String accountId, String groupKey) async {
    final db = await database;
    final rows = await db.query(
      'vod_streams',
      where: 'account_id = ? AND group_key = ?',
      whereArgs: [accountId, groupKey],
    );
    if (rows.isEmpty) return null;
    final grouped = CatalogParser.groupVodItems(rows.map(_mapVod).toList());
    return grouped.first;
  }

  Future<List<SeriesGroup>> querySeriesGroups({
    required String accountId,
    List<String>? categoryIds,
    String? search,
    String? genreFilter,
    SortOption sort = SortOption.addedDesc,
    bool deduplicate = true,
    int limit = 600,
  }) async {
    final db = await database;
    final where = <String>['account_id = ?'];
    final args = <Object?>[accountId];

    if (categoryIds != null && categoryIds.isNotEmpty) {
      where.add('category_id IN (${List.filled(categoryIds.length, '?').join(',')})');
      args.addAll(categoryIds);
    }
    if (search != null && search.trim().isNotEmpty) {
      for (final token in _tokenizeSearch(search)) {
        final q = '%$token%';
        where.add(
          "(LOWER(clean_name) LIKE ? OR LOWER(raw_name) LIKE ? OR LOWER(COALESCE(genre,'')) LIKE ? OR CAST(COALESCE(year,'') AS TEXT) LIKE ?)",
        );
        args.addAll([q, q, q, q]);
      }
    }
    if (genreFilter != null && genreFilter.isNotEmpty && genreFilter != 'ALL') {
      where.add("LOWER(COALESCE(genre,'')) LIKE ?");
      args.add('%${genreFilter.toLowerCase()}%');
    }

    final orderBy = switch (sort) {
      SortOption.addedDesc => 'last_modified_ts DESC, clean_name ASC',
      SortOption.ratingDesc => 'rating DESC, last_modified_ts DESC',
      SortOption.nameAsc => 'clean_name ASC',
      SortOption.yearDesc => 'COALESCE(year, 0) DESC, rating DESC',
    };

    final fetchLimit = deduplicate ? limit * 3 : limit;
    final rows = await db.query(
      'series_items',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: orderBy,
      limit: fetchLimit,
    );
    final items = rows.map(_mapSeries).toList();
    if (!deduplicate) {
      return items
          .map((s) => SeriesGroup(groupKey: 'series_${s.seriesId}', primary: s, versions: [s]))
          .toList();
    }

    final grouped = CatalogParser.groupSeriesItems(items);
    final queryLower = search?.trim().toLowerCase() ?? '';
    if (queryLower.isNotEmpty) {
      grouped.sort((a, b) {
        final ra = _searchRelevance(a.primary.cleanName, queryLower);
        final rb = _searchRelevance(b.primary.cleanName, queryLower);
        if (ra != rb) return ra.compareTo(rb);
        return b.primary.rating.compareTo(a.primary.rating);
      });
    } else {
      switch (sort) {
        case SortOption.addedDesc:
          grouped.sort((a, b) => b.primary.lastModifiedTs.compareTo(a.primary.lastModifiedTs));
        case SortOption.ratingDesc:
          grouped.sort((a, b) => b.primary.rating.compareTo(a.primary.rating));
        case SortOption.nameAsc:
          grouped.sort((a, b) => a.primary.cleanName.toLowerCase().compareTo(b.primary.cleanName.toLowerCase()));
        case SortOption.yearDesc:
          grouped.sort((a, b) => (b.primary.year ?? 0).compareTo(a.primary.year ?? 0));
      }
    }
    return grouped.length > limit ? grouped.sublist(0, limit) : grouped;
  }

  Future<SeriesGroup?> getSeriesGroupByKey(String accountId, String groupKey) async {
    final db = await database;
    final rows = await db.query(
      'series_items',
      where: 'account_id = ? AND group_key = ?',
      whereArgs: [accountId, groupKey],
    );
    if (rows.isEmpty) return null;
    final grouped = CatalogParser.groupSeriesItems(rows.map(_mapSeries).toList());
    return grouped.first;
  }

  Future<List<String>> getTopSeriesGenres(String accountId, {int limit = 16}) async {
    final db = await database;
    final rows = await db.rawQuery(
      "SELECT genre FROM series_items WHERE account_id = ? AND genre IS NOT NULL AND genre != '' LIMIT 4000",
      [accountId],
    );
    final counts = <String, int>{};
    for (final r in rows) {
      final raw = r['genre']?.toString() ?? '';
      for (final g in raw.split(RegExp(r'[,/|]+'))) {
        final clean = g.trim();
        if (clean.length >= 2) {
          counts[clean] = (counts[clean] ?? 0) + 1;
        }
      }
    }
    final entries = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(limit).map((e) => e.key).toList();
  }

  Future<List<FavoriteEntry>> getFavorites(String accountId) async {
    final db = await database;
    final rows = await db.query(
      'favorites',
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'added_at DESC',
    );
    return rows
        .map((r) => FavoriteEntry(
              key: r['fav_key'] as String,
              type: MediaType.values.byName(r['type'] as String),
              itemId: r['item_id'] as String,
              title: r['title'] as String,
              posterUrl: r['poster_url'] as String?,
              subtitle: r['subtitle'] as String?,
              addedAt: DateTime.tryParse(r['added_at'] as String) ?? DateTime.now(),
            ))
        .toList();
  }

  Future<void> upsertFavorite(String accountId, FavoriteEntry fav) async {
    final db = await database;
    await db.insert('favorites', {
      'account_id': accountId,
      'fav_key': fav.key,
      'type': fav.type.name,
      'item_id': fav.itemId,
      'title': fav.title,
      'poster_url': fav.posterUrl,
      'subtitle': fav.subtitle,
      'added_at': fav.addedAt.toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> removeFavorite(String accountId, String key) async {
    final db = await database;
    await db.delete(
      'favorites',
      where: 'account_id = ? AND fav_key = ?',
      whereArgs: [accountId, key],
    );
  }

  Future<List<HistoryEntry>> getHistory(String accountId, {int limit = 100}) async {
    final db = await database;
    final rows = await db.query(
      'watch_history',
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'watched_at DESC',
      limit: limit,
    );
    return rows
        .map((r) => HistoryEntry(
              key: r['hist_key'] as String,
              type: MediaType.values.byName(r['type'] as String),
              itemId: r['item_id'] as String,
              title: r['title'] as String,
              streamUrl: r['stream_url'] as String,
              posterUrl: r['poster_url'] as String?,
              subtitle: r['subtitle'] as String?,
              watchedAt: DateTime.tryParse(r['watched_at'] as String) ?? DateTime.now(),
              positionSeconds: (r['position_secs'] as int?) ?? 0,
              durationSeconds: (r['duration_secs'] as int?) ?? 0,
              containerExtension: r['container_ext'] as String?,
              seriesId: r['series_id'] as int?,
              seasonNum: r['season_num'] as int?,
              episodeNum: r['episode_num'] as int?,
            ))
        .toList();
  }

  Future<void> upsertHistory(String accountId, HistoryEntry h) async {
    final db = await database;
    await db.insert('watch_history', {
      'account_id': accountId,
      'hist_key': h.key,
      'type': h.type.name,
      'item_id': h.itemId,
      'title': h.title,
      'stream_url': h.streamUrl,
      'poster_url': h.posterUrl,
      'subtitle': h.subtitle,
      'watched_at': h.watchedAt.toIso8601String(),
      'position_secs': h.positionSeconds,
      'duration_secs': h.durationSeconds,
      'container_ext': h.containerExtension,
      'series_id': h.seriesId,
      'season_num': h.seasonNum,
      'episode_num': h.episodeNum,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearHistory(String accountId) async {
    final db = await database;
    await db.delete('watch_history', where: 'account_id = ?', whereArgs: [accountId]);
  }

  Future<List<DownloadTask>> getDownloads() async {
    final db = await database;
    final rows = await db.query('downloads', orderBy: 'created_at DESC');
    return rows
        .map((r) => DownloadTask(
              id: r['id'] as String,
              url: r['url'] as String,
              filePath: r['file_path'] as String,
              title: r['title'] as String,
              type: MediaType.values.byName(r['type'] as String),
              subtitle: r['subtitle'] as String?,
              posterUrl: r['poster_url'] as String?,
              status: _parseDownloadStatus(r['status'] as String),
              receivedBytes: (r['received_bytes'] as int?) ?? 0,
              totalBytes: (r['total_bytes'] as int?) ?? 0,
              errorMessage: r['error_message'] as String?,
              createdAt: DateTime.tryParse(r['created_at'] as String) ?? DateTime.now(),
            ))
        .toList();
  }

  Future<void> upsertDownload(DownloadTask t) async {
    final db = await database;
    await db.insert('downloads', {
      'id': t.id,
      'url': t.url,
      'file_path': t.filePath,
      'title': t.title,
      'type': t.type.name,
      'subtitle': t.subtitle,
      'poster_url': t.posterUrl,
      'status': t.status.name,
      'received_bytes': t.receivedBytes,
      'total_bytes': t.totalBytes,
      'error_message': t.errorMessage,
      'created_at': t.createdAt.toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteDownload(String id) async {
    final db = await database;
    await db.delete('downloads', where: 'id = ?', whereArgs: [id]);
  }

  Future<Map<String, int>> getCatalogCounts(String accountId) async {
    final db = await database;
    final live = (await db.rawQuery(
      'SELECT COUNT(*) as c FROM live_channels WHERE account_id = ? AND is_divider = 0',
      [accountId],
    )).first['c'] as int? ?? 0;
    final vod = (await db.rawQuery(
      'SELECT COUNT(*) as c FROM vod_streams WHERE account_id = ?',
      [accountId],
    )).first['c'] as int? ?? 0;
    final series = (await db.rawQuery(
      'SELECT COUNT(*) as c FROM series_items WHERE account_id = ?',
      [accountId],
    )).first['c'] as int? ?? 0;
    return {'live': live, 'vod': vod, 'series': series};
  }

  DownloadStatus _parseDownloadStatus(String raw) {
    final s = DownloadStatus.values.where((e) => e.name == raw).firstOrNull;
    // Any download that was mid-flight on app close comes back paused
    if (s == DownloadStatus.downloading || s == DownloadStatus.queued) {
      return DownloadStatus.paused;
    }
    return s ?? DownloadStatus.paused;
  }

  LiveChannel _mapLive(Map<String, Object?> r) => LiveChannel(
        streamId: r['stream_id'] as int,
        rawName: r['raw_name'] as String,
        cleanName: r['clean_name'] as String,
        categoryId: r['category_id'] as String,
        num: (r['num'] as int?) ?? 0,
        iconUrl: r['icon_url'] as String?,
        epgChannelId: r['epg_channel_id'] as String?,
        tvArchive: (r['tv_archive'] as int? ?? 0) == 1,
        tvArchiveDurationDays: (r['tv_archive_duration'] as int?) ?? 0,
        qualityBadge: r['quality_badge'] as String?,
        countryCode: r['country_code'] as String?,
        isDivider: (r['is_divider'] as int? ?? 0) == 1,
        tags: _decodeStringList(r['tags'] as String?),
        addedTs: (r['added_ts'] as int?) ?? 0,
      );

  VodItem _mapVod(Map<String, Object?> r) => VodItem(
        streamId: r['stream_id'] as int,
        rawName: r['raw_name'] as String,
        cleanName: r['clean_name'] as String,
        groupKey: r['group_key'] as String,
        categoryId: r['category_id'] as String,
        containerExtension: r['container_ext'] as String,
        posterUrl: r['poster_url'] as String?,
        rating: ((r['rating'] as num?) ?? 0).toDouble(),
        year: r['year'] as int?,
        tmdbId: r['tmdb_id'] as String?,
        addedTs: (r['added_ts'] as int?) ?? 0,
        qualityBadge: r['quality_badge'] as String?,
        languageTag: r['language_tag'] as String?,
        isHevc: (r['is_hevc'] as int? ?? 0) == 1,
        is3d: (r['is_3d'] as int? ?? 0) == 1,
        countryCode: r['country_code'] as String?,
        extraTags: _decodeStringList(r['extra_tags'] as String?),
      );

  SeriesItem _mapSeries(Map<String, Object?> r) => SeriesItem(
        seriesId: r['series_id'] as int,
        rawName: r['raw_name'] as String,
        cleanName: r['clean_name'] as String,
        groupKey: r['group_key'] as String,
        categoryId: r['category_id'] as String,
        coverUrl: r['cover_url'] as String?,
        plot: r['plot'] as String?,
        cast: r['cast_text'] as String?,
        director: r['director'] as String?,
        genre: r['genre'] as String?,
        releaseDate: r['release_date'] as String?,
        year: r['year'] as int?,
        rating: ((r['rating'] as num?) ?? 0).toDouble(),
        tmdbId: r['tmdb_id'] as String?,
        lastModifiedTs: (r['last_modified_ts'] as int?) ?? 0,
        qualityBadge: r['quality_badge'] as String?,
        languageTag: r['language_tag'] as String?,
        isHevc: (r['is_hevc'] as int? ?? 0) == 1,
        isFinished: (r['is_finished'] as int? ?? 0) == 1,
        countryCode: r['country_code'] as String?,
        extraTags: _decodeStringList(r['extra_tags'] as String?),
      );

  List<String> _decodeStringList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List).map((e) => e.toString()).toList();
    } catch (_) {
      return const [];
    }
  }

  List<String> _tokenizeSearch(String raw) {
    return raw
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
  }

  String _liveOrderBy(String? search) {
    if (search != null && search.trim().isNotEmpty) {
      return 'LENGTH(clean_name) ASC, clean_name ASC';
    }
    return 'num ASC, stream_id ASC';
  }

  /// Lower score = better match (exact > starts with > word boundary > substring).
  int _searchRelevance(String title, String queryLower) {
    final t = title.toLowerCase().trim();
    if (t == queryLower) return 0;
    if (t.startsWith('$queryLower ') || t.startsWith('$queryLower:')) return 1;
    if (t.startsWith(queryLower)) return 2;
    if (t.contains(' $queryLower')) return 3;
    return 4;
  }
}
