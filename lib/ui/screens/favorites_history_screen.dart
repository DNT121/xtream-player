import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/media_models.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../widgets/connection_guard_dialog.dart';
import '../widgets/poster_card.dart';
import 'player_screen.dart';
import 'series_detail_screen.dart';
import 'vod_detail_sheet.dart';

class FavoritesHistoryScreen extends StatelessWidget {
  const FavoritesHistoryScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return DefaultTabController(
      length: 2,
      initialIndex: initialTab,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            color: Theme.of(context).colorScheme.surface,
            child: Row(
              children: [
                const Expanded(
                  child: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      Tab(
                        icon: Icon(Icons.favorite_rounded, size: 18),
                        text: 'Favorites',
                      ),
                      Tab(
                        icon: Icon(Icons.history_rounded, size: 18),
                        text: 'Watch History',
                      ),
                    ],
                  ),
                ),
                if (state.history.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => state.clearWatchHistory(),
                    icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                    label: const Text('Clear History'),
                  ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: TabBarView(
              children: [
                _FavoritesTab(state: state),
                _HistoryTab(state: state),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FavoritesTab extends StatelessWidget {
  const _FavoritesTab({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final favs = state.favorites;
    if (favs.isEmpty) {
      return const Center(
        child: Text('No favorites yet. Tap the heart icon on any item.'),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(20),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 185,
        mainAxisSpacing: 16,
        crossAxisSpacing: 14,
        childAspectRatio: 0.62,
      ),
      itemCount: favs.length,
      itemBuilder: (_, idx) {
        final f = favs[idx];
        return PosterCard(
          title: f.title,
          posterUrl: f.posterUrl,
          subtitle: f.type.name.toUpperCase(),
          isFavorite: true,
          onToggleFavorite: () => state.toggleFavorite(
            key: f.key,
            type: f.type,
            itemId: f.itemId,
            title: f.title,
          ),
          onTap: () async {
            final account = state.activeAccount;
            if (account == null) return;
            if (f.type == MediaType.live) {
              final streamId = int.tryParse(f.itemId);
              if (streamId == null) return;
              final ok = await confirmPlaybackWithConnectionGuard(context, state);
              if (!ok || !context.mounted) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PlayerScreen(
                    item: PlaybackQueueItem(
                      title: f.title,
                      subtitle: 'Live TV',
                      url: account.liveStreamUrl(streamId),
                      historyKey: 'live_$streamId',
                      itemId: f.itemId,
                      type: MediaType.live,
                      posterUrl: f.posterUrl,
                    ),
                  ),
                ),
              );
            } else if (f.type == MediaType.vod) {
              final grp = await state.db.getVodGroupByKey(account.id, f.itemId);
              if (grp != null && context.mounted) {
                await showVodDetailDialog(context, grp);
              }
            } else {
              final grp = await state.db.getSeriesGroupByKey(account.id, f.itemId);
              if (grp != null && context.mounted) {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SeriesDetailScreen(initialGroup: grp),
                  ),
                );
              }
            }
          },
        );
      },
    );
  }
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final history = state.history;
    if (history.isEmpty) {
      return const Center(child: Text('Your watch history is empty.'));
    }

    return ListView.separated(
      padding: const EdgeInsets.all(20),
      itemCount: history.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final h = history[idx];
        return Card(
          child: ListTile(
            leading: Icon(
              switch (h.type) {
                MediaType.live => Icons.live_tv_rounded,
                MediaType.vod => Icons.movie_outlined,
                MediaType.series => Icons.video_library_outlined,
              },
            ),
            title: Text(
              h.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    h.type.name.toUpperCase(),
                    Formatters.date(h.watchedAt),
                    if (h.isResumable)
                      'Paused at ${Formatters.duration(Duration(seconds: h.positionSeconds))}',
                  ].join(' • '),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                if (h.progress > 0) ...[
                  const SizedBox(height: 4),
                  LinearProgressIndicator(value: h.progress, minHeight: 3),
                ],
              ],
            ),
            trailing: FilledButton.tonalIcon(
              onPressed: () async {
                final ok = await confirmPlaybackWithConnectionGuard(context, state);
                if (!ok || !context.mounted) return;
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PlayerScreen(
                      item: PlaybackQueueItem(
                        title: h.title,
                        subtitle: h.subtitle,
                        url: h.streamUrl,
                        historyKey: h.key,
                        itemId: h.itemId,
                        type: h.type,
                        posterUrl: h.posterUrl,
                        containerExtension: h.containerExtension,
                        seriesId: h.seriesId,
                        seasonNum: h.seasonNum,
                        episodeNum: h.episodeNum,
                        resumeFromSeconds: h.isResumable ? h.positionSeconds : 0,
                      ),
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: Text(h.isResumable ? 'Resume' : 'Watch'),
            ),
          ),
        );
      },
    );
  }
}
