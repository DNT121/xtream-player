import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/state/app_state.dart';
import 'downloads_screen.dart';
import 'favorites_history_screen.dart';
import 'home_screen.dart';
import 'live_tv_screen.dart';
import 'search_screen.dart';
import 'series_screen.dart';
import 'settings_screen.dart';
import 'vod_screen.dart';

class MainShell extends StatelessWidget {
  const MainShell({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<AppState>();
    final sync = state.syncProgress;
    final idx = state.selectedNavIndex;

    final body = switch (idx) {
      0 => const HomeScreen(),
      1 => const LiveTvScreen(),
      2 => const VodScreen(),
      3 => const SeriesScreen(),
      4 => const FavoritesHistoryScreen(initialTab: 0),
      5 => const FavoritesHistoryScreen(initialTab: 1),
      6 => const DownloadsScreen(),
      7 => const SearchScreen(),
      _ => const SettingsScreen(),
    };

    final syncBanner = (sync.isSyncing || sync.error != null)
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: sync.error != null
                ? Colors.red.withValues(alpha: 0.16)
                : theme.colorScheme.primary.withValues(alpha: 0.14),
            child: Row(
              children: [
                if (sync.isSyncing)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 16,
                    color: Colors.redAccent,
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    sync.error ?? sync.stage,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                if (sync.isSyncing)
                  SizedBox(
                    width: 100,
                    child: LinearProgressIndicator(
                      value: sync.progress,
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  )
                else if (sync.error != null)
                  IconButton(
                    tooltip: 'Dismiss',
                    visualDensity: VisualDensity.compact,
                    onPressed: state.dismissSyncError,
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
              ],
            ),
          )
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 720;

        if (isMobile) {
          final mobileIndex = switch (idx) {
            0 => 0,
            1 => 1,
            2 => 2,
            3 => 3,
            6 => 4,
            _ => 0,
          };
          return Scaffold(
            appBar: AppBar(
              title: Text(
                switch (idx) {
                  0 => 'Xtream Player',
                  1 => 'Live TV',
                  2 => 'Movies',
                  3 => 'Series',
                  4 => 'Favorites',
                  5 => 'History',
                  6 => 'Downloads',
                  7 => 'Search',
                  _ => 'Settings',
                },
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              actions: [
                IconButton(
                  tooltip: 'Search',
                  onPressed: () => state.setSelectedNavIndex(7),
                  icon: const Icon(Icons.search_rounded),
                ),
                IconButton(
                  tooltip: 'Favorites',
                  onPressed: () => state.setSelectedNavIndex(4),
                  icon: const Icon(Icons.favorite_outline_rounded),
                ),
                PopupMenuButton<int>(
                  onSelected: state.setSelectedNavIndex,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 5,
                      child: ListTile(
                        leading: Icon(Icons.history_rounded),
                        title: Text('Watch History'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: 8,
                      child: ListTile(
                        leading: Icon(Icons.settings_outlined),
                        title: Text('Settings'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            body: Column(
              children: [
                ?syncBanner,
                Expanded(child: body),
              ],
            ),
            bottomNavigationBar: ListenableBuilder(
              listenable: state.downloads,
              builder: (_, _) {
                final dlCount = state.downloads.activeOrQueuedCount;
                return NavigationBar(
                  selectedIndex: mobileIndex,
                  onDestinationSelected: (i) {
                    final mapped = [0, 1, 2, 3, 6][i];
                    state.setSelectedNavIndex(mapped);
                  },
                  destinations: [
                    const NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home_rounded),
                      label: 'Home',
                    ),
                    const NavigationDestination(
                      icon: Icon(Icons.live_tv_outlined),
                      selectedIcon: Icon(Icons.live_tv_rounded),
                      label: 'Live',
                    ),
                    const NavigationDestination(
                      icon: Icon(Icons.movie_outlined),
                      selectedIcon: Icon(Icons.movie_rounded),
                      label: 'Movies',
                    ),
                    const NavigationDestination(
                      icon: Icon(Icons.video_library_outlined),
                      selectedIcon: Icon(Icons.video_library_rounded),
                      label: 'Series',
                    ),
                    NavigationDestination(
                      icon: Badge(
                        isLabelVisible: dlCount > 0,
                        label: Text('$dlCount'),
                        child: const Icon(Icons.download_outlined),
                      ),
                      selectedIcon: Badge(
                        isLabelVisible: dlCount > 0,
                        label: Text('$dlCount'),
                        child: const Icon(Icons.download_rounded),
                      ),
                      label: 'Downloads',
                    ),
                  ],
                );
              },
            ),
          );
        }

        // Desktop / Tablet layout (original crisp left navigation rail)
        return Scaffold(
          body: Row(
            children: [
              Container(
                width: 84,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  border: Border(right: BorderSide(color: theme.dividerColor)),
                ),
                child: Column(
                  children: [
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.live_tv_rounded,
                        color: theme.colorScheme.primary,
                        size: 24,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            _NavButton(
                              icon: Icons.home_outlined,
                              selectedIcon: Icons.home_rounded,
                              label: 'Home',
                              selected: idx == 0,
                              onTap: () => state.setSelectedNavIndex(0),
                            ),
                            _NavButton(
                              icon: Icons.live_tv_outlined,
                              selectedIcon: Icons.live_tv_rounded,
                              label: 'Live TV',
                              selected: idx == 1,
                              onTap: () => state.setSelectedNavIndex(1),
                            ),
                            _NavButton(
                              icon: Icons.movie_outlined,
                              selectedIcon: Icons.movie_rounded,
                              label: 'Movies',
                              selected: idx == 2,
                              onTap: () => state.setSelectedNavIndex(2),
                            ),
                            _NavButton(
                              icon: Icons.video_library_outlined,
                              selectedIcon: Icons.video_library_rounded,
                              label: 'Series',
                              selected: idx == 3,
                              onTap: () => state.setSelectedNavIndex(3),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(
                                  horizontal: 18, vertical: 6),
                              child: Divider(),
                            ),
                            _NavButton(
                              icon: Icons.favorite_border_rounded,
                              selectedIcon: Icons.favorite_rounded,
                              label: 'Favorites',
                              selected: idx == 4,
                              onTap: () => state.setSelectedNavIndex(4),
                            ),
                            _NavButton(
                              icon: Icons.history_rounded,
                              selectedIcon: Icons.history_rounded,
                              label: 'History',
                              selected: idx == 5,
                              onTap: () => state.setSelectedNavIndex(5),
                            ),
                            ListenableBuilder(
                              listenable: state.downloads,
                              builder: (_, _) => _NavButton(
                                icon: Icons.download_outlined,
                                selectedIcon: Icons.download_rounded,
                                label: 'Downloads',
                                badgeCount: state.downloads.activeOrQueuedCount,
                                selected: idx == 6,
                                onTap: () => state.setSelectedNavIndex(6),
                              ),
                            ),
                            _NavButton(
                              icon: Icons.search_rounded,
                              selectedIcon: Icons.search_rounded,
                              label: 'Search',
                              selected: idx == 7,
                              onTap: () => state.setSelectedNavIndex(7),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _NavButton(
                      icon: Icons.settings_outlined,
                      selectedIcon: Icons.settings_rounded,
                      label: 'Settings',
                      selected: idx == 8,
                      onTap: () => state.setSelectedNavIndex(8),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    ?syncBanner,
                    Expanded(child: body),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = selected
        ? theme.colorScheme.primary
        : theme.textTheme.bodySmall?.color?.withValues(alpha: 0.72);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Material(
        color: selected
            ? theme.colorScheme.primary.withValues(alpha: 0.14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 68,
            height: 54,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(selected ? selectedIcon : icon, size: 22, color: color),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: color,
                      ),
                    ),
                  ],
                ),
                if (badgeCount > 0)
                  Positioned(
                    top: 6,
                    right: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$badgeCount',
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Colors.black,
                        ),
                      ),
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
