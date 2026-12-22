import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/media_models.dart';
import '../../core/services/subtitle_service.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import 'player_screen.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<AppState>();
    final dl = state.downloads;

    return ListenableBuilder(
      listenable: dl,
      builder: (context, _) {
        final tasks = dl.tasks;

        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Downloads',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Folder: ${dl.downloadDir}  •  Max concurrent: ${dl.maxConcurrent}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.textTheme.bodySmall?.color
                              ?.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final opened = await dl.openDownloadFolder();
                      if (!opened && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              Platform.isIOS
                                  ? 'Open Files app → On My iPhone → Xtream Player → XtreamDownloads'
                                  : 'Folder: ${dl.downloadDir}',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: const Text('Open Folder'),
                  ),
                  const SizedBox(width: 10),
                  if (dl.hasActiveDownload)
                    FilledButton.tonalIcon(
                      onPressed: () => dl.pauseAll(),
                      icon: const Icon(Icons.pause_rounded, size: 18),
                      label: const Text('Pause All'),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              if (state.activeAccount?.isSingleConnection == true)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.info_outline_rounded, size: 18),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Your account allows 1 connection at a time — downloads run sequentially in queue order to avoid disconnects.',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: tasks.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.download_done_rounded,
                              size: 56,
                              color: theme.colorScheme.primary
                                  .withValues(alpha: 0.4),
                            ),
                            const SizedBox(height: 10),
                            const Text('No downloads yet'),
                            const SizedBox(height: 4),
                            Text(
                              'Open any Movie or Series episode and click Download.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        itemCount: tasks.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, idx) {
                          final t = tasks[idx];
                          return _DownloadCard(task: t);
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DownloadCard extends StatelessWidget {
  const _DownloadCard({required this.task});

  final DownloadTask task;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dl = context.read<AppState>().downloads;

    final statusColor = switch (task.status) {
      DownloadStatus.completed => const Color(0xFF10B981),
      DownloadStatus.downloading => theme.colorScheme.primary,
      DownloadStatus.failed => Colors.redAccent,
      DownloadStatus.paused => Colors.amber,
      DownloadStatus.queued => Colors.blueGrey,
      DownloadStatus.cancelled => Colors.grey,
    };

    final sidecarSubs = task.status == DownloadStatus.completed
        ? SubtitleService.findSidecarSubtitles(task.filePath)
        : const <String>[];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  task.status == DownloadStatus.completed
                      ? Icons.check_circle_rounded
                      : Icons.downloading_rounded,
                  color: statusColor,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        [
                          task.status.name.toUpperCase(),
                          if (task.totalBytes > 0)
                            '${Formatters.bytes(task.receivedBytes)} / ${Formatters.bytes(task.totalBytes)}'
                          else if (task.receivedBytes > 0)
                            Formatters.bytes(task.receivedBytes),
                          if (task.status == DownloadStatus.downloading)
                            Formatters.speed(task.bytesPerSecond),
                          if (task.status == DownloadStatus.downloading &&
                              task.etaSeconds != null)
                            'ETA ${Formatters.eta(task.etaSeconds)}',
                          if (sidecarSubs.isNotEmpty)
                            'SUB (${sidecarSubs.length})',
                        ].join(' • '),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                ),
                if (task.status == DownloadStatus.completed) ...[
                  FilledButton.tonalIcon(
                    onPressed: () {
                      final f = File(task.filePath);
                      if (!f.existsSync()) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('File was moved or deleted.')),
                        );
                        return;
                      }
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PlayerScreen(
                            item: PlaybackQueueItem(
                              title: task.title,
                              subtitle: 'Local Download',
                              url: task.filePath,
                              historyKey: 'local_${task.id}',
                              itemId: task.id,
                              type: task.type,
                              posterUrl: task.posterUrl,
                            ),
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('Play'),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: Platform.isAndroid
                        ? 'Open folder in Files'
                        : (Platform.isIOS
                            ? 'View in Files app'
                            : 'Show in Explorer'),
                    onPressed: () async {
                      final opened = await dl.revealInFileManager(task.filePath);
                      if (!opened && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              Platform.isIOS
                                  ? 'Open Files app → On My iPhone → Xtream Player → XtreamDownloads'
                                  : 'Saved at: ${task.filePath}',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.folder_open_rounded),
                  ),
                ] else if (task.status == DownloadStatus.downloading ||
                    task.status == DownloadStatus.queued) ...[
                  IconButton(
                    tooltip: 'Pause',
                    onPressed: () => dl.pause(task.id),
                    icon: const Icon(Icons.pause_rounded),
                  ),
                ] else ...[
                  IconButton(
                    tooltip: 'Resume / Retry',
                    onPressed: () => dl.resume(task.id),
                    icon: const Icon(Icons.play_arrow_rounded),
                  ),
                ],
                IconButton(
                  tooltip: 'Remove',
                  onPressed: () => dl.cancel(
                    task.id,
                    deleteFile: task.status != DownloadStatus.completed,
                  ),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
            if (task.status == DownloadStatus.downloading ||
                task.status == DownloadStatus.paused) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: task.totalBytes > 0 ? task.progress : null,
                minHeight: 5,
                borderRadius: BorderRadius.circular(3),
              ),
            ],
            if (task.errorMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                task.errorMessage!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
