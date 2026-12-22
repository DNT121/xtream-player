import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:xml/xml.dart';

import '../models/media_models.dart';
import '../models/xtream_account.dart';
import 'xtream_api_service.dart';

class EpgService {
  EpgService(this._api);

  final XtreamApiService _api;
  final Map<String, List<EpgEntry>> _xmltvByChannel = {};
  final Map<int, List<EpgEntry>> _shortEpgCache = {};
  final Map<int, DateTime> _shortEpgFetchedAt = {};
  bool _isXmltvLoaded = false;

  bool get isXmltvLoaded => _isXmltvLoaded;
  int get loadedChannelCount => _xmltvByChannel.length;

  EpgEntry? currentProgramme(LiveChannel channel) {
    final list = _lookup(channel);
    final now = DateTime.now();
    for (final e in list) {
      if (!now.isBefore(e.start) && now.isBefore(e.end)) return e;
    }
    return null;
  }

  EpgEntry? nextProgramme(LiveChannel channel) {
    final list = _lookup(channel);
    final now = DateTime.now();
    for (final e in list) {
      if (e.start.isAfter(now)) return e;
    }
    return null;
  }

  Future<List<EpgEntry>> getGuideForChannel(
    XtreamAccount account,
    LiveChannel channel, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = _shortEpgCache[channel.streamId];
      final fetched = _shortEpgFetchedAt[channel.streamId];
      if (cached != null &&
          fetched != null &&
          DateTime.now().difference(fetched) < const Duration(minutes: 15)) {
        return cached;
      }
      if (channel.epgChannelId != null &&
          _xmltvByChannel.containsKey(channel.epgChannelId!)) {
        return _xmltvByChannel[channel.epgChannelId!]!;
      }
    }

    final liveEpg = await _api.fetchShortEpg(account, channel.streamId, limit: 16);
    _shortEpgCache[channel.streamId] = liveEpg;
    _shortEpgFetchedAt[channel.streamId] = DateTime.now();
    return liveEpg;
  }

  /// Downloads XMLTV in full and parses relevant upcoming/current programmes
  /// off the UI thread.
  Future<void> refreshXmltv(XtreamAccount account) async {
    final dir = await getApplicationSupportDirectory();
    final path = p.join(dir.path, 'epg_${account.id}.xml');
    await _api.downloadXmltv(account, path);
    final parsed = await compute(_parseXmltvFile, path);
    _xmltvByChannel
      ..clear()
      ..addAll(parsed);
    _isXmltvLoaded = true;
  }

  Future<void> loadCachedXmltvIfAvailable(String accountId) async {
    final dir = await getApplicationSupportDirectory();
    final file = File(p.join(dir.path, 'epg_$accountId.xml'));
    if (!await file.exists()) return;
    final age = DateTime.now().difference(await file.lastModified());
    if (age > const Duration(hours: 24)) return;
    try {
      final parsed = await compute(_parseXmltvFile, file.path);
      _xmltvByChannel
        ..clear()
        ..addAll(parsed);
      _isXmltvLoaded = parsed.isNotEmpty;
    } catch (_) {}
  }

  List<EpgEntry> _lookup(LiveChannel channel) {
    final short = _shortEpgCache[channel.streamId];
    if (short != null && short.isNotEmpty) return short;
    final id = channel.epgChannelId;
    if (id != null && _xmltvByChannel.containsKey(id)) {
      return _xmltvByChannel[id]!;
    }
    return const [];
  }

  static Map<String, List<EpgEntry>> _parseXmltvFile(String filePath) {
    final result = <String, List<EpgEntry>>{};
    final file = File(filePath);
    if (!file.existsSync()) return result;

    // Guard against absurdly huge XMLTV dumps (>120 MB) to stay responsive
    if (file.lengthSync() > 120 * 1024 * 1024) return result;

    final raw = file.readAsStringSync();
    final doc = XmlDocument.parse(raw);
    final windowStart = DateTime.now().subtract(const Duration(hours: 2));
    final windowEnd = DateTime.now().add(const Duration(hours: 24));

    for (final prog in doc.findAllElements('programme')) {
      final ch = prog.getAttribute('channel')?.trim() ?? '';
      if (ch.isEmpty) continue;
      final start = _parseXmltvDate(prog.getAttribute('start'));
      final end = _parseXmltvDate(prog.getAttribute('stop'));
      if (start == null || end == null) continue;
      if (end.isBefore(windowStart) || start.isAfter(windowEnd)) continue;

      final title = prog.getElement('title')?.innerText.trim() ?? '';
      if (title.isEmpty) continue;
      final desc = prog.getElement('desc')?.innerText.trim();

      result.putIfAbsent(ch, () => []).add(EpgEntry(
            channelId: ch,
            title: title,
            description: (desc?.isNotEmpty ?? false) ? desc : null,
            start: start,
            end: end,
          ));
    }

    for (final list in result.values) {
      list.sort((a, b) => a.start.compareTo(b.start));
    }
    return result;
  }

  static DateTime? _parseXmltvDate(String? raw) {
    if (raw == null || raw.length < 14) return null;
    final y = int.tryParse(raw.substring(0, 4));
    final mo = int.tryParse(raw.substring(4, 6));
    final d = int.tryParse(raw.substring(6, 8));
    final h = int.tryParse(raw.substring(8, 10));
    final mi = int.tryParse(raw.substring(10, 12));
    final s = int.tryParse(raw.substring(12, 14));
    if (y == null || mo == null || d == null || h == null || mi == null || s == null) {
      return null;
    }

    final offsetMatch = RegExp(r'([+-])(\d{2})(\d{2})').firstMatch(raw);
    if (offsetMatch != null) {
      final sign = offsetMatch.group(1) == '-' ? -1 : 1;
      final oh = int.parse(offsetMatch.group(2)!);
      final om = int.parse(offsetMatch.group(3)!);
      final offset = Duration(hours: oh, minutes: om) * sign;
      return DateTime.utc(y, mo, d, h, mi, s).subtract(offset).toLocal();
    }
    return DateTime.utc(y, mo, d, h, mi, s).toLocal();
  }
}
