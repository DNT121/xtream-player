import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';

/// Guards single-connection Xtream accounts (`max_connections == 1`).
/// Returns true if the caller may proceed.
Future<bool> confirmDownloadWithConnectionGuard(
  BuildContext context,
  AppState state,
) async {
  final account = state.activeAccount;
  if (account == null || !account.isSingleConnection) return true;
  if (!state.isPlayingMedia) return true;

  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: Colors.amber),
          SizedBox(width: 8),
          Text('1-Connection Account'),
        ],
      ),
      content: const Text(
        'Your Xtream account allows 1 active connection at a time. '
        'Starting a download while playing live TV or a stream may interrupt playback.\n\n'
        'Would you like to queue it paused, or stop playback and download now?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, 'cancel'),
          child: const Text('Cancel'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop(ctx, 'stop'),
          child: const Text('Stop & Download Now'),
        ),
      ],
    ),
  );

  if (result == 'stop') {
    state.stopActivePlayback();
    return true;
  }
  return false;
}

Future<bool> confirmPlaybackWithConnectionGuard(
  BuildContext context,
  AppState state,
) async {
  final account = state.activeAccount;
  if (account == null || !account.isSingleConnection) return true;
  if (!state.downloads.hasActiveDownload) return true;

  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.download_rounded, color: Colors.amber),
          SizedBox(width: 8),
          Text('Download In Progress'),
        ],
      ),
      content: const Text(
        'Your account allows 1 active connection at a time. '
        'Would you like to pause active downloads before starting playback?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, 'cancel'),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, 'pause'),
          child: const Text('Pause & Play'),
        ),
      ],
    ),
  );

  if (result == 'pause') {
    await state.downloads.pauseAll();
    return true;
  }
  return false;
}
