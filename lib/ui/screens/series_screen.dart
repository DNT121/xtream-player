import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/media_models.dart';
import '../../core/state/app_state.dart';
import '../widgets/group_sidebar.dart';
import '../widgets/poster_card.dart';
import 'series_detail_screen.dart';

class SeriesScreen extends StatefulWidget {
  const SeriesScreen({super.key});

  @override
  State<SeriesScreen> createState() => _SeriesScreenState();
}

class _SeriesScreenState extends State<SeriesScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  String? _selectedGroupId;
  String? _selectedCategoryId;
  String _genreFilter = 'ALL';
  SortOption _sort = SortOption.addedDesc;
  List<SeriesGroup> _items = [];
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
    setState(() {});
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
      final grp = state.seriesGroups
          .where((g) => g.id == _selectedGroupId)
          .firstOrNull;
      if (grp != null) catIds = grp.categories.map((c) => c.id).toList();
    }

    try {
      final result = await state.db.querySeriesGroups(
        accountId: account.id,
        categoryIds: catIds,
        search: _searchCtrl.text,
        genreFilter: _genreFilter,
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
            title: 'Series Collections',
            allLabel: 'All Series',
            allCount: s.catalogCounts['series'] ?? 0,
            groups: s.seriesGroups,
            selectedGroupId: _selectedGroupId,
            selectedCategoryId: _selectedCategoryId,
            isGroupCollapsed: (id) => s.isGroupCollapsed('series_$id'),
            onToggleGroup: (id) => s.toggleGroupCollapsed('series_$id'),
            onExpandCollapseAll: (c) =>
                s.setAllGroupsCollapsed('series', s.seriesGroups, c),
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
    final genres = state.seriesTopGenres;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 760;

        final content = Column(
          children: [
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
                              : 'Search series, genre, year...',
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
                    DropdownButton<String>(
                      value: genres.contains(_genreFilter) ? _genreFilter : 'ALL',
                      underline: const SizedBox.shrink(),
                      items: [
                        const DropdownMenuItem(
                            value: 'ALL', child: Text('All Genres')),
                        for (final g in genres)
                          DropdownMenuItem(value: g, child: Text(g)),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _genreFilter = v);
                          _load();
                        }
                      },
                    ),
                    DropdownButton<SortOption>(
                      value: _sort,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(
                            value: SortOption.addedDesc,
                            child: Text('Recently Updated')),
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
                                    const Text('No series match your filters.'),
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
                                        child: const Text('Search in All Series'),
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
                              final s = grp.primary;
                              final favKey = 'fav_${grp.groupKey}';
                              return PosterCard(
                                title: s.cleanName,
                                posterUrl: s.coverUrl,
                                year: s.year,
                                rating: s.rating,
                                qualityBadge: s.qualityBadge,
                                versionCount: grp.versions.length,
                                isFinished: grp.isFinished,
                                isFavorite: state.isFavorite(favKey),
                                onToggleFavorite: () => state.toggleFavorite(
                                  key: favKey,
                                  type: MediaType.series,
                                  itemId: grp.groupKey,
                                  title: s.cleanName,
                                  posterUrl: s.coverUrl,
                                  subtitle: s.year?.toString(),
                                ),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        SeriesDetailScreen(initialGroup: grp),
                                  ),
                                ),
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
              title: 'Series Collections',
              allLabel: 'All Series',
              allCount: state.catalogCounts['series'] ?? 0,
              groups: state.seriesGroups,
              selectedGroupId: _selectedGroupId,
              selectedCategoryId: _selectedCategoryId,
              isGroupCollapsed: (id) => state.isGroupCollapsed('series_$id'),
              onToggleGroup: (id) => state.toggleGroupCollapsed('series_$id'),
              onExpandCollapseAll: (c) =>
                  state.setAllGroupsCollapsed('series', state.seriesGroups, c),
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
