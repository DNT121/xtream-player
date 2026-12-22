import 'package:intl/intl.dart';

class Formatters {
  static final _arabicRegex = RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]');

  static bool hasArabic(String text) => _arabicRegex.hasMatch(text);

  static String bytes(num bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var unitIdx = 0;
    while (value >= 1024 && unitIdx < units.length - 1) {
      value /= 1024;
      unitIdx++;
    }
    return '${value.toStringAsFixed(unitIdx == 0 ? 0 : 1)} ${units[unitIdx]}';
  }

  static String speed(double bytesPerSec) {
    if (bytesPerSec <= 0) return '0 KB/s';
    return '${bytes(bytesPerSec)}/s';
  }

  static String duration(Duration d) {
    final hours = d.inHours;
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$mins:$secs';
    return '$mins:$secs';
  }

  static String eta(int? seconds) {
    if (seconds == null || seconds <= 0) return '--';
    if (seconds < 60) return '${seconds}s';
    if (seconds < 3600) {
      final m = seconds ~/ 60;
      final s = seconds % 60;
      return '${m}m ${s}s';
    }
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    return '${h}h ${m}m';
  }

  static String date(DateTime? dt) {
    if (dt == null) return 'Unknown';
    return DateFormat('yyyy-MM-dd').format(dt.toLocal());
  }

  static String timeHm(DateTime dt) => DateFormat('HH:mm').format(dt.toLocal());

  static String sanitizeFilename(String input) {
    final cleaned = input
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'video';
    return cleaned.length > 120 ? cleaned.substring(0, 120).trim() : cleaned;
  }

  static String formatCount(int n) => NumberFormat.decimalPattern().format(n);
}
