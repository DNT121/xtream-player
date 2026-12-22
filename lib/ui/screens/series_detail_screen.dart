import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/media_models.dart';
import '../../core/services/subtitle_service.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../widgets/connection_guard_dialog.dart';
import '../widgets/subtitle_picker_dialog.dart';
import 'player_screen.dart';

class SeriesDetailScreen extends StatefulWidget {
  const SeriesDetailScreen({super.key, required this.initialGroup});

  final SeriesGroup initialGroup;

  @override
  State<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends State<SeriesDetailScreen> {
  late SeriesGroup _group;
  late SeriesItem _selected;
  SeriesDetail? _detail;
  int _selectedSeasonIdx = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _group = widget.initialGroup;
    _selected = _group.primary;
    _loadData();
  }

  Future<void> _loadData() async {
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;

    if (state.deduplicateVersions) {
      final full =
          await state.db.getSeriesGroupByKey(account.id, _group.groupKey);
      if (full != null && mounted) {
        setState(() {
          _group = full;
          _selected = full.primary;
        });
      }
    }

    final detail =
        await state.api.fetchSeriesDetail(account, _selected.seriesId);
    if (mounted) {
      setState(() {
        _detail = detail;
        _selectedSeasonIdx = 0;
        _loading = false;
      });
    }
  }

  Future<void> _switchVersion(SeriesItem version) async {
    final state = context.read<AppState>();
    setState(() {
      _selected = version;
      _loading = true;
    });
    final detail =
        await state.api.fetchSeriesDetail(state.activeAccount!, version.seriesId);
    if (mounted) {
      setState(() {
        _detail = detail;
        _selectedSeasonIdx = 0;
        _loading = false;
      });
    }
  }

  List<PlaybackQueueItem> _buildQueueForSeason(SeriesSeason season) {
    final state = context.read<AppState>();
    final account = state.activeAccount!;
    return [
      for (final ep in season.episodes)
        PlaybackQueueItem(
          title: '${_selected.cleanName} — S${ep.seasonNum.toString().padLeft(2, "0")}E${ep.episodeNum.toString().padLeft(2, "0")}',
          subtitle: ep.title,
          url: account.seriesEpisodeUrl(ep.id, ep.containerExtension),
          historyKey: 'ep_${ep.id}',
          itemId: ep.id,
          type: MediaType.series,
          posterUrl: ep.coverUrl ?? _selected.coverUrl,
          containerExtension: ep.containerExtension,
          seriesId: _selected.seriesId,
          seasonNum: ep.seasonNum,
          episodeNum: ep.episodeNum,
          tmdbId: _selected.tmdbId,
          year: _selected.year,
          resumeFromSeconds:
              state.getHistoryForKey('ep_${ep.id}')?.positionSeconds ?? 0,
        ),
    ];
  }

  Future<void> _playEpisode(SeriesSeason season, int epIdx) async {
    final state = context.read<AppState>();
    final ok = await confirmPlaybackWithConnectionGuard(context, state);
    if (!ok || !mounted) return;

    final queue = _buildQueueForSeason(season);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          item: queue[epIdx],
          playlist: queue,
          initialIndex: epIdx,
        ),
      ),
    );
  }

  Future<void> _downloadEpisode(EpisodeItem ep) async {
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;
    final ok = await confirmDownloadWithConnectionGuard(context, state);
    if (!ok || !mounted) return;

    final code =
        'S${ep.seasonNum.toString().padLeft(2, "0")}E${ep.episodeNum.toString().padLeft(2, "0")}';
    final choice = await showDownloadSubtitlePicker(
      context,
      title: '${_selected.cleanName} — $code',
      tmdbId: _selected.tmdbId,
      year: _selected.year,
      isSeries: true,
      season: ep.seasonNum,
      episode: ep.episodeNum,
      qualityHint: _selected.qualityBadge,
      isHevc: _selected.isHevc,
    );
    if (!choice.proceedWithVideo || !mounted) return;

    final url = account.seriesEpisodeUrl(ep.id, ep.containerExtension);
    final task = await state.downloads.enqueue(
      url: url,
      title: '${_selected.cleanName} - $code',
      extension: ep.containerExtension,
      type: MediaType.series,
      subfolder: 'Series/${_selected.cleanName}/Season ${ep.seasonNum}',
      subtitle: ep.title,
      posterUrl: ep.coverUrl ?? _selected.coverUrl,
    );

    String subNote = '';
    if (choice.subtitle != null) {
      try {
        await SubtitleService().downloadNextToVideo(
          choice.subtitle!,
          task.filePath,
          season: ep.seasonNum,
          episode: ep.episodeNum,
        );
        subNote = ' + ${choice.subtitle!.displayLanguage} subtitle';
      } catch (e) {
        subNote = ' (subtitle failed: $e)';
      }
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Queued: ${_selected.cleanName} $code$subNote')),
      );
    }
  }

  Future<void> _downloadSeason(SeriesSeason season) async {
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;
    final ok = await confirmDownloadWithConnectionGuard(context, state);
    if (!ok || !mounted) return;

    for (final ep in season.episodes) {
      final url = account.seriesEpisodeUrl(ep.id, ep.containerExtension);
      final code =
          'S${ep.seasonNum.toString().padLeft(2, "0")}E${ep.episodeNum.toString().padLeft(2, "0")}';
      await state.downloads.enqueue(
        url: url,
        title: '${_selected.cleanName} - $code',
        extension: ep.containerExtension,
        type: MediaType.series,
        subfolder: 'Series/${_selected.cleanName}/Season ${ep.seasonNum}',
        subtitle: ep.title,
        posterUrl: ep.coverUrl ?? _selected.coverUrl,
      );
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Queued ${season.episodes.length} episodes (${season.name})',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<AppState>();
    final favKey = 'fav_${_group.groupKey}';
    final isFav = state.isFavorite(favKey);
    final seasons = _detail?.seasons ?? const [];
    final activeSeason =
        seasons.isNotEmpty && _selectedSeasonIdx < seasons.length
            ? seasons[_selectedSeasonIdx]
            : null;
    final isRtl = Formatters.hasArabic(_selected.cleanName);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selected.cleanName,
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        ),
        actions: [
          IconButton(
            tooltip: isFav ? 'Remove favorite' : 'Add favorite',
            onPressed: () => state.toggleFavorite(
              key: favKey,
              type: MediaType.series,
              itemId: _group.groupKey,
              title: _selected.cleanName,
              posterUrl: _selected.coverUrl,
              subtitle: _selected.year?.toString(),
            ),
            icon: Icon(
              isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: isFav ? Colors.redAccent : null,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // Top hero info card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 110,
                    height: 162,
                    child: _selected.coverUrl != null
                        ? CachedNetworkImage(
                            imageUrl: _selected.coverUrl!,
                            fit: BoxFit.cover,
                          )
                        : Container(
                            color: Colors.black26,
                            child: const Icon(Icons.tv_rounded),
                          ),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (_selected.year != null)
                            Chip(
                              label: Text('${_selected.year}'),
                              visualDensity: VisualDensity.compact,
                            ),
                          if (_group.isFinished)
                            const Chip(
                              backgroundColor: Color(0xFF059669),
                              label: Text(
                                'COMPLETED (FIN)',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11,
                                ),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          if (_selected.rating > 0)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star_rounded,
                                    size: 16, color: Colors.amber),
                                const SizedBox(width: 3),
                                Text(_selected.rating.toStringAsFixed(1),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                              ],
                            ),
                        ],
                      ),
                      if ((_detail?.genre ?? _selected.genre) != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          _detail?.genre ?? _selected.genre!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.secondary,
                          ),
                        ),
                      ],
                      if ((_detail?.plot ?? _selected.plot) != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _detail?.plot ?? _selected.plot!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
                        ),
                      ],
                      if (_group.versions.length > 1) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final v in _group.versions)
                              ChoiceChip(
                                label: Text(v.versionLabel),
                                selected: v.seriesId == _selected.seriesId,
                                onSelected: (_) => _switchVersion(v),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Seasons selector bar + Episodes list
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (seasons.isEmpty)
            const Expanded(
              child: Center(child: Text('No episodes returned by server.')),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < seasons.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(
                                  '${seasons[i].name} (${seasons[i].episodes.length})',
                                ),
                                selected: i == _selectedSeasonIdx,
                                onSelected: (_) =>
                                    setState(() => _selectedSeasonIdx = i),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (activeSeason != null && activeSeason.episodes.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () => _downloadSeason(activeSeason),
                      icon: const Icon(Icons.download_for_offline_outlined, size: 18),
                      label: const Text('Download Season'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
                itemCount: activeSeason?.episodes.length ?? 0,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, idx) {
                  final ep = activeSeason!.episodes[idx];
                  final hist = state.getHistoryForKey('ep_${ep.id}');
                  return Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 92,
                          height: 56,
                          child: ep.coverUrl != null
                              ? CachedNetworkImage(
                                  imageUrl: ep.coverUrl!,
                                  fit: BoxFit.cover,
                                  errorWidget: (_, _, _) => Container(
                                    color: Colors.black26,
                                    child: const Icon(Icons.play_arrow_rounded),
                                  ),
                                )
                              : Container(
                                  color: Colors.black26,
                                  child: Center(
                                    child: Text(
                                      'E${ep.episodeNum}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      title: Text(
                        '${ep.episodeNum}. ${ep.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (ep.plot != null)
                            Text(
                              ep.plot!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          Text(
                            [
                              if (ep.duration != null) ep.duration!,
                              ep.containerExtension.toUpperCase(),
                              if (hist?.isResumable == true)
                                'Resume ${Formatters.duration(Duration(seconds: hist!.positionSeconds))}',
                            ].join(' • '),
                            style: theme.textTheme.labelSmall,
                          ),
                          if (hist != null && hist.progress > 0) ...[
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value: hist.progress,
                              minHeight: 3,
                            ),
                          ],
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Download episode',
                            onPressed: () => _downloadEpisode(ep),
                            icon: const Icon(Icons.download_rounded),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () => _playEpisode(activeSeason, idx),
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: const Text('Play'),
                          ),
                        ],
                      ),
                      onTap: () => _playEpisode(activeSeason, idx),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}
