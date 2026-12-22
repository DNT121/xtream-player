import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/media_models.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../widgets/channel_tile.dart';
import '../widgets/connection_guard_dialog.dart';
import '../widgets/group_sidebar.dart';
import 'player_screen.dart';

class LiveTvScreen extends StatefulWidget {
  const LiveTvScreen({super.key});

  @override
  State<LiveTvScreen> createState() => _LiveTvScreenState();
}

class _LiveTvScreenState extends State<LiveTvScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  String? _selectedGroupId;
  String? _selectedCategoryId;
  List<LiveChannel> _channels = [];
  LiveChannel? _selectedChannel;
  List<EpgEntry> _epgEntries = [];
  bool _loadingChannels = true;
  bool _loadingEpg = false;
  int _loadToken = 0;
  String? _lastAccountId;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), _loadChannels);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    final id = state.activeAccount?.id;
    if (id != _lastAccountId) {
      _lastAccountId = id;
      _loadChannels();
    }
  }

  Future<void> _loadChannels() async {
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;
    final token = ++_loadToken;
    setState(() => _loadingChannels = true);

    List<String>? catIds;
    if (_selectedCategoryId != null) {
      catIds = [_selectedCategoryId!];
    } else if (_selectedGroupId != null) {
      final grp =
          state.liveGroups.where((g) => g.id == _selectedGroupId).firstOrNull;
      if (grp != null) catIds = grp.categories.map((c) => c.id).toList();
    }

    try {
      final list = await state.db.queryLiveChannels(
        accountId: account.id,
        categoryIds: catIds,
        search: _searchCtrl.text,
        hideDividers:
            state.hideLiveDividers || _searchCtrl.text.trim().isNotEmpty,
        limit: 1500,
      );

      if (mounted && token == _loadToken) {
        setState(() {
          _channels = list;
          _loadingChannels = false;
        });
      }
    } catch (_) {
      if (mounted && token == _loadToken) {
        setState(() => _loadingChannels = false);
      }
    }
  }

  Future<void> _selectChannel(LiveChannel ch) async {
    if (ch.isDivider) return;
    setState(() {
      _selectedChannel = ch;
      _loadingEpg = true;
      _epgEntries = [];
    });
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;
    final entries = await state.epg.getGuideForChannel(account, ch);
    if (mounted && _selectedChannel?.streamId == ch.streamId) {
      setState(() {
        _epgEntries = entries;
        _loadingEpg = false;
      });
    }
  }

  Future<void> _playChannel(LiveChannel ch, {EpgEntry? catchup}) async {
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;
    final ok = await confirmPlaybackWithConnectionGuard(context, state);
    if (!ok || !mounted) return;

    final playableList = _channels.where((c) => !c.isDivider).toList();
    final idx = playableList.indexWhere((c) => c.streamId == ch.streamId);

    if (catchup != null) {
      final mins = catchup.end.difference(catchup.start).inMinutes.clamp(1, 360);
      final url = account.catchupUrl(
        ch.streamId,
        start: catchup.start,
        durationMinutes: mins,
      );
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerScreen(
            item: PlaybackQueueItem(
              title: '${ch.cleanName} — ${catchup.title}',
              subtitle: 'Catch-up • ${Formatters.timeHm(catchup.start)}',
              url: url,
              historyKey: 'live_catchup_${ch.streamId}_${catchup.start.millisecondsSinceEpoch}',
              itemId: ch.streamId.toString(),
              type: MediaType.vod,
              posterUrl: ch.iconUrl,
            ),
          ),
        ),
      );
      return;
    }

    final queue = [
      for (final c in playableList)
        PlaybackQueueItem(
          title: c.cleanName,
          subtitle: [
            if (c.countryCode != null) c.countryCode!,
            if (c.qualityBadge != null) c.qualityBadge!,
            'Live TV',
          ].join(' • '),
          url: account.liveStreamUrl(c.streamId),
          historyKey: c.id,
          itemId: c.streamId.toString(),
          type: MediaType.live,
          posterUrl: c.iconUrl,
        ),
    ];

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          item: queue[idx >= 0 ? idx : 0],
          playlist: queue,
          initialIndex: idx >= 0 ? idx : 0,
        ),
      ),
    );
  }

  void _openGroupsSheet(BuildContext context, AppState state) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.78,
        child: Consumer<AppState>(
          builder: (_, s, _) => GroupSidebar(
            width: double.infinity,
            title: 'Live TV Groups',
            allLabel: 'All Channels',
            allCount: s.catalogCounts['live'] ?? 0,
            groups: s.liveGroups,
            selectedGroupId: _selectedGroupId,
            selectedCategoryId: _selectedCategoryId,
            isGroupCollapsed: (id) => s.isGroupCollapsed('live_$id'),
            onToggleGroup: (id) => s.toggleGroupCollapsed('live_$id'),
            onExpandCollapseAll: (c) =>
                s.setAllGroupsCollapsed('live', s.liveGroups, c),
            onSelectAll: () {
              setState(() {
                _selectedGroupId = null;
                _selectedCategoryId = null;
              });
              Navigator.pop(ctx);
              _loadChannels();
            },
            onSelectGroup: (g) {
              setState(() {
                _selectedGroupId = g.id;
                _selectedCategoryId = null;
              });
              Navigator.pop(ctx);
              _loadChannels();
            },
            onSelectCategory: (c) {
              setState(() => _selectedCategoryId = c.id);
              Navigator.pop(ctx);
              _loadChannels();
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<AppState>();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 820;

        if (isCompact) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _openGroupsSheet(context, state),
                      icon: const Icon(Icons.folder_outlined, size: 17),
                      label: const Text('Groups'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: _onSearchChanged,
                        decoration: InputDecoration(
                          hintText: 'Filter channels...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          isDense: true,
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    _loadChannels();
                                  },
                                  icon: const Icon(Icons.clear_rounded, size: 16),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(),
              Expanded(
                child: _loadingChannels
                    ? const Center(child: CircularProgressIndicator())
                    : _channels.isEmpty
                        ? const Center(child: Text('No channels found'))
                        : ListView.builder(
                            padding: const EdgeInsets.all(6),
                            itemCount: _channels.length,
                            itemBuilder: (_, idx) {
                              final ch = _channels[idx];
                              return ChannelTile(
                                channel: ch,
                                isSelected:
                                    _selectedChannel?.streamId == ch.streamId,
                                isFavorite: state.isFavorite('fav_${ch.id}'),
                                nowEpg: ch.isDivider
                                    ? null
                                    : state.epg.currentProgramme(ch),
                                onTap: () {
                                  if (!ch.isDivider) _playChannel(ch);
                                },
                                onToggleFavorite: ch.isDivider
                                    ? null
                                    : () => state.toggleFavorite(
                                          key: 'fav_${ch.id}',
                                          type: MediaType.live,
                                          itemId: ch.streamId.toString(),
                                          title: ch.cleanName,
                                          posterUrl: ch.iconUrl,
                                          subtitle: ch.countryCode,
                                        ),
                              );
                            },
                          ),
              ),
            ],
          );
        }

        return Row(
          children: [
            // Pane 1: Collapsible Groups
            GroupSidebar(
              title: 'Live TV Groups',
              allLabel: 'All Channels',
              allCount: state.catalogCounts['live'] ?? 0,
              groups: state.liveGroups,
              selectedGroupId: _selectedGroupId,
              selectedCategoryId: _selectedCategoryId,
              isGroupCollapsed: (id) => state.isGroupCollapsed('live_$id'),
              onToggleGroup: (id) => state.toggleGroupCollapsed('live_$id'),
              onExpandCollapseAll: (c) =>
                  state.setAllGroupsCollapsed('live', state.liveGroups, c),
              onSelectAll: () {
                setState(() {
                  _selectedGroupId = null;
                  _selectedCategoryId = null;
                });
                _loadChannels();
              },
              onSelectGroup: (g) {
                setState(() {
                  _selectedGroupId = g.id;
                  _selectedCategoryId = null;
                });
                _loadChannels();
              },
              onSelectCategory: (c) {
                setState(() {
                  _selectedCategoryId = c.id;
                });
                _loadChannels();
              },
            ),
            // Pane 2: Channel list
            SizedBox(
              width: 340,
              child: Container(
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: theme.dividerColor)),
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: _onSearchChanged,
                        decoration: InputDecoration(
                          hintText: 'Filter channels...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          isDense: true,
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    _loadChannels();
                                  },
                                  icon: const Icon(Icons.clear_rounded, size: 16),
                                )
                              : null,
                        ),
                      ),
                    ),
                    const Divider(),
                    Expanded(
                      child: _loadingChannels
                          ? const Center(child: CircularProgressIndicator())
                          : _channels.isEmpty
                              ? const Center(child: Text('No channels found'))
                              : ListView.builder(
                                  padding: const EdgeInsets.all(6),
                                  itemCount: _channels.length,
                                  itemBuilder: (_, idx) {
                                    final ch = _channels[idx];
                                    return ChannelTile(
                                      channel: ch,
                                      isSelected:
                                          _selectedChannel?.streamId == ch.streamId,
                                      isFavorite: state.isFavorite('fav_${ch.id}'),
                                      nowEpg: ch.isDivider
                                          ? null
                                          : state.epg.currentProgramme(ch),
                                      onTap: () => _selectChannel(ch),
                                      onToggleFavorite: ch.isDivider
                                          ? null
                                          : () => state.toggleFavorite(
                                                key: 'fav_${ch.id}',
                                                type: MediaType.live,
                                                itemId: ch.streamId.toString(),
                                                title: ch.cleanName,
                                                posterUrl: ch.iconUrl,
                                                subtitle: ch.countryCode,
                                              ),
                                    );
                                  },
                                ),
                    ),
                  ],
                ),
              ),
            ),
            // Pane 3: Selected Channel Details & EPG Guide
            Expanded(
              child: _selectedChannel == null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.live_tv_rounded,
                            size: 56,
                            color: theme.colorScheme.primary.withValues(alpha: 0.4),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Select a channel to view EPG & watch live',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.textTheme.bodySmall?.color
                                  ?.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    )
                  : _ChannelGuidePanel(
                      channel: _selectedChannel!,
                      entries: _epgEntries,
                      loading: _loadingEpg,
                      isFavorite:
                          state.isFavorite('fav_${_selectedChannel!.id}'),
                      onWatchLive: () => _playChannel(_selectedChannel!),
                      onWatchCatchup: (entry) =>
                          _playChannel(_selectedChannel!, catchup: entry),
                      onToggleFavorite: () => state.toggleFavorite(
                        key: 'fav_${_selectedChannel!.id}',
                        type: MediaType.live,
                        itemId: _selectedChannel!.streamId.toString(),
                        title: _selectedChannel!.cleanName,
                        posterUrl: _selectedChannel!.iconUrl,
                        subtitle: _selectedChannel!.countryCode,
                      ),
                      onRefreshEpg: () async {
                        final account = state.activeAccount;
                        if (account == null) return;
                        setState(() => _loadingEpg = true);
                        final entries = await state.epg.getGuideForChannel(
                          account,
                          _selectedChannel!,
                          forceRefresh: true,
                        );
                        if (mounted) {
                          setState(() {
                            _epgEntries = entries;
                            _loadingEpg = false;
                          });
                        }
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _ChannelGuidePanel extends StatelessWidget {
  const _ChannelGuidePanel({
    required this.channel,
    required this.entries,
    required this.loading,
    required this.isFavorite,
    required this.onWatchLive,
    required this.onWatchCatchup,
    required this.onToggleFavorite,
    required this.onRefreshEpg,
  });

  final LiveChannel channel;
  final List<EpgEntry> entries;
  final bool loading;
  final bool isFavorite;
  final VoidCallback onWatchLive;
  final void Function(EpgEntry entry) onWatchCatchup;
  final VoidCallback onToggleFavorite;
  final VoidCallback onRefreshEpg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nowEntry = entries.where((e) => e.isLiveNow).firstOrNull;
    final isRtl = Formatters.hasArabic(channel.cleanName);

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Container(
                    width: 84,
                    height: 68,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.all(8),
                    child: channel.iconUrl != null
                        ? Image.network(
                            channel.iconUrl!,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.live_tv_rounded, size: 32),
                          )
                        : const Icon(Icons.live_tv_rounded, size: 32),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          channel.cleanName,
                          textDirection:
                              isRtl ? TextDirection.rtl : TextDirection.ltr,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (channel.countryCode != null)
                              Chip(
                                label: Text(channel.countryCode!),
                                visualDensity: VisualDensity.compact,
                              ),
                            if (channel.qualityBadge != null)
                              Chip(
                                label: Text(channel.qualityBadge!),
                                visualDensity: VisualDensity.compact,
                              ),
                            if (channel.tvArchive)
                              Chip(
                                label: Text(
                                  'Catch-up ${channel.tvArchiveDurationDays}d',
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                            for (final t in channel.tags)
                              Chip(
                                label: Text(t),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton.outlined(
                    tooltip: isFavorite ? 'Remove favorite' : 'Add favorite',
                    onPressed: onToggleFavorite,
                    icon: Icon(
                      isFavorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: isFavorite ? Colors.redAccent : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: onWatchLive,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                    ),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Watch Live'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Text(
                'TV Guide (EPG)',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: onRefreshEpg,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Refresh Guide'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (entries.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  'No EPG listings available for this channel.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.textTheme.bodySmall?.color
                        ?.withValues(alpha: 0.65),
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                itemCount: entries.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, idx) {
                  final e = entries[idx];
                  final isNow = nowEntry == e || e.isLiveNow;
                  return Card(
                    color: isNow
                        ? theme.colorScheme.primary.withValues(alpha: 0.12)
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 96,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${Formatters.timeHm(e.start)} - ${Formatters.timeHm(e.end)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                                if (isNow)
                                  Text(
                                    'ON NOW',
                                    style: TextStyle(
                                      color: theme.colorScheme.secondary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  e.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (e.description != null &&
                                    e.description!.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Text(
                                      e.description!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                if (isNow) ...[
                                  const SizedBox(height: 6),
                                  LinearProgressIndicator(
                                    value: e.progress,
                                    minHeight: 3,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (e.isPast && (channel.tvArchive || e.hasArchive))
                            TextButton.icon(
                              onPressed: () => onWatchCatchup(e),
                              icon: const Icon(Icons.replay_rounded, size: 17),
                              label: const Text('Catch-up'),
                            ),
                        ],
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
