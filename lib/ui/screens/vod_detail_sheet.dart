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

Future<void> showVodDetailDialog(BuildContext context, VodGroup initialGroup) {
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(28),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880, maxHeight: 620),
        child: _VodDetailBody(initialGroup: initialGroup),
      ),
    ),
  );
}

class _VodDetailBody extends StatefulWidget {
  const _VodDetailBody({required this.initialGroup});

  final VodGroup initialGroup;

  @override
  State<_VodDetailBody> createState() => _VodDetailBodyState();
}

class _VodDetailBodyState extends State<_VodDetailBody> {
  late VodGroup _group;
  late VodItem _selected;
  VodDetail? _detail;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _group = widget.initialGroup;
    _selected = _group.primary;
    _loadAllVersionsAndInfo();
  }

  Future<void> _loadAllVersionsAndInfo() async {
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;

    // Load ALL matching quality/language versions across the whole server
    if (state.deduplicateVersions) {
      final full = await state.db.getVodGroupByKey(account.id, _group.groupKey);
      if (full != null && mounted) {
        setState(() {
          _group = full;
          _selected = full.primary;
        });
      }
    }

    final detail = await state.api.fetchVodDetail(account, _selected.streamId);
    if (mounted) {
      setState(() {
        _detail = detail;
        _loading = false;
      });
    }
  }

  Future<void> _watch() async {
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;
    final ok = await confirmPlaybackWithConnectionGuard(context, state);
    if (!ok || !mounted) return;

    final hist = state.getHistoryForKey('vod_${_selected.streamId}');
    final url = account.vodStreamUrl(
      _selected.streamId,
      _detail?.containerExtension ?? _selected.containerExtension,
    );
    Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          item: PlaybackQueueItem(
            title: _selected.cleanName,
            subtitle: _selected.versionLabel,
            url: url,
            historyKey: 'vod_${_selected.streamId}',
            itemId: _selected.streamId.toString(),
            type: MediaType.vod,
            posterUrl: _selected.posterUrl,
            containerExtension: _selected.containerExtension,
            tmdbId: _selected.tmdbId,
            year: _selected.year,
            resumeFromSeconds: hist?.isResumable == true ? hist!.positionSeconds : 0,
          ),
        ),
      ),
    );
  }

  Future<void> _download() async {
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;
    final ok = await confirmDownloadWithConnectionGuard(context, state);
    if (!ok || !mounted) return;

    final choice = await showDownloadSubtitlePicker(
      context,
      title: _selected.cleanName,
      tmdbId: _selected.tmdbId,
      year: _selected.year,
      isSeries: false,
      qualityHint: _selected.qualityBadge,
      isHevc: _selected.isHevc,
    );
    if (!choice.proceedWithVideo || !mounted) return;

    final ext = _detail?.containerExtension ?? _selected.containerExtension;
    final url = account.vodStreamUrl(_selected.streamId, ext);
    final label = _selected.year != null
        ? '${_selected.cleanName} (${_selected.year})'
        : _selected.cleanName;
    final fileLabel = _selected.qualityBadge != null
        ? '$label [${_selected.qualityBadge}]'
        : label;

    final task = await state.downloads.enqueue(
      url: url,
      title: fileLabel,
      extension: ext,
      type: MediaType.vod,
      subfolder: 'Movies',
      subtitle: _selected.versionLabel,
      posterUrl: _selected.posterUrl,
    );

    String subNote = '';
    if (choice.subtitle != null) {
      try {
        await SubtitleService().downloadNextToVideo(
          choice.subtitle!,
          task.filePath,
        );
        subNote = ' + ${choice.subtitle!.displayLanguage} subtitle';
      } catch (e) {
        subNote = ' (subtitle failed: $e)';
      }
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Queued download: $fileLabel.$ext$subNote')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<AppState>();
    final favKey = 'fav_${_group.groupKey}';
    final isFav = state.isFavorite(favKey);
    final isRtl = Formatters.hasArabic(_selected.cleanName);

    final rating = (_detail?.rating ?? 0) > 0 ? _detail!.rating : _selected.rating;

    return Scaffold(
      body: Column(
        children: [
          // Header backdrop
          SizedBox(
            height: 220,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if ((_detail?.backdropUrl ?? _selected.posterUrl) != null)
                  CachedNetworkImage(
                    imageUrl: _detail?.backdropUrl ?? _selected.posterUrl!,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => Container(color: Colors.black26),
                  ),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.3),
                        theme.colorScheme.surface,
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: IconButton.filledTonal(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 14,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 96,
                          height: 144,
                          child: _selected.posterUrl != null
                              ? CachedNetworkImage(
                                  imageUrl: _selected.posterUrl!,
                                  fit: BoxFit.cover,
                                )
                              : Container(
                                  color: Colors.black38,
                                  child: const Icon(Icons.movie_outlined),
                                ),
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _selected.cleanName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textDirection:
                                  isRtl ? TextDirection.rtl : TextDirection.ltr,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (_selected.year != null)
                                  Text('${_selected.year}',
                                      style: theme.textTheme.bodySmall),
                                if (rating > 0)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.star_rounded,
                                          size: 16, color: Colors.amber),
                                      const SizedBox(width: 2),
                                      Text(rating.toStringAsFixed(1),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700)),
                                    ],
                                  ),
                                if (_detail?.duration != null)
                                  Text(_detail!.duration!,
                                      style: theme.textTheme.bodySmall),
                                if (_detail?.genre != null)
                                  Text(
                                    _detail!.genre!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.secondary,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Scrollable content
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Action Buttons
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _watch,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Watch Now'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _download,
                        icon: const Icon(Icons.download_rounded),
                        label: Text(
                          'Download (${_selected.containerExtension.toUpperCase()})',
                        ),
                      ),
                      IconButton.outlined(
                        tooltip: isFav ? 'Remove favorite' : 'Add favorite',
                        onPressed: () => state.toggleFavorite(
                          key: favKey,
                          type: MediaType.vod,
                          itemId: _group.groupKey,
                          title: _selected.cleanName,
                          posterUrl: _selected.posterUrl,
                          subtitle: _selected.year?.toString(),
                        ),
                        icon: Icon(
                          isFav
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: isFav ? Colors.redAccent : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  // Version Picker (for grouped SD/HD/FHD/4K/VOSTFR duplicates!)
                  Text(
                    _group.versions.length > 1
                        ? 'Available Versions (${_group.versions.length})'
                        : 'Format',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final v in _group.versions)
                        ChoiceChip(
                          label: Text(v.versionLabel),
                          selected: v.streamId == _selected.streamId,
                          onSelected: (_) async {
                            setState(() {
                              _selected = v;
                              _loading = true;
                            });
                            final d = await state.api
                                .fetchVodDetail(state.activeAccount!, v.streamId);
                            if (mounted) {
                              setState(() {
                                _detail = d;
                                _loading = false;
                              });
                            }
                          },
                        ),
                    ],
                  ),
                  if (_selected.extraTags.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final t in _selected.extraTags)
                          Chip(
                            label: Text(t, style: const TextStyle(fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 18),
                  if (_loading)
                    const LinearProgressIndicator()
                  else ...[
                    if (_detail?.plot != null) ...[
                      Text(
                        'Synopsis',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _detail!.plot!,
                        style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_detail?.director != null)
                      _MetaLine(label: 'Director', value: _detail!.director!),
                    if (_detail?.cast != null)
                      _MetaLine(label: 'Cast', value: _detail!.cast!),
                    if (_selected.tmdbId != null)
                      _MetaLine(label: 'TMDB ID', value: _selected.tmdbId!),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }
}
