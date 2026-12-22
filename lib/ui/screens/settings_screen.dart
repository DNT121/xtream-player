import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _loadingEpg = false;
  late final TextEditingController _subdlCtrl;
  late final TextEditingController _wyzieCtrl;

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    _subdlCtrl = TextEditingController(text: state.subdlApiKey);
    _wyzieCtrl = TextEditingController(text: state.wyzieApiKey);
  }

  @override
  void dispose() {
    _subdlCtrl.dispose();
    _wyzieCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDownloadDir(AppState state) async {
    final selected = await FilePicker.pickDirectory(
      dialogTitle: 'Select Download Folder',
      initialDirectory: state.downloads.downloadDir,
    );
    if (selected != null) {
      final path = selected.toFilePath();
      if (path.isNotEmpty) {
        await state.setDownloadDirectory(path);
      }
    }
  }

  Future<void> _refreshXmltv(AppState state) async {
    setState(() => _loadingEpg = true);
    try {
      await state.refreshXmltvGuide();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'XMLTV EPG loaded (${state.epg.loadedChannelCount} channels).',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load XMLTV: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingEpg = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<AppState>();
    final account = state.activeAccount;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          'Settings',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 18),
        if (account != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.account_circle_rounded, size: 32),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              account.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${account.username} • ${account.status} • Exp: ${Formatters.date(account.expiresAt)}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => state.logout(),
                        icon: const Icon(Icons.logout_rounded, size: 18),
                        label: const Text('Switch / Log Out'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      Chip(
                        label: Text(
                          'Max connections: ${account.maxConnections}',
                        ),
                      ),
                      Chip(
                        label: Text(
                          'Formats: ${account.allowedOutputFormats.join(", ")}',
                        ),
                      ),
                      if (account.serverTimezone != null)
                        Chip(label: Text('TZ: ${account.serverTimezone}')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.dark_mode_outlined),
                title: const Text('Dark Theme'),
                subtitle: const Text('Modern slate dark interface'),
                trailing: Switch(
                  value: state.darkMode,
                  onChanged: state.setDarkMode,
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.layers_outlined),
                title: const Text('Group Duplicate Versions'),
                subtitle: const Text(
                  'Combine SD / HD / FHD / 4K / VOSTFR copies of the same Movie or Series into one card',
                ),
                trailing: Switch(
                  value: state.deduplicateVersions,
                  onChanged: state.setDeduplicateVersions,
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('Hide Live TV Divider Rows'),
                subtitle: const Text(
                  'Hide decorative separator banners inside channel lists',
                ),
                trailing: Switch(
                  value: state.hideLiveDividers,
                  onChanged: state.setHideLiveDividers,
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.memory_rounded),
                title: const Text('Software Video Decoding'),
                subtitle: const Text(
                  'Fixes black picture (audio/subtitles only) on emulators or unsupported codecs',
                ),
                trailing: Switch(
                  value: state.useSoftwareDecoding,
                  onChanged: state.setUseSoftwareDecoding,
                ),
              ),
              const Divider(),
              if (account != null)
                ListTile(
                  leading: const Icon(Icons.stream_rounded),
                  title: const Text('Live TV Stream Format'),
                  subtitle: const Text(
                    'HLS (m3u8) is smoother on flaky Wi-Fi; MPEG-TS (ts) zaps faster',
                  ),
                  trailing: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'm3u8', label: Text('HLS')),
                      ButtonSegment(value: 'ts', label: Text('TS')),
                    ],
                    selected: {account.preferredLiveFormat},
                    onSelectionChanged: (set) =>
                        state.setPreferredLiveFormat(set.first),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: const Text('Download Directory'),
                subtitle: Text(state.downloads.downloadDir),
                trailing: OutlinedButton(
                  onPressed: () => _pickDownloadDir(state),
                  child: const Text('Change'),
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.downloading_rounded),
                title: const Text('Max Simultaneous Downloads'),
                subtitle: Text(
                  account?.isSingleConnection == true
                      ? 'Keep at 1 to match your server connection limit'
                      : 'Runs multiple downloads in parallel',
                ),
                trailing: DropdownButton<int>(
                  value: state.downloads.maxConcurrent,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 1, child: Text('1')),
                    DropdownMenuItem(value: 2, child: Text('2')),
                    DropdownMenuItem(value: 3, child: Text('3')),
                  ],
                  onChanged: (v) {
                    if (v != null) state.setMaxConcurrentDownloads(v);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.sync_rounded),
                title: const Text('Refresh Library Cache'),
                subtitle: Text(
                  state.lastSyncedAt != null
                      ? 'Last synced: ${Formatters.date(state.lastSyncedAt)} ${Formatters.timeHm(state.lastSyncedAt!)}'
                      : 'Not synced yet',
                ),
                trailing: FilledButton.tonal(
                  onPressed: state.syncProgress.isSyncing
                      ? null
                      : () => state.syncCatalog(),
                  child: Text(
                    state.syncProgress.isSyncing ? 'Syncing...' : 'Sync Now',
                  ),
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.calendar_view_day_outlined),
                title: const Text('Download Full XMLTV TV Guide'),
                subtitle: Text(
                  state.epg.isXmltvLoaded
                      ? 'Loaded ${state.epg.loadedChannelCount} channels'
                      : 'Uses per-channel short EPG until downloaded',
                ),
                trailing: FilledButton.tonal(
                  onPressed: _loadingEpg ? null : () => _refreshXmltv(state),
                  child: Text(_loadingEpg ? 'Loading...' : 'Load EPG'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.subtitles_outlined),
                    SizedBox(width: 10),
                    Text(
                      'Online Subtitles (Arabic & Italian)',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Add a free API key from SubDL (subdl.com/panel/api) or Wyzie Subs (sub.wyzie.io/redeem) '
                  'to search & download Arabic and Italian subtitles right inside the video player. '
                  'Local .srt/.ass/.vtt files always work without a key.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _subdlCtrl,
                  decoration: InputDecoration(
                    labelText: 'SubDL API Key (free)',
                    hintText: 'Paste key from subdl.com/panel/api',
                    suffixIcon: TextButton(
                      onPressed: () async {
                        await state.setSubdlApiKey(_subdlCtrl.text);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('SubDL API key saved')),
                          );
                        }
                      },
                      child: const Text('Save'),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _wyzieCtrl,
                  decoration: InputDecoration(
                    labelText: 'Wyzie Subs API Key (free, optional)',
                    hintText: 'Paste key from sub.wyzie.io/redeem',
                    suffixIcon: TextButton(
                      onPressed: () async {
                        await state.setWyzieApiKey(_wyzieCtrl.text);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Wyzie API key saved')),
                          );
                        }
                      },
                      child: const Text('Save'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
