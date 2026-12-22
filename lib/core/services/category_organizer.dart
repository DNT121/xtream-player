import '../models/media_models.dart';

/// Organizes raw server categories into clean, collapsible sidebar groups
/// tailored for Algerian/French/Arabic/International Xtream servers while
/// gracefully handling any other Xtream provider as well.
class CategoryOrganizer {
  static List<CategoryGroup> organizeLive(List<MediaCategory> categories) {
    final buckets = <String, List<MediaCategory>>{};
    void put(String key, MediaCategory cat) {
      buckets.putIfAbsent(key, () => []).add(cat);
    }

    for (final c in categories) {
      final n = c.name.toLowerCase();
      if (_hasAny(n, ['radio'])) {
        put('radio', c);
      } else if (_hasAny(n, ['|dz|', 'algérie', 'algerie', 'الجزائر'])) {
        put('dz', c);
      } else if (_hasAny(n, ['sport', 'bein', 'dazn', 'liga', 'alwan', 'رياضة'])) {
        put('sports', c);
      } else if (_hasAny(n, ['information', 'news', 'اخبار'])) {
        put('news', c);
      } else if (_hasAny(n, ['enfant', 'dessin', 'kids', 'اطفال'])) {
        put('kids', c);
      } else if (_hasAny(n, ['manga', 'game'])) {
        put('anime', c);
      } else if (_hasAny(n, ['musique', 'cuisine', 'téléréalité', 'religion', 'اسلاميات'])) {
        put('lifestyle', c);
      } else if (_hasAny(n, ['|fr|', 'france', '4k] |multi|', 'documentaire']) &&
          !_hasAny(n, ['|ar|', 'arabe'])) {
        put('france', c);
      } else if (_hasAny(n, ['|ar|', 'arabe', 'shahid', 'roya', 'عربي'])) {
        put('arabic', c);
      } else if (_hasAny(n, ['|be|', 'belge', '|ch|', 'suisse', '|ca|', 'canada'])) {
        put('francophone', c);
      } else if (_hasAny(n, ['|us|', 'usa', '|gb|', 'angleterre', 'england', 'uk'])) {
        put('us_uk', c);
      } else if (_hasAny(n, ['|tr|', 'turquie', '|af|', 'afrique'])) {
        put('tr_af', c);
      } else if (_hasAny(n, ['|es|', '|it|', '|de|', '|nl|', '|pl|', '|ru|', '|gr|', '|al|', '|ro|', '|pt|'])) {
        put('europe', c);
      } else if (_hasAny(n, ['|br|', '|in|', '|jp|', '|kr|', 'japan', 'corée', 'coree', 'inde'])) {
        put('world', c);
      } else {
        put('other', c);
      }
    }

    const specs = [
      ('dz', 'Algérie (DZ)', 'flag', true),
      ('france', 'France & 4K', 'tv', true),
      ('sports', 'Sports', 'sports', true),
      ('arabic', 'Arabic / MENA', 'public', false),
      ('news', 'News', 'newspaper', false),
      ('kids', 'Kids & Cartoons', 'child', false),
      ('anime', 'Anime & Gaming', 'videogame', false),
      ('francophone', 'Belgium, Swiss & Canada', 'language', false),
      ('us_uk', 'USA & UK', 'movie', false),
      ('europe', 'Europe', 'euro', false),
      ('tr_af', 'Turkey & Africa', 'explore', false),
      ('world', 'World & Asia', 'public', false),
      ('lifestyle', 'Music, Food & Religion', 'music', false),
      ('other', 'Other Channels', 'folder', false),
      ('radio', 'Radio', 'radio', false),
    ];

    return _buildGroups(specs, buckets);
  }

  static List<CategoryGroup> organizeVod(List<MediaCategory> categories) {
    final buckets = <String, List<MediaCategory>>{};
    void put(String key, MediaCategory cat) {
      buckets.putIfAbsent(key, () => []).add(cat);
    }

    for (final c in categories) {
      final n = c.name.toLowerCase();
      if (_hasAny(n, ['oscar'])) {
        put('oscars', c);
      } else if (_hasAny(n, ['nouveaut', 'box office', '4k', '3d', 'coup de', 'classic'])) {
        put('featured', c);
      } else if (_hasAny(n, ['films alg', 'films arab', 'arabe -', 'films turc', 'films fran', 'films cor', 'asiatique'])) {
        put('regions', c);
      } else if (_hasAny(n, ['enfant', 'manga', 'animation', 'jeunesse'])) {
        put('kids', c);
      } else if (_hasAny(n, ['action', 'arts martiaux', 'combat', 'aventure', 'super-h', 'guerre', 'western', 'voiture', 'maritime', 'péplum', 'peplum', 'catastrophe', 'vengeance'])) {
        put('action', c);
      } else if (_hasAny(n, ['thriller', 'crime', 'policier', 'mafia', 'braquage', 'arnaque', 'casse-t', 'espionnage', 'juridique', 'prison', 'tueur'])) {
        put('thriller', c);
      } else if (_hasAny(n, ['comedie', 'comédie', 'romance', 'musical', 'dance'])) {
        put('comedy', c);
      } else if (_hasAny(n, ['science-fiction', 'fantastique', 'horreur'])) {
        put('scifi', c);
      } else if (_hasAny(n, ['drame', 'biopic', 'historique', 'médiévale', 'medievale', 'genie', 'scientifique'])) {
        put('drama', c);
      } else if (_hasAny(n, ['documentaire', 'sport', 'spectacle'])) {
        put('docs', c);
      } else {
        put('other', c);
      }
    }

    const specs = [
      ('featured', 'Featured & Quality', 'star', true),
      ('oscars', 'Oscars Collections', 'trophy', true),
      ('regions', 'By Country & Language', 'public', true),
      ('kids', 'Kids, Anime & Teen', 'child', false),
      ('action', 'Action & Adventure', 'bolt', false),
      ('thriller', 'Thriller, Crime & Mystery', 'security', false),
      ('comedy', 'Comedy & Romance', 'favorite', false),
      ('scifi', 'Sci-Fi, Fantasy & Horror', 'rocket', false),
      ('drama', 'Drama & History', 'theater', false),
      ('docs', 'Docs, Sports & Shows', 'sports', false),
      ('other', 'Other Categories', 'folder', false),
    ];

    return _buildGroups(specs, buckets);
  }

  static List<CategoryGroup> organizeSeries(List<MediaCategory> categories) {
    final buckets = <String, List<MediaCategory>>{};
    void put(String key, MediaCategory cat) {
      buckets.putIfAbsent(key, () => []).add(cat);
    }

    for (final c in categories) {
      final n = c.name.toLowerCase();
      if (_hasAny(n, ['ramadan', 'رمضان'])) {
        put('ramadan', c);
      } else if (_hasAny(n, ['nouveaut', 'suite de saison', '4k', 'populaire', 'top sélec', 'top selec', 'classique'])) {
        put('featured', c);
      } else if (_hasAny(n, ['turque', 'arabe', 'séries fran', 'series fran', 'coréen', 'coreen', 'japonaise', 'asiatique'])) {
        put('regions', c);
      } else if (_hasAny(n, ['manga', 'animation', 'enfant', 'jeunesse'])) {
        put('kids', c);
      } else if (_hasAny(n, ['action', 'aventure', 'super-h', 'guerre', 'western'])) {
        put('action', c);
      } else if (_hasAny(n, ['thriller', 'crime', 'policier', 'mafia', 'braquage', 'espionnage', 'juridique', 'prison', 'tueur'])) {
        put('thriller', c);
      } else if (_hasAny(n, ['comédie', 'comedie', 'romance', 'soap', 'musical'])) {
        put('comedy', c);
      } else if (_hasAny(n, ['science fiction', 'fantastique', 'horreur'])) {
        put('scifi', c);
      } else if (_hasAny(n, ['drame', 'historique', 'biopic', 'médiévale', 'medievale', 'médicale', 'medicale'])) {
        put('drama', c);
      } else if (_hasAny(n, ['documentaire', 'émission', 'emission', 'sport'])) {
        put('docs', c);
      } else {
        put('other', c);
      }
    }

    const specs = [
      ('featured', 'Featured & New', 'star', true),
      ('ramadan', 'Ramadan Collections', 'moon', true),
      ('regions', 'By Country & Language', 'public', true),
      ('kids', 'Anime, Kids & Teen', 'child', false),
      ('action', 'Action & Adventure', 'bolt', false),
      ('thriller', 'Thriller, Crime & Mystery', 'security', false),
      ('comedy', 'Comedy & Romance', 'favorite', false),
      ('scifi', 'Sci-Fi, Fantasy & Horror', 'rocket', false),
      ('drama', 'Drama, Medical & History', 'theater', false),
      ('docs', 'Docs, TV Shows & Sports', 'sports', false),
      ('other', 'Other Categories', 'folder', false),
    ];

    return _buildGroups(specs, buckets);
  }

  static List<CategoryGroup> _buildGroups(
    List<(String, String, String, bool)> specs,
    Map<String, List<MediaCategory>> buckets,
  ) {
    final result = <CategoryGroup>[];
    for (final (id, label, iconKey, pinned) in specs) {
      final list = buckets[id];
      if (list != null && list.isNotEmpty) {
        result.add(CategoryGroup(
          id: id,
          label: label,
          categories: list,
          iconKey: iconKey,
          isPinned: pinned,
        ));
      }
    }
    return result;
  }

  static bool _hasAny(String text, List<String> needles) {
    for (final needle in needles) {
      if (text.contains(needle)) return true;
    }
    return false;
  }
}
