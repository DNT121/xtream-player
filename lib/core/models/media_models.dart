enum MediaType { live, vod, series }

enum DownloadStatus { queued, downloading, paused, completed, failed, cancelled }

enum SortOption { addedDesc, ratingDesc, nameAsc, yearDesc }

class MediaCategory {
  const MediaCategory({
    required this.id,
    required this.name,
    required this.type,
    this.parentId,
    this.itemCount = 0,
  });

  final String id;
  final String name;
  final MediaType type;
  final String? parentId;
  final int itemCount;
}

/// A logical collapsible folder in the sidebar (maps multiple raw server categories).
class CategoryGroup {
  const CategoryGroup({
    required this.id,
    required this.label,
    required this.categories,
    this.iconKey = 'folder',
    this.isPinned = false,
  });

  final String id;
  final String label;
  final List<MediaCategory> categories;
  final String iconKey;
  final bool isPinned;

  int get totalCount => categories.fold(0, (sum, c) => sum + c.itemCount);
}

class LiveChannel {
  const LiveChannel({
    required this.streamId,
    required this.rawName,
    required this.cleanName,
    required this.categoryId,
    this.num = 0,
    this.iconUrl,
    this.epgChannelId,
    this.tvArchive = false,
    this.tvArchiveDurationDays = 0,
    this.qualityBadge,
    this.countryCode,
    this.isDivider = false,
    this.tags = const [],
    this.addedTs = 0,
  });

  final int streamId;
  final String rawName;
  final String cleanName;
  final String categoryId;
  final int num;
  final String? iconUrl;
  final String? epgChannelId;
  final bool tvArchive;
  final int tvArchiveDurationDays;
  final String? qualityBadge; // 4K, FHD, HD, SD
  final String? countryCode; // FR, DZ, AR, US, etc.
  final bool isDivider;
  final List<String> tags;
  final int addedTs;

  String get id => 'live_$streamId';
}

class VodItem {
  const VodItem({
    required this.streamId,
    required this.rawName,
    required this.cleanName,
    required this.groupKey,
    required this.categoryId,
    required this.containerExtension,
    this.posterUrl,
    this.rating = 0,
    this.year,
    this.tmdbId,
    this.addedTs = 0,
    this.qualityBadge,
    this.languageTag,
    this.isHevc = false,
    this.is3d = false,
    this.countryCode,
    this.extraTags = const [],
  });

  final int streamId;
  final String rawName;
  final String cleanName;
  final String groupKey;
  final String categoryId;
  final String containerExtension;
  final String? posterUrl;
  final double rating;
  final int? year;
  final String? tmdbId;
  final int addedTs;
  final String? qualityBadge; // 4K+, 4K, FHD, HD, SD
  final String? languageTag; // MULTI, VF, VOSTFR
  final bool isHevc;
  final bool is3d;
  final String? countryCode;
  final List<String> extraTags;

  String get versionLabel {
    final parts = <String>[
      if (qualityBadge != null && qualityBadge!.isNotEmpty) qualityBadge!,
      if (is3d) '3D',
      if (languageTag != null && languageTag!.isNotEmpty) languageTag!,
      if (isHevc) 'HEVC',
      if (countryCode != null && countryCode!.isNotEmpty) countryCode!,
      containerExtension.toUpperCase(),
    ];
    return parts.isEmpty ? containerExtension.toUpperCase() : parts.join(' • ');
  }

  int get qualityRank {
    switch (qualityBadge) {
      case '4K+':
        return 6;
      case '4K':
      case 'UHD':
        return 5;
      case 'FHD':
        return 4;
      case 'HD':
        return 3;
      case 'SD':
        return 1;
      default:
        return 2;
    }
  }
}

/// One visual movie card representing 1..N duplicate quality/language versions.
class VodGroup {
  const VodGroup({
    required this.groupKey,
    required this.primary,
    required this.versions,
  });

  final String groupKey;
  final VodItem primary;
  final List<VodItem> versions;

  bool get hasMultipleVersions => versions.length > 1;

  List<String> get distinctQualities {
    final set = <String>{};
    for (final v in versions) {
      if (v.qualityBadge != null && v.qualityBadge!.isNotEmpty) {
        set.add(v.qualityBadge!);
      } else if (v.is3d) {
        set.add('3D');
      }
    }
    return set.toList();
  }

  List<String> get distinctLanguages {
    final set = <String>{};
    for (final v in versions) {
      if (v.languageTag != null && v.languageTag!.isNotEmpty) {
        set.add(v.languageTag!);
      }
    }
    return set.toList();
  }
}

class VodDetail {
  const VodDetail({
    required this.streamId,
    this.plot,
    this.cast,
    this.director,
    this.genre,
    this.releaseDate,
    this.duration,
    this.durationSecs = 0,
    this.rating = 0,
    this.backdropUrl,
    this.trailer,
    this.containerExtension,
  });

  final int streamId;
  final String? plot;
  final String? cast;
  final String? director;
  final String? genre;
  final String? releaseDate;
  final String? duration;
  final int durationSecs;
  final double rating;
  final String? backdropUrl;
  final String? trailer;
  final String? containerExtension;
}

class SeriesItem {
  const SeriesItem({
    required this.seriesId,
    required this.rawName,
    required this.cleanName,
    required this.groupKey,
    required this.categoryId,
    this.coverUrl,
    this.plot,
    this.cast,
    this.director,
    this.genre,
    this.releaseDate,
    this.year,
    this.rating = 0,
    this.tmdbId,
    this.lastModifiedTs = 0,
    this.qualityBadge,
    this.languageTag,
    this.isHevc = false,
    this.isFinished = false,
    this.countryCode,
    this.extraTags = const [],
  });

  final int seriesId;
  final String rawName;
  final String cleanName;
  final String groupKey;
  final String categoryId;
  final String? coverUrl;
  final String? plot;
  final String? cast;
  final String? director;
  final String? genre;
  final String? releaseDate;
  final int? year;
  final double rating;
  final String? tmdbId;
  final int lastModifiedTs;
  final String? qualityBadge;
  final String? languageTag;
  final bool isHevc;
  final bool isFinished;
  final String? countryCode;
  final List<String> extraTags;

  String get versionLabel {
    final parts = <String>[
      if (qualityBadge != null && qualityBadge!.isNotEmpty) qualityBadge!,
      if (languageTag != null && languageTag!.isNotEmpty) languageTag!,
      if (isHevc) 'HEVC',
      if (countryCode != null && countryCode!.isNotEmpty) countryCode!,
      if (isFinished) 'FIN',
    ];
    return parts.isEmpty ? 'Standard' : parts.join(' • ');
  }

  int get qualityRank {
    switch (qualityBadge) {
      case '4K+':
        return 6;
      case '4K':
      case 'UHD':
        return 5;
      case 'FHD':
        return 4;
      case 'HD':
        return 3;
      case 'SD':
        return 1;
      default:
        return 2;
    }
  }
}

class SeriesGroup {
  const SeriesGroup({
    required this.groupKey,
    required this.primary,
    required this.versions,
  });

  final String groupKey;
  final SeriesItem primary;
  final List<SeriesItem> versions;

  bool get hasMultipleVersions => versions.length > 1;
  bool get isFinished => versions.any((v) => v.isFinished);

  List<String> get distinctQualities {
    final set = <String>{};
    for (final v in versions) {
      if (v.qualityBadge != null && v.qualityBadge!.isNotEmpty) {
        set.add(v.qualityBadge!);
      }
    }
    return set.toList();
  }
}

class EpisodeItem {
  const EpisodeItem({
    required this.id,
    required this.episodeNum,
    required this.seasonNum,
    required this.title,
    required this.containerExtension,
    this.plot,
    this.duration,
    this.durationSecs = 0,
    this.coverUrl,
    this.rating = 0,
  });

  final String id;
  final int episodeNum;
  final int seasonNum;
  final String title;
  final String containerExtension;
  final String? plot;
  final String? duration;
  final int durationSecs;
  final String? coverUrl;
  final double rating;
}

class SeriesSeason {
  const SeriesSeason({
    required this.seasonNumber,
    required this.name,
    required this.episodes,
    this.coverUrl,
  });

  final int seasonNumber;
  final String name;
  final List<EpisodeItem> episodes;
  final String? coverUrl;
}

class SeriesDetail {
  const SeriesDetail({
    required this.seriesId,
    required this.seasons,
    this.plot,
    this.cast,
    this.director,
    this.genre,
    this.releaseDate,
    this.rating = 0,
    this.backdropUrl,
  });

  final int seriesId;
  final List<SeriesSeason> seasons;
  final String? plot;
  final String? cast;
  final String? director;
  final String? genre;
  final String? releaseDate;
  final double rating;
  final String? backdropUrl;
}

class EpgEntry {
  const EpgEntry({
    required this.channelId,
    required this.title,
    required this.start,
    required this.end,
    this.description,
    this.hasArchive = false,
  });

  final String channelId;
  final String title;
  final DateTime start;
  final DateTime end;
  final String? description;
  final bool hasArchive;

  double get progress {
    final now = DateTime.now();
    final total = end.difference(start).inSeconds;
    if (total <= 0) return 0;
    final elapsed = now.difference(start).inSeconds;
    return (elapsed / total).clamp(0.0, 1.0);
  }

  bool get isLiveNow {
    final now = DateTime.now();
    return !now.isBefore(start) && now.isBefore(end);
  }

  bool get isPast => end.isBefore(DateTime.now());
}

class FavoriteEntry {
  const FavoriteEntry({
    required this.key,
    required this.type,
    required this.itemId,
    required this.title,
    required this.addedAt,
    this.posterUrl,
    this.subtitle,
  });

  final String key; // live_123 / vod_group_... / series_group_...
  final MediaType type;
  final String itemId;
  final String title;
  final String? posterUrl;
  final String? subtitle;
  final DateTime addedAt;
}

class HistoryEntry {
  const HistoryEntry({
    required this.key,
    required this.type,
    required this.itemId,
    required this.title,
    required this.streamUrl,
    required this.watchedAt,
    this.posterUrl,
    this.subtitle,
    this.positionSeconds = 0,
    this.durationSeconds = 0,
    this.containerExtension,
    this.seriesId,
    this.seasonNum,
    this.episodeNum,
  });

  final String key;
  final MediaType type;
  final String itemId;
  final String title;
  final String streamUrl;
  final String? posterUrl;
  final String? subtitle;
  final DateTime watchedAt;
  final int positionSeconds;
  final int durationSeconds;
  final String? containerExtension;
  final int? seriesId;
  final int? seasonNum;
  final int? episodeNum;

  double get progress => durationSeconds > 0
      ? (positionSeconds / durationSeconds).clamp(0.0, 1.0)
      : 0.0;

  bool get isResumable =>
      type != MediaType.live &&
      positionSeconds > 15 &&
      (durationSeconds <= 0 || progress < 0.94);
}

class DownloadTask {
  DownloadTask({
    required this.id,
    required this.url,
    required this.filePath,
    required this.title,
    required this.type,
    required this.status,
    required this.createdAt,
    this.subtitle,
    this.posterUrl,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.bytesPerSecond = 0,
    this.errorMessage,
  });

  final String id;
  final String url;
  final String filePath;
  final String title;
  final MediaType type;
  final String? subtitle;
  final String? posterUrl;
  final DateTime createdAt;

  DownloadStatus status;
  int receivedBytes;
  int totalBytes;
  double bytesPerSecond;
  String? errorMessage;

  double get progress =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;

  int? get etaSeconds {
    if (bytesPerSecond <= 1 || totalBytes <= receivedBytes) return null;
    return ((totalBytes - receivedBytes) / bytesPerSecond).round();
  }
}

class CatalogSyncProgress {
  const CatalogSyncProgress({
    required this.stage,
    required this.progress,
    this.isSyncing = true,
    this.error,
  });

  final String stage;
  final double progress;
  final bool isSyncing;
  final String? error;

  static const idle = CatalogSyncProgress(
    stage: 'Ready',
    progress: 1.0,
    isSyncing: false,
  );
}
