import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/media_models.dart';
import '../../core/state/app_state.dart';
import '../widgets/group_sidebar.dart';
import '../widgets/poster_card.dart';
import 'vod_detail_sheet.dart';

class VodScreen extends StatefulWidget {
  const VodScreen({super.key});

  @override
  State<VodScreen> createState() => _VodScreenState();
}

class _VodScreenState extends State<VodScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  String? _selectedGroupId;
  String? _selectedCategoryId;
  String _qualityFilter = 'ALL';
  String _extensionFilter = 'ALL';
  SortOption _sort = SortOption.addedDesc;
  List<VodGroup> _items = [];
  bool _loading = true;
  String? _error;
  int _loadToken = 0;
  String? _lastAccountId;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    setState(() {}); // refresh clear button immediately
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), _load);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final id = context.read<AppState>().activeAccount?.id;
    if (id != _lastAccountId) {
      _lastAccountId = id;
      _load();
    }
  }

  Future<void> _load() async {
    final state = context.read<AppState>();
    final account = state.activeAccount;
    if (account == null) return;
    final token = ++_loadToken;
    setState(() {
      _loading = true;
      _error = null;
    });

    List<String>? catIds;
    if (_selectedCategoryId != null) {
      catIds = [_selectedCategoryId!];
    } else if (_selectedGroupId != null) {
      final grp =
          state.vodGroups.where((g) => g.id == _selectedGroupId).firstOrNull;
      if (grp != null) catIds = grp.categories.map((c) => c.id).toList();
    }

    try {
      final result = await state.db.queryVodGroups(
        accountId: account.id,
        categoryIds: catIds,
        search: _searchCtrl.text,
        qualityFilter: _qualityFilter,
        extensionFilter: _extensionFilter,
        sort: _sort,
        deduplicate: state.deduplicateVersions,
        limit: 400,
      );

      if (mounted && token == _loadToken) {
        setState(() {
          _items = result;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted && token == _loadToken) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  void _openCategoriesSheet(BuildContext context, AppState state) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.78,
        child: Consumer<AppState>(
          builder: (_, s, _) => GroupSidebar(
            width: double.infinity,
            title: 'Movie Collections',
            allLabel: 'All Movies',
            allCount: s.catalogCounts['vod'] ?? 0,
            groups: s.vodGroups,
            selectedGroupId: _selectedGroupId,
            selectedCategoryId: _selectedCategoryId,
            isGroupCollapsed: (id) => s.isGroupCollapsed('vod_$id'),
            onToggleGroup: (id) => s.toggleGroupCollapsed('vod_$id'),
            onExpandCollapseAll: (c) =>
                s.setAllGroupsCollapsed('vod', s.vodGroups, c),
            onSelectAll: () {
              setState(() {
                _selectedGroupId = null;
                _selectedCategoryId = null;
              });
              Navigator.pop(ctx);
              _load();
            },
            onSelectGroup: (g) {
              setState(() {
                _selectedGroupId = g.id;
                _selectedCategoryId = null;
              });
              Navigator.pop(ctx);
              _load();
            },
            onSelectCategory: (c) {
              setState(() => _selectedCategoryId = c.id);
              Navigator.pop(ctx);
              _load();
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
        final isCompact = constraints.maxWidth < 760;

        final content = Column(
          children: [
            // Filter & Sort Toolbar
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (isCompact)
                    OutlinedButton.icon(
                      onPressed: () => _openCategoriesSheet(context, state),
                      icon: const Icon(Icons.folder_outlined, size: 17),
                      label: const Text('Categories'),
                    ),
                  SizedBox(
                    width: isCompact ? 210 : 280,
                    child: TextField(
                        controller: _searchCtrl,
                        onSubmitted: (_) {
                          _debounce?.cancel();
                          _load();
                        },
                        onChanged: _onSearchChanged,
                        decoration: InputDecoration(
                          hintText: (_selectedCategoryId != null ||
                                  _selectedGroupId != null)
                              ? 'Search in selected folder...'
                              : 'Search movies, actors, year...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          isDense: true,
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    _debounce?.cancel();
                                    _load();
                                  },
                                  icon: const Icon(Icons.clear_rounded, size: 16),
                                )
                              : null,
                        ),
                      ),
                    ),
                    // Quality filter
                    DropdownButton<String>(
                      value: _qualityFilter,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 'ALL', child: Text('All Qualities')),
                        DropdownMenuItem(value: '4K', child: Text('4K / UHD')),
                        DropdownMenuItem(value: 'FHD', child: Text('FHD')),
                        DropdownMenuItem(value: 'HD', child: Text('HD')),
                        DropdownMenuItem(value: 'SD', child: Text('SD')),
                        DropdownMenuItem(value: '3D', child: Text('3D')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _qualityFilter = v);
                          _load();
                        }
                      },
                    ),
                    // File container filter
                    DropdownButton<String>(
                      value: _extensionFilter,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 'ALL', child: Text('All Formats')),
                        DropdownMenuItem(value: 'mkv', child: Text('MKV')),
                        DropdownMenuItem(value: 'mp4', child: Text('MP4')),
                        DropdownMenuItem(value: 'avi', child: Text('AVI')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _extensionFilter = v);
                          _load();
                        }
                      },
                    ),
                    // Sort order
                    DropdownButton<SortOption>(
                      value: _sort,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(
                            value: SortOption.addedDesc,
                            child: Text('Recently Added')),
                        DropdownMenuItem(
                            value: SortOption.ratingDesc,
                            child: Text('Highest Rated')),
                        DropdownMenuItem(
                            value: SortOption.yearDesc,
                            child: Text('Newest Year')),
                        DropdownMenuItem(
                            value: SortOption.nameAsc, child: Text('Title A–Z')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _sort = v);
                          _load();
                        }
                      },
                    ),
                    Text(
                      '${_items.length} shown',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.textTheme.bodySmall?.color
                            ?.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.error_outline_rounded,
                                      color: Colors.redAccent, size: 40),
                                  const SizedBox(height: 10),
                                  Text(_error!, textAlign: TextAlign.center),
                                  const SizedBox(height: 12),
                                  FilledButton.tonalIcon(
                                    onPressed: _load,
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: const Text('Retry'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : _items.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text('No movies match your filters.'),
                                    if (_selectedCategoryId != null ||
                                        _selectedGroupId != null) ...[
                                      const SizedBox(height: 10),
                                      TextButton(
                                        onPressed: () {
                                          setState(() {
                                            _selectedCategoryId = null;
                                            _selectedGroupId = null;
                                          });
                                          _load();
                                        },
                                        child: const Text('Search in All Movies'),
                                      ),
                                    ],
                                  ],
                                ),
                              )
                            : GridView.builder(
                            padding: const EdgeInsets.all(18),
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 185,
                              mainAxisSpacing: 16,
                              crossAxisSpacing: 14,
                              childAspectRatio: 0.61,
                            ),
                            itemCount: _items.length,
                            itemBuilder: (_, idx) {
                              final grp = _items[idx];
                              final m = grp.primary;
                              final favKey = 'fav_${grp.groupKey}';
                              final hist = state
                                  .getHistoryForKey('vod_${m.streamId}');
                              return PosterCard(
                                title: m.cleanName,
                                posterUrl: m.posterUrl,
                                year: m.year,
                                rating: m.rating,
                                qualityBadge: m.qualityBadge ??
                                    (m.is3d ? '3D' : null),
                                versionCount: grp.versions.length,
                                isFavorite: state.isFavorite(favKey),
                                progress: hist?.progress,
                                onToggleFavorite: () => state.toggleFavorite(
                                  key: favKey,
                                  type: MediaType.vod,
                                  itemId: grp.groupKey,
                                  title: m.cleanName,
                                  posterUrl: m.posterUrl,
                                  subtitle: m.year?.toString(),
                                ),
                                onTap: () => showVodDetailDialog(context, grp),
                              );
                            },
                          ),
              ),
          ],
        );

        if (isCompact) return content;

        return Row(
          children: [
            GroupSidebar(
              title: 'Movie Collections',
              allLabel: 'All Movies',
              allCount: state.catalogCounts['vod'] ?? 0,
              groups: state.vodGroups,
              selectedGroupId: _selectedGroupId,
              selectedCategoryId: _selectedCategoryId,
              isGroupCollapsed: (id) => state.isGroupCollapsed('vod_$id'),
              onToggleGroup: (id) => state.toggleGroupCollapsed('vod_$id'),
              onExpandCollapseAll: (c) =>
                  state.setAllGroupsCollapsed('vod', state.vodGroups, c),
              onSelectAll: () {
                setState(() {
                  _selectedGroupId = null;
                  _selectedCategoryId = null;
                });
                _load();
              },
              onSelectGroup: (g) {
                setState(() {
                  _selectedGroupId = g.id;
                  _selectedCategoryId = null;
                });
                _load();
              },
              onSelectCategory: (c) {
                setState(() => _selectedCategoryId = c.id);
                _load();
              },
            ),
            Expanded(child: content),
          ],
        );
      },
    );
  }
}
