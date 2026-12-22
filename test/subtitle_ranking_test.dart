import 'package:flutter_test/flutter_test.dart';
import 'package:xtream_player/core/services/subtitle_service.dart';

void main() {
  group('SubtitleService.computeRankScore', () {
    test('ranks 4.3/5 with 100 votes higher than 5.0/5 with only 2 votes', () {
      const fewVotesFiveStars = ExternalSubtitle(
        id: 'a',
        language: 'ar',
        displayLanguage: 'Arabic',
        name: 'Movie.2024.WEB.srt',
        downloadUrl: 'https://example.com/a',
        format: 'srt',
        source: 'OpenSubtitles',
        ratingOutOf10: 10.0, // 5.0 / 5
        voteCount: 2,
        downloadCount: 500,
        encoding: 'UTF-8',
        matchedBy: 'imdbid',
      );

      const manyVotesFourThree = ExternalSubtitle(
        id: 'b',
        language: 'ar',
        displayLanguage: 'Arabic',
        name: 'Movie.2024.WEB.srt',
        downloadUrl: 'https://example.com/b',
        format: 'srt',
        source: 'OpenSubtitles',
        ratingOutOf10: 8.6, // 4.3 / 5
        voteCount: 100,
        downloadCount: 500,
        encoding: 'UTF-8',
        matchedBy: 'imdbid',
      );

      final scoreA = SubtitleService.computeRankScore(fewVotesFiveStars);
      final scoreB = SubtitleService.computeRankScore(manyVotesFourThree);

      expect(scoreB, greaterThan(scoreA));
    });

    test('penalizes subtitles with bad reports heavily', () {
      const clean = ExternalSubtitle(
        id: 'clean',
        language: 'it',
        displayLanguage: 'Italian',
        name: 'Movie.2024.1080p.WEB.srt',
        downloadUrl: 'https://example.com/clean',
        format: 'srt',
        source: 'OpenSubtitles',
        ratingOutOf10: 8.0,
        voteCount: 15,
        downloadCount: 1000,
        badCount: 0,
        encoding: 'UTF-8',
        matchedBy: 'imdbid',
      );

      const broken = ExternalSubtitle(
        id: 'broken',
        language: 'it',
        displayLanguage: 'Italian',
        name: 'Movie.2024.1080p.WEB.srt',
        downloadUrl: 'https://example.com/broken',
        format: 'srt',
        source: 'OpenSubtitles',
        ratingOutOf10: 8.0,
        voteCount: 15,
        downloadCount: 1000,
        badCount: 4,
        encoding: 'UTF-8',
        matchedBy: 'imdbid',
      );

      expect(
        SubtitleService.computeRankScore(clean),
        greaterThan(SubtitleService.computeRankScore(broken) + 20),
      );
    });

    test('gives bonuses for resolution match, featured, and non-HI', () {
      const base = ExternalSubtitle(
        id: 'base',
        language: 'it',
        displayLanguage: 'Italian',
        name: 'Movie.2024.720p.srt',
        downloadUrl: 'https://example.com/base',
        format: 'srt',
        source: 'OpenSubtitles',
        isHearingImpaired: true,
        isFeatured: false,
        downloadCount: 5000,
        matchedBy: 'imdbid',
      );

      const matched = ExternalSubtitle(
        id: 'matched',
        language: 'it',
        displayLanguage: 'Italian',
        name: 'Movie.2024.2160p.HEVC.srt',
        downloadUrl: 'https://example.com/matched',
        format: 'srt',
        source: 'OpenSubtitles',
        isHearingImpaired: false,
        isFeatured: true,
        downloadCount: 5000,
        encoding: 'UTF-8',
        matchedBy: 'imdbid',
      );

      final sBase = SubtitleService.computeRankScore(
        base,
        targetQuality: '4K',
        targetIsHevc: true,
      );
      final sMatched = SubtitleService.computeRankScore(
        matched,
        targetQuality: '4K',
        targetIsHevc: true,
      );
      expect(sMatched, greaterThan(sBase + 10));
    });

    test('unrated highly-downloaded subtitle beats poorly-rated low-trust file', () {
      const popularUnrated = ExternalSubtitle(
        id: 'pop',
        language: 'ar',
        displayLanguage: 'Arabic',
        name: 'Dune.Part.Two.2024.WEB.srt',
        downloadUrl: 'https://example.com/pop',
        format: 'srt',
        source: 'OpenSubtitles',
        ratingOutOf10: 0,
        voteCount: 0,
        downloadCount: 147131,
        encoding: 'UTF-8',
        matchedBy: 'imdbid',
      );

      const poorlyRated = ExternalSubtitle(
        id: 'bad',
        language: 'ar',
        displayLanguage: 'Arabic',
        name: 'Dune.Part.Two.2024.WEB.srt',
        downloadUrl: 'https://example.com/bad',
        format: 'srt',
        source: 'OpenSubtitles',
        ratingOutOf10: 2.0,
        voteCount: 10,
        downloadCount: 20,
        encoding: 'UTF-8',
        matchedBy: 'imdbid',
      );

      expect(
        SubtitleService.computeRankScore(popularUnrated),
        greaterThan(SubtitleService.computeRankScore(poorlyRated) + 25),
      );
    });
  });
}
