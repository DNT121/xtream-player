import 'dart:io';

import 'package:flutter/services.dart';

class AndroidPlatformService {
  static const _channel = MethodChannel('xtream_player/android_platform');
  static bool? _isEmulatorCache;

  static Future<bool> isEmulator() async {
    if (!Platform.isAndroid) return false;
    if (_isEmulatorCache != null) return _isEmulatorCache!;
    try {
      final res = await _channel.invokeMethod<bool>('isEmulator');
      _isEmulatorCache = res ?? false;
      return _isEmulatorCache!;
    } catch (_) {
      return false;
    }
  }

  static Future<void> startDownloadService({
    required String title,
    required String detail,
    required int progress,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('startDownloadService', {
        'title': title,
        'detail': detail,
        'progress': progress,
      });
    } catch (_) {}
  }

  static Future<void> updateDownloadService({
    required String title,
    required String detail,
    required int progress,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('updateDownloadService', {
        'title': title,
        'detail': detail,
        'progress': progress,
      });
    } catch (_) {}
  }

  static Future<void> stopDownloadService() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopDownloadService');
    } catch (_) {}
  }

  static Future<bool> openFolder(String path) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openFolder', {'path': path});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}
