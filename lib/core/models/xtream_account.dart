import 'dart:convert';

class XtreamAccount {
  const XtreamAccount({
    required this.id,
    required this.name,
    required this.serverUrl,
    required this.username,
    required this.password,
    this.status = 'Unknown',
    this.isTrial = false,
    this.activeConnections = 0,
    this.maxConnections = 1,
    this.allowedOutputFormats = const ['m3u8', 'ts'],
    this.expiresAt,
    this.createdAt,
    this.serverTimezone,
    this.preferredLiveFormat = 'm3u8',
  });

  final String id;
  final String name;
  final String serverUrl; // normalized, no trailing slash
  final String username;
  final String password;
  final String status;
  final bool isTrial;
  final int activeConnections;
  final int maxConnections;
  final List<String> allowedOutputFormats;
  final DateTime? expiresAt;
  final DateTime? createdAt;
  final String? serverTimezone;
  final String preferredLiveFormat; // 'm3u8' or 'ts'

  bool get isExpired =>
      expiresAt != null && expiresAt!.isBefore(DateTime.now());

  bool get isSingleConnection => maxConnections <= 1;

  String liveStreamUrl(int streamId, {String? formatOverride}) {
    final fmt = (formatOverride ?? preferredLiveFormat).toLowerCase();
    return '$serverUrl/live/$username/$password/$streamId.$fmt';
  }

  String catchupUrl(
    int streamId, {
    required DateTime start,
    required int durationMinutes,
  }) {
    final y = start.year.toString().padLeft(4, '0');
    final mo = start.month.toString().padLeft(2, '0');
    final d = start.day.toString().padLeft(2, '0');
    final h = start.hour.toString().padLeft(2, '0');
    final mi = start.minute.toString().padLeft(2, '0');
    final startStr = '$y-$mo-$d:$h-$mi';
    return '$serverUrl/timeshift/$username/$password/$durationMinutes/$startStr/$streamId.ts';
  }

  String vodStreamUrl(int streamId, String extension) {
    final ext = extension.isEmpty ? 'mkv' : extension.toLowerCase();
    return '$serverUrl/movie/$username/$password/$streamId.$ext';
  }

  String seriesEpisodeUrl(String episodeId, String extension) {
    final ext = extension.isEmpty ? 'mkv' : extension.toLowerCase();
    return '$serverUrl/series/$username/$password/$episodeId.$ext';
  }

  String get xmltvUrl =>
      '$serverUrl/xmltv.php?username=${Uri.encodeQueryComponent(username)}&password=${Uri.encodeQueryComponent(password)}';

  String playerApiUrl({String? action, Map<String, String>? extraParams}) {
    final params = <String, String>{
      'username': username,
      'password': password,
      'action': ?action,
      ...?extraParams,
    };
    return Uri.parse('$serverUrl/player_api.php')
        .replace(queryParameters: params)
        .toString();
  }

  XtreamAccount copyWith({
    String? name,
    String? status,
    bool? isTrial,
    int? activeConnections,
    int? maxConnections,
    List<String>? allowedOutputFormats,
    DateTime? expiresAt,
    DateTime? createdAt,
    String? serverTimezone,
    String? preferredLiveFormat,
  }) {
    return XtreamAccount(
      id: id,
      name: name ?? this.name,
      serverUrl: serverUrl,
      username: username,
      password: password,
      status: status ?? this.status,
      isTrial: isTrial ?? this.isTrial,
      activeConnections: activeConnections ?? this.activeConnections,
      maxConnections: maxConnections ?? this.maxConnections,
      allowedOutputFormats: allowedOutputFormats ?? this.allowedOutputFormats,
      expiresAt: expiresAt ?? this.expiresAt,
      createdAt: createdAt ?? this.createdAt,
      serverTimezone: serverTimezone ?? this.serverTimezone,
      preferredLiveFormat: preferredLiveFormat ?? this.preferredLiveFormat,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'serverUrl': serverUrl,
        'username': username,
        'password': password,
        'status': status,
        'isTrial': isTrial,
        'activeConnections': activeConnections,
        'maxConnections': maxConnections,
        'allowedOutputFormats': allowedOutputFormats,
        'expiresAt': expiresAt?.toIso8601String(),
        'createdAt': createdAt?.toIso8601String(),
        'serverTimezone': serverTimezone,
        'preferredLiveFormat': preferredLiveFormat,
      };

  factory XtreamAccount.fromJson(Map<String, dynamic> json) {
    return XtreamAccount(
      id: json['id'] as String,
      name: (json['name'] as String?) ?? 'My IPTV',
      serverUrl: json['serverUrl'] as String,
      username: json['username'] as String,
      password: json['password'] as String,
      status: (json['status'] as String?) ?? 'Active',
      isTrial: (json['isTrial'] as bool?) ?? false,
      activeConnections: (json['activeConnections'] as int?) ?? 0,
      maxConnections: (json['maxConnections'] as int?) ?? 1,
      allowedOutputFormats: ((json['allowedOutputFormats'] as List?) ?? ['m3u8', 'ts'])
          .map((e) => e.toString())
          .toList(),
      expiresAt: json['expiresAt'] != null
          ? DateTime.tryParse(json['expiresAt'] as String)
          : null,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String)
          : null,
      serverTimezone: json['serverTimezone'] as String?,
      preferredLiveFormat: (json['preferredLiveFormat'] as String?) ?? 'm3u8',
    );
  }

  static String encodeList(List<XtreamAccount> accounts) =>
      jsonEncode(accounts.map((a) => a.toJson()).toList());

  static List<XtreamAccount> decodeList(String raw) {
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => XtreamAccount.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }
}
