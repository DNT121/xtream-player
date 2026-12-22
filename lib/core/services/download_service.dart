import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../models/media_models.dart';
import '../utils/formatters.dart';
import 'android_platform_service.dart';
import 'local_db_service.dart';

class DownloadService extends ChangeNotifier {
  DownloadService(this._db);

  final LocalDbService _db;
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 25),
    receiveTimeout: const Duration(hours: 6),
    headers: const {'User-Agent': 'AnotherXtreamDesktop/1.0'},
  ));

  final List<DownloadTask> _tasks = [];
  final Map<String, CancelToken> _tokens = {};
  int _maxConcurrent = 1;
  String _downloadDir = '';
  bool _initialized = false;
  bool _foregroundRunning = false;

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);
  String get downloadDir => _downloadDir;
  int get maxConcurrent => _maxConcurrent;

  bool get hasActiveDownload =>
      _tasks.any((t) => t.status == DownloadStatus.downloading);

  int get activeOrQueuedCount => _tasks
      .where((t) =>
          t.status == DownloadStatus.downloading ||
          t.status == DownloadStatus.queued)
      .length;

  Future<void> init({
    required String defaultDir,
    int maxConcurrent = 1,
  }) async {
    _downloadDir = defaultDir;
    _maxConcurrent = maxConcurrent.clamp(1, 4);
    if (!_initialized) {
      final saved = await _db.getDownloads();
      _tasks
        ..clear()
        ..addAll(saved);
      _initialized = true;
      notifyListeners();
    }
  }

  void setDownloadDir(String dir) {
    _downloadDir = dir;
    notifyListeners();
  }

  void setMaxConcurrent(int value) {
    _maxConcurrent = value.clamp(1, 4);
    _pumpQueue();
    notifyListeners();
  }

  Future<DownloadTask> enqueue({
    required String url,
    required String title,
    required String extension,
    required MediaType type,
    String? subfolder,
    String? subtitle,
    String? posterUrl,
    bool autoStart = true,
  }) async {
    final ext = extension.replaceAll('.', '').trim().isEmpty
        ? 'mkv'
        : extension.replaceAll('.', '').trim().toLowerCase();
    final safeName = Formatters.sanitizeFilename(title);
    final dirPath = subfolder != null && subfolder.trim().isNotEmpty
        ? p.join(_downloadDir, Formatters.sanitizeFilename(subfolder))
        : _downloadDir;
    await Directory(dirPath).create(recursive: true);

    var destPath = p.join(dirPath, '$safeName.$ext');
    // Avoid overwriting existing completed files for distinct downloads
    var idx = 2;
    while (_tasks.any((t) => t.filePath == destPath && t.url != url)) {
      destPath = p.join(dirPath, '$safeName ($idx).$ext');
      idx++;
    }

    final existing = _tasks.where((t) => t.url == url).firstOrNull;
    if (existing != null && existing.status != DownloadStatus.cancelled) {
      if (existing.status == DownloadStatus.paused ||
          existing.status == DownloadStatus.failed) {
        existing.status = DownloadStatus.queued;
        existing.errorMessage = null;
        await _db.upsertDownload(existing);
        notifyListeners();
        if (autoStart) _pumpQueue();
      }
      return existing;
    }

    final task = DownloadTask(
      id: 'dl_${DateTime.now().microsecondsSinceEpoch}',
      url: url,
      filePath: destPath,
      title: title,
      type: type,
      subtitle: subtitle,
      posterUrl: posterUrl,
      status: autoStart ? DownloadStatus.queued : DownloadStatus.paused,
      createdAt: DateTime.now(),
    );

    _tasks.insert(0, task);
    await _db.upsertDownload(task);
    notifyListeners();
    if (autoStart) _pumpQueue();
    return task;
  }

  Future<void> pause(String id) async {
    final task = _find(id);
    if (task == null) return;
    _tokens[id]?.cancel('paused');
    _tokens.remove(id);
    task.status = DownloadStatus.paused;
    task.bytesPerSecond = 0;
    await _db.upsertDownload(task);
    notifyListeners();
    _pumpQueue();
  }

  Future<void> pauseAll() async {
    for (final t in _tasks) {
      if (t.status == DownloadStatus.downloading ||
          t.status == DownloadStatus.queued) {
        _tokens[t.id]?.cancel('paused');
        _tokens.remove(t.id);
        t.status = DownloadStatus.paused;
        t.bytesPerSecond = 0;
        await _db.upsertDownload(t);
      }
    }
    notifyListeners();
  }

  Future<void> resume(String id) async {
    final task = _find(id);
    if (task == null) return;
    task.status = DownloadStatus.queued;
    task.errorMessage = null;
    await _db.upsertDownload(task);
    notifyListeners();
    _pumpQueue();
  }

  Future<void> cancel(String id, {bool deleteFile = false}) async {
    final task = _find(id);
    if (task == null) return;
    _tokens[id]?.cancel('cancelled');
    _tokens.remove(id);
    if (deleteFile) {
      final f = File(task.filePath);
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {}
      }
      final part = File('${task.filePath}.part');
      if (await part.exists()) {
        try {
          await part.delete();
        } catch (_) {}
      }
    }
    _tasks.removeWhere((t) => t.id == id);
    await _db.deleteDownload(id);
    notifyListeners();
    _pumpQueue();
  }

  Future<bool> revealInFileManager(String filePath) async {
    final f = File(filePath);
    if (Platform.isWindows) {
      if (await f.exists()) {
        await Process.run('explorer.exe', ['/select,', filePath]);
      } else {
        await Process.run('explorer.exe', [p.dirname(filePath)]);
      }
      return true;
    } else if (Platform.isMacOS) {
      await Process.run('open', ['-R', filePath]);
      return true;
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [p.dirname(filePath)]);
      return true;
    } else if (Platform.isAndroid) {
      return AndroidPlatformService.openFolder(p.dirname(filePath));
    }
    return false;
  }

  Future<bool> openDownloadFolder() async {
    await Directory(_downloadDir).create(recursive: true);
    if (Platform.isWindows) {
      await Process.run('explorer.exe', [_downloadDir]);
      return true;
    } else if (Platform.isMacOS) {
      await Process.run('open', [_downloadDir]);
      return true;
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [_downloadDir]);
      return true;
    } else if (Platform.isAndroid) {
      return AndroidPlatformService.openFolder(_downloadDir);
    }
    return false;
  }

  void _pumpQueue() {
    final active = _tasks.where((t) => t.status == DownloadStatus.downloading).length;
    if (active >= _maxConcurrent) return;

    final available = _maxConcurrent - active;
    final nextTasks = _tasks
        .where((t) => t.status == DownloadStatus.queued)
        .toList()
        .reversed
        .take(available)
        .toList();

    for (final task in nextTasks) {
      _startTask(task);
    }

    final anyActive =
        _tasks.any((t) => t.status == DownloadStatus.downloading || t.status == DownloadStatus.queued);
    if (!anyActive && _foregroundRunning) {
      _foregroundRunning = false;
      unawaited(AndroidPlatformService.stopDownloadService());
    }
  }

  Future<void> _syncForegroundNotification(DownloadTask task, {bool start = false}) async {
    if (!Platform.isAndroid) return;
    final pct = task.totalBytes > 0 ? (task.progress * 100).round().clamp(0, 100) : -1;
    final detail = [
      if (pct >= 0) '$pct%',
      if (task.totalBytes > 0)
        '${Formatters.bytes(task.receivedBytes)} / ${Formatters.bytes(task.totalBytes)}'
      else if (task.receivedBytes > 0)
        Formatters.bytes(task.receivedBytes),
      if (task.bytesPerSecond > 0) Formatters.speed(task.bytesPerSecond),
      if (task.etaSeconds != null) 'ETA ${Formatters.eta(task.etaSeconds)}',
    ].join(' • ');

    if (start && !_foregroundRunning) {
      _foregroundRunning = true;
      await AndroidPlatformService.startDownloadService(
        title: task.title,
        detail: detail.isEmpty ? 'Starting download...' : detail,
        progress: pct,
      );
    } else if (_foregroundRunning) {
      await AndroidPlatformService.updateDownloadService(
        title: task.title,
        detail: detail.isEmpty ? 'Downloading...' : detail,
        progress: pct,
      );
    }
  }

  Future<void> _startTask(DownloadTask task, {int retryAttempt = 0}) async {
    final token = CancelToken();
    _tokens[task.id] = token;
    task.status = DownloadStatus.downloading;
    task.errorMessage = null;
    await _db.upsertDownload(task);
    unawaited(_syncForegroundNotification(task, start: true));
    notifyListeners();

    final partFile = File('${task.filePath}.part');
    await partFile.parent.create(recursive: true);

    var existingBytes = 0;
    if (await partFile.exists()) {
      existingBytes = await partFile.length();
    }
    task.receivedBytes = existingBytes;

    var shouldRetry = false;
    try {
      final headers = <String, dynamic>{};
      if (existingBytes > 0) {
        headers['Range'] = 'bytes=$existingBytes-';
      }

      final resp = await _dio.get<ResponseBody>(
        task.url,
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          headers: headers,
          validateStatus: (status) =>
              status != null && (status == 200 || status == 206),
        ),
      );

      final isResuming = resp.statusCode == 206 && existingBytes > 0;
      if (!isResuming) {
        existingBytes = 0;
        task.receivedBytes = 0;
      }

      final contentLength = int.tryParse(
            resp.headers.value(Headers.contentLengthHeader) ?? '',
          ) ??
          0;
      if (contentLength > 0) {
        task.totalBytes = existingBytes + contentLength;
      }

      final sink = partFile.openWrite(
        mode: isResuming ? FileMode.append : FileMode.write,
      );

      var lastUiTick = DateTime.now();
      var lastPersistTick = DateTime.now();
      var lastNotifTick = DateTime.now();
      var bytesSinceTick = 0;

      try {
        await for (final chunk in resp.data!.stream) {
          if (token.isCancelled) break;
          sink.add(chunk);
          task.receivedBytes += chunk.length;
          bytesSinceTick += chunk.length;

          final now = DateTime.now();
          final dtMs = now.difference(lastUiTick).inMilliseconds;
          if (dtMs >= 300) {
            task.bytesPerSecond = bytesSinceTick / (dtMs / 1000.0);
            bytesSinceTick = 0;
            lastUiTick = now;
            notifyListeners();
          }
          if (now.difference(lastNotifTick).inSeconds >= 1) {
            lastNotifTick = now;
            unawaited(_syncForegroundNotification(task));
          }
          if (now.difference(lastPersistTick).inSeconds >= 3) {
            lastPersistTick = now;
            unawaited(_db.upsertDownload(task));
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (token.isCancelled) {
        task.bytesPerSecond = 0;
        if (task.status == DownloadStatus.downloading) {
          task.status = DownloadStatus.paused;
        }
        await _db.upsertDownload(task);
        notifyListeners();
        return;
      }

      // Guard against premature server disconnect before Content-Length reached
      if (task.totalBytes > 0 && task.receivedBytes < task.totalBytes) {
        if (retryAttempt < 3) {
          shouldRetry = true;
          task.errorMessage = 'Connection reset — resuming (${retryAttempt + 1}/3)...';
        } else {
          task.status = DownloadStatus.failed;
          task.errorMessage = 'Download stopped early (${Formatters.bytes(task.receivedBytes)} / ${Formatters.bytes(task.totalBytes)}). Tap Resume to continue.';
          await _db.upsertDownload(task);
        }
      } else {
        // Move completed .part to final destination
        final finalFile = File(task.filePath);
        if (await finalFile.exists()) {
          await finalFile.delete();
        }
        await partFile.rename(task.filePath);

        task.status = DownloadStatus.completed;
        task.totalBytes = task.receivedBytes;
        task.bytesPerSecond = 0;
        await _db.upsertDownload(task);
      }
    } on DioException catch (e) {
      task.bytesPerSecond = 0;
      if (CancelToken.isCancel(e)) {
        if (task.status == DownloadStatus.downloading) {
          task.status = DownloadStatus.paused;
        }
      } else if (retryAttempt < 3 && e.response?.statusCode == null) {
        shouldRetry = true;
        task.errorMessage = 'Network hiccup — resuming (${retryAttempt + 1}/3)...';
      } else {
        task.status = DownloadStatus.failed;
        task.errorMessage = e.response?.statusCode != null
            ? 'HTTP ${e.response!.statusCode}: ${e.response?.statusMessage ?? "Error"}'
            : (e.message ?? 'Download failed');
      }
      await _db.upsertDownload(task);
    } catch (e) {
      task.bytesPerSecond = 0;
      if (retryAttempt < 3) {
        shouldRetry = true;
        task.errorMessage = 'Interrupted — resuming (${retryAttempt + 1}/3)...';
      } else {
        task.status = DownloadStatus.failed;
        task.errorMessage = e.toString();
      }
      await _db.upsertDownload(task);
    } finally {
      _tokens.remove(task.id);
      if (shouldRetry) {
        notifyListeners();
        await Future<void>.delayed(Duration(seconds: 2 * (retryAttempt + 1)));
        if (task.status == DownloadStatus.downloading) {
          unawaited(_startTask(task, retryAttempt: retryAttempt + 1));
        }
      } else {
        notifyListeners();
        _pumpQueue();
      }
    }
  }

  DownloadTask? _find(String id) =>
      _tasks.where((t) => t.id == id).firstOrNull;
}
