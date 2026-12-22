import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/media_models.dart';
import '../../core/state/app_state.dart';
import '../widgets/channel_tile.dart';
import '../widgets/connection_guard_dialog.dart';
import '../widgets/poster_card.dart';
import 'player_screen.dart';
import 'series_detail_screen.dart';
import 'vod_detail_sheet.dart';

enum _SearchScope { all, live, vod, series }

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  _SearchScope _scope = _SearchScope.all;
  bool _searching = false;
  String? _error;
  int _searchToken = 0;

  List<LiveChannel> _live = [];
  List<VodGroup> _vod = [];
  List<SeriesGroup> _series = [];

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() {}); // refresh clear button immediately
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () {
      _runSearch(value);
    });
  }

  Future<void> _runSearch(String q) async {
    final query = q.trim();
    if (query.length < 2) {
      setState(() {
        _live = [];
        _vod = [];
        _series = [];
        _error = null;
        _searching = false;
      });
      return;
    }
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;

    final token = ++_searchToken;
    setState(() {
      _searching = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        state.db.queryLiveChannels(
          accountId: account.id,
          search: query,
          hideDividers: true,
          limit: 60,
        ),
        state.db.queryVodGroups(
          accountId: account.id,
          search: query,
          deduplicate: state.deduplicateVersions,
          limit: 100,
        ),
        state.db.querySeriesGroups(
          accountId: account.id,
          search: query,
          deduplicate: state.deduplicateVersions,
          limit: 100,
        ),
      ]);

      if (mounted && token == _searchToken) {
        setState(() {
          _live = results[0] as List<LiveChannel>;
          _vod = results[1] as List<VodGroup>;
          _series = results[2] as List<SeriesGroup>;
          _searching = false;
        });
      }
    } catch (e) {
      if (mounted && token == _searchToken) {
        setState(() {
          _error = e.toString();
          _searching = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<AppState>();
    final showLive = _scope == _SearchScope.all || _scope == _SearchScope.live;
    final showVod = _scope == _SearchScope.all || _scope == _SearchScope.vod;
    final showSeries =
        _scope == _SearchScope.all || _scope == _SearchScope.series;

    final totalCount = _live.length + _vod.length + _series.length;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Global Search',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            autofocus: true,
            onChanged: _onChanged,
            onSubmitted: _runSearch,
            decoration: InputDecoration(
              hintText:
                  'Search titles, actors, years, genres across Live, Movies & Series...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _ctrl.text.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        _ctrl.clear();
                        _runSearch('');
                      },
                      icon: const Icon(Icons.clear_rounded),
                    )
                  : null,
            ),
          ),
          if (_ctrl.text.trim().length >= 2 && !_searching && _error == null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text('All ($totalCount)'),
                  selected: _scope == _SearchScope.all,
                  onSelected: (_) => setState(() => _scope = _SearchScope.all),
                ),
                ChoiceChip(
                  label: Text('Movies (${_vod.length})'),
                  selected: _scope == _SearchScope.vod,
                  onSelected: (_) => setState(() => _scope = _SearchScope.vod),
                ),
                ChoiceChip(
                  label: Text('Series (${_series.length})'),
                  selected: _scope == _SearchScope.series,
                  onSelected: (_) =>
                      setState(() => _scope = _SearchScope.series),
                ),
                ChoiceChip(
                  label: Text('Live TV (${_live.length})'),
                  selected: _scope == _SearchScope.live,
                  onSelected: (_) => setState(() => _scope = _SearchScope.live),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          if (_searching)
            const LinearProgressIndicator()
          else if (_error != null)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        color: Colors.redAccent, size: 42),
                    const SizedBox(height: 10),
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: () => _runSearch(_ctrl.text),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          else if (_ctrl.text.trim().length < 2)
            Expanded(
              child: Center(
                child: Text(
                  'Type at least 2 characters to search ~${(state.catalogCounts["live"] ?? 0) + (state.catalogCounts["vod"] ?? 0) + (state.catalogCounts["series"] ?? 0)} cached items instantly.\nSupports multi-word queries like "dune part" or "john wick 2023".',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.textTheme.bodySmall?.color
                        ?.withValues(alpha: 0.65),
                  ),
                ),
              ),
            )
          else if (totalCount == 0)
            const Expanded(child: Center(child: Text('No results found.')))
          else
            Expanded(
              child: ListView(
                children: [
                  if (showVod && _vod.isNotEmpty) ...[
                    Text(
                      'Movies (${_vod.length})',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 175,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.62,
                      ),
                      itemCount: _vod.length,
                      itemBuilder: (_, idx) {
                        final grp = _vod[idx];
                        final m = grp.primary;
                        return PosterCard(
                          title: m.cleanName,
                          posterUrl: m.posterUrl,
                          year: m.year,
                          rating: m.rating,
                          qualityBadge: m.qualityBadge,
                          versionCount: grp.versions.length,
                          onTap: () => showVodDetailDialog(context, grp),
                        );
                      },
                    ),
                    const SizedBox(height: 22),
                  ],
                  if (showSeries && _series.isNotEmpty) ...[
                    Text(
                      'Series (${_series.length})',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 175,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.62,
                      ),
                      itemCount: _series.length,
                      itemBuilder: (_, idx) {
                        final grp = _series[idx];
                        final s = grp.primary;
                        return PosterCard(
                          title: s.cleanName,
                          posterUrl: s.coverUrl,
                          year: s.year,
                          rating: s.rating,
                          qualityBadge: s.qualityBadge,
                          versionCount: grp.versions.length,
                          isFinished: grp.isFinished,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  SeriesDetailScreen(initialGroup: grp),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 22),
                  ],
                  if (showLive && _live.isNotEmpty) ...[
                    Text(
                      'Live TV (${_live.length})',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final ch in _live)
                      ChannelTile(
                        channel: ch,
                        isFavorite: state.isFavorite('fav_${ch.id}'),
                        onTap: () async {
                          final ok = await confirmPlaybackWithConnectionGuard(
                            context,
                            state,
                          );
                          if (!ok || !context.mounted) return;
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PlayerScreen(
                                item: PlaybackQueueItem(
                                  title: ch.cleanName,
                                  subtitle: 'Live TV',
                                  url: state.activeAccount!
                                      .liveStreamUrl(ch.streamId),
                                  historyKey: ch.id,
                                  itemId: ch.streamId.toString(),
                                  type: MediaType.live,
                                  posterUrl: ch.iconUrl,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
