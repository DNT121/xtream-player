import 'package:flutter_test/flutter_test.dart';
import 'package:xtream_player/core/models/media_models.dart';
import 'package:xtream_player/core/services/catalog_parser.dart';
import 'package:xtream_player/core/services/category_organizer.dart';
import 'package:xtream_player/core/services/xtream_api_service.dart';

void main() {
  group('CatalogParser.parseVodOrSeries', () {
    test('extracts quality, multi, actor tag, and year cleanly', () {
      final p = CatalogParser.parseVodOrSeries(
        "|FHD| Insaisissables 3 (2025 MULTI) Now You See Me: Now You Don't |Morgan Freeman|",
      );
      expect(p.qualityBadge, 'FHD');
      expect(p.languageTag, 'MULTI');
      expect(p.year, 2025);
      expect(p.extraTags, contains('Morgan Freeman'));
      expect(p.cleanTitle, contains('Insaisissables 3'));
      expect(p.cleanTitle, isNot(contains('|FHD|')));
      expect(p.cleanTitle, isNot(contains('Morgan Freeman')));
    });

    test('handles HEVC, FIN, 4K+, 3D, and MULLTI typo', () {
      final s = CatalogParser.parseVodOrSeries(
        "|FHD| DC's Legends of Tomorrow (2016 MULTI) |HEVC||",
      );
      expect(s.qualityBadge, 'FHD');
      expect(s.languageTag, 'MULTI');
      expect(s.isHevc, isTrue);
      expect(s.year, 2016);

      final fin = CatalogParser.parseVodOrSeries(
        '|AR| صبر أم أيوب (SA) صبر ام ايوب |FIN|',
      );
      expect(fin.countryCode, 'AR');
      expect(fin.isFinished, isTrue);

      final typo = CatalogParser.parseVodOrSeries(
        '|FHD| Alvdan, apprenti Viking (2018 MULLTI)',
      );
      expect(typo.languageTag, 'MULTI');
      expect(typo.year, 2018);

      final k4 = CatalogParser.parseVodOrSeries(
        '|4K+| Au-delà de nos rêves (1998 MULTI) What Dreams May Come',
      );
      expect(k4.qualityBadge, '4K+');
      expect(k4.year, 1998);
    });

    test('groups duplicate quality/language VOD versions into one card', () {
      final sd = VodItem(
        streamId: 1,
        rawName: '|SD| Sauvons les meubles (2025)',
        cleanName: 'Sauvons les meubles',
        groupKey: CatalogParser.buildGroupKey(
          type: MediaType.vod,
          cleanTitle: 'Sauvons les meubles',
          year: 2025,
          tmdbId: '99999',
        ),
        categoryId: '231',
        containerExtension: 'mkv',
        qualityBadge: 'SD',
      );
      final fhd = VodItem(
        streamId: 2,
        rawName: '|FHD| Sauvons les meubles (2025)',
        cleanName: 'Sauvons les meubles',
        groupKey: CatalogParser.buildGroupKey(
          type: MediaType.vod,
          cleanTitle: 'Sauvons les meubles',
          year: 2025,
          tmdbId: '99999',
        ),
        categoryId: '231',
        containerExtension: 'mkv',
        qualityBadge: 'FHD',
      );
      final groups = CatalogParser.groupVodItems([sd, fhd]);
      expect(groups.length, 1);
      expect(groups.first.versions.length, 2);
      expect(groups.first.primary.qualityBadge, 'FHD');
    });
  });

  group('CatalogParser.parseLiveChannel', () {
    test('detects provider divider banners cleanly', () {
      final d1 = CatalogParser.parseLiveChannel('▼-▼-|ES| ESPAGNE |ES|-▼-▼');
      expect(d1.isDivider, isTrue);
      expect(d1.cleanTitle, contains('ESPAGNE'));

      final d2 = CatalogParser.parseLiveChannel(
        '------▼|CA|-CHAINES.CANADIENNES-|CA|▼------',
      );
      expect(d2.isDivider, isTrue);

      final d3 = CatalogParser.parseLiveChannel('▀▄ USA ▀▄ beIN SPORTS ▄▀▄');
      expect(d3.isDivider, isTrue);
    });

    test('parses normal channel tags', () {
      final ch = CatalogParser.parseLiveChannel('|AR| BEIN SPORTS 1 HD (50 FPS)');
      expect(ch.isDivider, isFalse);
      expect(ch.countryCode, 'AR');
      expect(ch.qualityBadge, 'HD');
      expect(ch.extraTags, contains('50 FPS'));
    });
  });

  group('CategoryOrganizer', () {
    test('groups DZ, France, Sports, Radio for Live TV', () {
      final groups = CategoryOrganizer.organizeLive(const [
        MediaCategory(id: '112', name: '|DZ| Algérie الجزائر', type: MediaType.live),
        MediaCategory(id: '2', name: '|FR| GENERAL France [HD]', type: MediaType.live),
        MediaCategory(id: '234', name: '|FR| Bein Sports France', type: MediaType.live),
        MediaCategory(id: '106', name: '|MULTI| Radio', type: MediaType.live),
      ]);
      final ids = groups.map((g) => g.id).toList();
      expect(ids, containsAll(['dz', 'france', 'sports', 'radio']));
      expect(ids.first, 'dz');
      expect(ids.last, 'radio');
    });

    test('groups Oscars for VOD and Ramadan for Series', () {
      final vodGroups = CategoryOrganizer.organizeVod(const [
        MediaCategory(id: '239', name: 'Oscar |2026|', type: MediaType.vod),
        MediaCategory(id: '218', name: 'Oscar |2025|', type: MediaType.vod),
        MediaCategory(id: '231', name: '|2026| Nouveauté', type: MediaType.vod),
      ]);
      expect(
        vodGroups.firstWhere((g) => g.id == 'oscars').categories.length,
        2,
      );

      final seriesGroups = CategoryOrganizer.organizeSeries(const [
        MediaCategory(id: '232', name: 'Ramadan |2026| رمضان', type: MediaType.series),
        MediaCategory(id: '217', name: 'Ramadan |2025| رمضان', type: MediaType.series),
      ]);
      expect(
        seriesGroups.firstWhere((g) => g.id == 'ramadan').categories.length,
        2,
      );
    });
  });

  group('XtreamApiService.parseConnectionInput', () {
    test('parses full get.php M3U link automatically', () {
      final res = XtreamApiService.parseConnectionInput(
        rawUrl: 'http://example.com:8080/get.php?username=alice&password=secret&type=m3u_plus',
        username: '',
        password: '',
      );
      expect(res.serverUrl, 'http://example.com:8080');
      expect(res.username, 'alice');
      expect(res.password, 'secret');
    });
  });
}
