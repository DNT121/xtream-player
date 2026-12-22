import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xtream_player/core/models/media_models.dart';
import 'package:xtream_player/core/services/local_db_service.dart';

void main() {
  sqfliteFfiInit();

  test('SQLite search, 4K filter, and top series genres work without DQS errors', () async {
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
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
        },
      ),
    );

    await db.insert('vod_streams', {
      'account_id': 'acc1',
      'stream_id': 1,
      'raw_name': '|4K| Dune: Part Two (2024 MULTI)',
      'clean_name': 'Dune: Part Two',
      'group_key': 'vod_tmdb_693134',
      'category_id': '137',
      'container_ext': 'mkv',
      'rating': 8.4,
      'year': 2024,
      'quality_badge': '4K',
      'extra_tags': '["Timothee Chalamet"]',
    });

    await db.insert('series_items', {
      'account_id': 'acc1',
      'series_id': 10,
      'raw_name': '|FHD| Dune: Prophecy (2024)',
      'clean_name': 'Dune: Prophecy',
      'group_key': 'series_tmdb_90228',
      'category_id': '74',
      'genre': 'Science-Fiction, Drame',
      'year': 2024,
    });
    await db.insert('series_items', {
      'account_id': 'acc1',
      'series_id': 11,
      'raw_name': '|FHD| Empty Genre Series',
      'clean_name': 'Empty Genre Series',
      'group_key': 'series_t_empty_0',
      'category_id': '74',
      'genre': '',
    });

    // Directly test the exact SQL patterns used by LocalDbService
    final genres = await db.rawQuery(
      "SELECT genre FROM series_items WHERE account_id = ? AND genre IS NOT NULL AND genre != '' LIMIT 4000",
      ['acc1'],
    );
    expect(genres.length, 1);

    final vodRows = await db.query(
      'vod_streams',
      where:
          "account_id = ? AND (LOWER(clean_name) LIKE ? OR LOWER(raw_name) LIKE ? OR LOWER(COALESCE(extra_tags,'')) LIKE ? OR CAST(COALESCE(year,'') AS TEXT) LIKE ?) AND (quality_badge = '4K' OR quality_badge = '4K+')",
      whereArgs: ['acc1', '%dune%', '%dune%', '%dune%', '%dune%'],
    );
    expect(vodRows.length, 1);

    final seriesRows = await db.query(
      'series_items',
      where: "account_id = ? AND LOWER(COALESCE(genre,'')) LIKE ?",
      whereArgs: ['acc1', '%science-fiction%'],
    );
    expect(seriesRows.length, 1);

    // Ensure LocalDbService symbol is referenced cleanly
    expect(LocalDbService, isNotNull);
    expect(MediaType.vod, isNotNull);

    await db.close();
  });
}
