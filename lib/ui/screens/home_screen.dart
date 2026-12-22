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

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<VodGroup> _recentMovies = [];
  List<SeriesGroup> _recentSeries = [];
  bool _loading = true;
  String? _lastKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    final key = '${state.activeAccount?.id}_${state.lastSyncedAt?.millisecondsSinceEpoch}';
    if (key != _lastKey) {
      _lastKey = key;
      _load();
    }
  }

  Future<void> _load() async {
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;
    setState(() => _loading = true);

    final movies = await state.db.queryVodGroups(
      accountId: account.id,
      sort: SortOption.addedDesc,
      deduplicate: state.deduplicateVersions,
      limit: 18,
    );
    final series = await state.db.querySeriesGroups(
      accountId: account.id,
      sort: SortOption.addedDesc,
      deduplicate: state.deduplicateVersions,
      limit: 18,
    );

    if (mounted) {
      setState(() {
        _recentMovies = movies;
        _recentSeries = series;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<AppState>();
    final counts = state.catalogCounts;
    final resumeList = state.history.where((h) => h.isResumable).take(12).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Greeting & quick stats
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.activeAccount?.name ?? 'Welcome Back',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      state.lastSyncedAt != null
                          ? 'Last synced: ${Formatters.date(state.lastSyncedAt)} at ${Formatters.timeHm(state.lastSyncedAt!)}'
                          : 'Ready to stream & download',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.textTheme.bodySmall?.color
                            ?.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: state.syncProgress.isSyncing
                    ? null
                    : () => state.syncCatalog(),
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: const Text('Sync Library'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          // Library Summary Cards
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _StatCard(
                icon: Icons.live_tv_rounded,
                label: 'Live Channels',
                value: Formatters.formatCount(counts['live'] ?? 0),
                color: const Color(0xFF5B8CFF),
                onTap: () => state.setSelectedNavIndex(1),
              ),
              _StatCard(
                icon: Icons.movie_outlined,
                label: 'VOD Movies',
                value: Formatters.formatCount(counts['vod'] ?? 0),
                color: const Color(0xFF2DD4BF),
                onTap: () => state.setSelectedNavIndex(2),
              ),
              _StatCard(
                icon: Icons.video_library_outlined,
                label: 'TV Series',
                value: Formatters.formatCount(counts['series'] ?? 0),
                color: const Color(0xFFF59E0B),
                onTap: () => state.setSelectedNavIndex(3),
              ),
              ListenableBuilder(
                listenable: state.downloads,
                builder: (_, _) => _StatCard(
                  icon: Icons.download_rounded,
                  label: 'Downloads',
                  value: '${state.downloads.tasks.length}',
                  color: const Color(0xFF10B981),
                  onTap: () => state.setSelectedNavIndex(6),
                ),
              ),
            ],
          ),
          if (resumeList.isNotEmpty) ...[
            const SizedBox(height: 28),
            Text(
              'Continue Watching',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 235,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: resumeList.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, idx) {
                  final h = resumeList[idx];
                  return SizedBox(
                    width: 138,
                    child: PosterCard(
                      title: h.title,
                      posterUrl: h.posterUrl,
                      progress: h.progress,
                      subtitle:
                          'Resume ${Formatters.duration(Duration(seconds: h.positionSeconds))}',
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
                                resumeFromSeconds: h.positionSeconds,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 28),
          _SectionHeader(
            title: 'Recently Added Movies',
            onSeeAll: () => state.setSelectedNavIndex(2),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const SizedBox(
              height: 220,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_recentMovies.isEmpty)
            const Text('No movies cached yet. Click Sync Library to load.')
          else
            SizedBox(
              height: 245,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _recentMovies.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, idx) {
                  final grp = _recentMovies[idx];
                  final m = grp.primary;
                  return SizedBox(
                    width: 142,
                    child: PosterCard(
                      title: m.cleanName,
                      posterUrl: m.posterUrl,
                      year: m.year,
                      rating: m.rating,
                      qualityBadge: m.qualityBadge,
                      versionCount: grp.versions.length,
                      onTap: () => showVodDetailDialog(context, grp),
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 28),
          _SectionHeader(
            title: 'Recently Updated Series',
            onSeeAll: () => state.setSelectedNavIndex(3),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const SizedBox(
              height: 220,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_recentSeries.isEmpty)
            const Text('No series cached yet. Click Sync Library to load.')
          else
            SizedBox(
              height: 245,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _recentSeries.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, idx) {
                  final grp = _recentSeries[idx];
                  final s = grp.primary;
                  return SizedBox(
                    width: 142,
                    child: PosterCard(
                      title: s.cleanName,
                      posterUrl: s.coverUrl,
                      year: s.year,
                      rating: s.rating,
                      qualityBadge: s.qualityBadge,
                      versionCount: grp.versions.length,
                      isFinished: grp.isFinished,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SeriesDetailScreen(initialGroup: grp),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.onSeeAll});

  final String title;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const Spacer(),
        TextButton.icon(
          onPressed: onSeeAll,
          icon: const Text('Browse All'),
          label: const Icon(Icons.chevron_right_rounded, size: 18),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 210,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        value,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        label,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.color
                                  ?.withValues(alpha: 0.65),
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
