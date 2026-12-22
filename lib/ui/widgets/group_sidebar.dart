import 'package:material_ui/material_ui.dart';

import '../../core/models/media_models.dart';
import '../../core/utils/formatters.dart';

class GroupSidebar extends StatelessWidget {
  const GroupSidebar({
    super.key,
    required this.title,
    required this.allLabel,
    required this.allCount,
    required this.groups,
    required this.selectedCategoryId,
    required this.selectedGroupId,
    required this.isGroupCollapsed,
    required this.onToggleGroup,
    required this.onSelectAll,
    required this.onSelectGroup,
    required this.onSelectCategory,
    required this.onExpandCollapseAll,
    this.width = 250,
  });

  final String title;
  final String allLabel;
  final int allCount;
  final List<CategoryGroup> groups;
  final String? selectedCategoryId;
  final String? selectedGroupId;
  final bool Function(String groupId) isGroupCollapsed;
  final void Function(String groupId) onToggleGroup;
  final VoidCallback onSelectAll;
  final void Function(CategoryGroup group) onSelectGroup;
  final void Function(MediaCategory category) onSelectCategory;
  final void Function(bool collapse) onExpandCollapseAll;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAllSelected = selectedCategoryId == null && selectedGroupId == null;

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(right: BorderSide(color: theme.dividerColor)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 6, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Expand all',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onExpandCollapseAll(false),
                  icon: const Icon(Icons.unfold_more_rounded, size: 18),
                ),
                IconButton(
                  tooltip: 'Collapse all',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onExpandCollapseAll(true),
                  icon: const Icon(Icons.unfold_less_rounded, size: 18),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(8),
              children: [
                _SidebarRow(
                  icon: Icons.grid_view_rounded,
                  label: allLabel,
                  count: allCount,
                  selected: isAllSelected,
                  onTap: onSelectAll,
                ),
                const SizedBox(height: 6),
                for (final group in groups) ...[
                  _GroupHeaderRow(
                    group: group,
                    collapsed: isGroupCollapsed(group.id),
                    selected: selectedGroupId == group.id && selectedCategoryId == null,
                    onToggle: () => onToggleGroup(group.id),
                    onTap: () => onSelectGroup(group),
                  ),
                  if (!isGroupCollapsed(group.id))
                    for (final cat in group.categories)
                      _CategoryChildRow(
                        category: cat,
                        selected: selectedCategoryId == cat.id,
                        onTap: () => onSelectCategory(cat),
                      ),
                  const SizedBox(height: 4),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static IconData iconForKey(String key) {
    return switch (key) {
      'flag' => Icons.flag_rounded,
      'tv' => Icons.tv_rounded,
      'sports' => Icons.sports_soccer_rounded,
      'public' => Icons.public_rounded,
      'newspaper' => Icons.newspaper_rounded,
      'child' => Icons.child_care_rounded,
      'videogame' => Icons.sports_esports_rounded,
      'language' => Icons.language_rounded,
      'movie' => Icons.movie_outlined,
      'euro' => Icons.euro_rounded,
      'explore' => Icons.explore_outlined,
      'music' => Icons.music_note_rounded,
      'radio' => Icons.radio_rounded,
      'star' => Icons.star_rounded,
      'trophy' => Icons.emoji_events_rounded,
      'moon' => Icons.nightlight_round,
      'bolt' => Icons.bolt_rounded,
      'security' => Icons.shield_outlined,
      'favorite' => Icons.favorite_outline_rounded,
      'rocket' => Icons.rocket_launch_outlined,
      'theater' => Icons.theater_comedy_outlined,
      _ => Icons.folder_outlined,
    };
  }
}

class _SidebarRow extends StatelessWidget {
  const _SidebarRow({
    required this.icon,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected
          ? theme.colorScheme.primary.withValues(alpha: 0.16)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? theme.colorScheme.primary : null,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? theme.colorScheme.primary : null,
                  ),
                ),
              ),
              Text(
                Formatters.formatCount(count),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.55),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupHeaderRow extends StatelessWidget {
  const _GroupHeaderRow({
    required this.group,
    required this.collapsed,
    required this.selected,
    required this.onToggle,
    required this.onTap,
  });

  final CategoryGroup group;
  final bool collapsed;
  final bool selected;
  final VoidCallback onToggle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected
          ? theme.colorScheme.primary.withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
          child: Row(
            children: [
              GestureDetector(
                onTap: onToggle,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    collapsed
                        ? Icons.chevron_right_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.7),
                  ),
                ),
              ),
              Icon(
                GroupSidebar.iconForKey(group.iconKey),
                size: 15,
                color: selected
                    ? theme.colorScheme.primary
                    : theme.textTheme.bodySmall?.color?.withValues(alpha: 0.75),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  group.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? theme.colorScheme.primary : null,
                  ),
                ),
              ),
              Text(
                Formatters.formatCount(group.totalCount),
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10.5,
                  color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryChildRow extends StatelessWidget {
  const _CategoryChildRow({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final MediaCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRtl = Formatters.hasArabic(category.name);
    return Material(
      color: selected
          ? theme.colorScheme.primary.withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 6, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected
                        ? theme.colorScheme.primary
                        : theme.textTheme.bodySmall?.color?.withValues(alpha: 0.85),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '${category.itemCount}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10,
                  color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.45),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
