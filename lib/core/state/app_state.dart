import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/media_models.dart';
import '../models/xtream_account.dart';
import '../services/category_organizer.dart';
import '../services/download_service.dart';
import '../services/epg_service.dart';
import '../services/local_db_service.dart';
import '../services/xtream_api_service.dart';

class AppState extends ChangeNotifier {
  AppState({
    XtreamApiService? api,
    LocalDbService? db,
    DownloadService? downloads,
    EpgService? epg,
  })  : api = api ?? XtreamApiService(),
        db = db ?? LocalDbService() {
    this.downloads = downloads ?? DownloadService(this.db);
    this.epg = epg ?? EpgService(this.api);
  }

  final XtreamApiService api;
  final LocalDbService db;
  late final DownloadService downloads;
  late final EpgService epg;

  SharedPreferences? _prefs;
  bool _initialized = false;
  bool _darkMode = true;
  bool _deduplicateVersions = true;
  bool _hideLiveDividers = false;
  bool _useSoftwareDecoding = false;
  bool _isPlayingLiveOrVod = false;
  String _subdlApiKey = '';
  String _wyzieApiKey = '';
  VoidCallback? _stopActivePlaybackCallback;

  List<XtreamAccount> _accounts = [];
  XtreamAccount? _activeAccount;
  CatalogSyncProgress _syncProgress = CatalogSyncProgress.idle;

  List<MediaCategory> _liveCategories = [];
  List<MediaCategory> _vodCategories = [];
  List<MediaCategory> _seriesCategories = [];
  List<CategoryGroup> _liveGroups = [];
  List<CategoryGroup> _vodGroups = [];
  List<CategoryGroup> _seriesGroups = [];
  List<String> _seriesTopGenres = [];
  Map<String, int> _catalogCounts = const {'live': 0, 'vod': 0, 'series': 0};
  DateTime? _lastSyncedAt;

  List<FavoriteEntry> _favorites = [];
  final Set<String> _favoriteKeys = {};
  List<HistoryEntry> _history = [];
  final Set<String> _collapsedGroups = {};
  int _selectedNavIndex = 0;

  bool get initialized => _initialized;
  bool get darkMode => _darkMode;
  bool get deduplicateVersions => _deduplicateVersions;
  bool get hideLiveDividers => _hideLiveDividers;
  bool get useSoftwareDecoding => _useSoftwareDecoding;
  bool get isPlayingMedia => _isPlayingLiveOrVod;
  String get subdlApiKey => _subdlApiKey;
  String get wyzieApiKey => _wyzieApiKey;
  List<XtreamAccount> get accounts => List.unmodifiable(_accounts);
  XtreamAccount? get activeAccount => _activeAccount;
  CatalogSyncProgress get syncProgress => _syncProgress;
  bool get isLoggedIn => _activeAccount != null;

  List<MediaCategory> get liveCategories => _liveCategories;
  List<MediaCategory> get vodCategories => _vodCategories;
  List<MediaCategory> get seriesCategories => _seriesCategories;
  List<CategoryGroup> get liveGroups => _liveGroups;
  List<CategoryGroup> get vodGroups => _vodGroups;
  List<CategoryGroup> get seriesGroups => _seriesGroups;
  List<String> get seriesTopGenres => _seriesTopGenres;
  Map<String, int> get catalogCounts => _catalogCounts;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  List<FavoriteEntry> get favorites => List.unmodifiable(_favorites);
  List<HistoryEntry> get history => List.unmodifiable(_history);
  int get selectedNavIndex => _selectedNavIndex;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _darkMode = _prefs?.getBool('dark_mode') ?? true;
    _deduplicateVersions = _prefs?.getBool('dedup_versions') ?? true;
    _hideLiveDividers = _prefs?.getBool('hide_live_dividers') ?? false;
    _useSoftwareDecoding = _prefs?.getBool('use_sw_decoding') ?? false;
    _subdlApiKey = _prefs?.getString('subdl_api_key') ?? '';
    _wyzieApiKey = _prefs?.getString('wyzie_api_key') ?? '';

    final collapsed = _prefs?.getStringList('collapsed_groups') ?? [];
    _collapsedGroups.addAll(collapsed);

    final rawAccounts = _prefs?.getString('xtream_accounts');
    if (rawAccounts != null && rawAccounts.isNotEmpty) {
      try {
        _accounts = XtreamAccount.decodeList(rawAccounts);
      } catch (_) {}
    }

    final savedDir = _prefs?.getString('download_dir');
    final defaultDir = (savedDir != null && savedDir.isNotEmpty)
        ? savedDir
        : await _defaultDownloadDir();

    await downloads.init(defaultDir: defaultDir, maxConcurrent: 1);

    final lastAccountId = _prefs?.getString('active_account_id');
    if (lastAccountId != null) {
      _activeAccount =
          _accounts.where((a) => a.id == lastAccountId).firstOrNull;
    }

    if (_activeAccount != null) {
      downloads.setMaxConcurrent(
        _prefs?.getInt('max_concurrent_dl') ??
            _activeAccount!.maxConnections.clamp(1, 3),
      );
      await _loadLocalState(_activeAccount!.id);
    }

    _initialized = true;
    notifyListeners();
  }

  Future<String> _defaultDownloadDir() async {
    try {
      if (Platform.isAndroid) {
        final ext = await getExternalStorageDirectory();
        if (ext != null) return p.join(ext.path, 'XtreamDownloads');
      } else {
        final dl = await getDownloadsDirectory();
        if (dl != null) return p.join(dl.path, 'XtreamDownloads');
      }
    } catch (_) {}
    final docs = await getApplicationDocumentsDirectory();
    return p.join(docs.path, 'XtreamDownloads');
  }

  void setSelectedNavIndex(int idx) {
    if (_selectedNavIndex == idx) return;
    _selectedNavIndex = idx;
    notifyListeners();
  }

  void dismissSyncError() {
    if (_syncProgress.error != null) {
      _syncProgress = CatalogSyncProgress.idle;
      notifyListeners();
    }
  }

  void registerActivePlayback({VoidCallback? onStop}) {
    _isPlayingLiveOrVod = true;
    _stopActivePlaybackCallback = onStop;
  }

  void clearActivePlayback() {
    _isPlayingLiveOrVod = false;
    _stopActivePlaybackCallback = null;
  }

  void stopActivePlayback() {
    _stopActivePlaybackCallback?.call();
    _isPlayingLiveOrVod = false;
    _stopActivePlaybackCallback = null;
  }

  Future<void> login({
    required String serverUrl,
    required String username,
    required String password,
    String? accountName,
  }) async {
    final account = await api.authenticate(
      rawUrl: serverUrl,
      username: username,
      password: password,
      displayName: accountName,
    );
    await _saveOrSwitchAccount(account, forceSync: true);
  }

  Future<void> switchAccount(XtreamAccount account) async {
    await _saveOrSwitchAccount(account, forceSync: false);
  }

  Future<void> _saveOrSwitchAccount(
    XtreamAccount account, {
    required bool forceSync,
  }) async {
    final idx = _accounts.indexWhere((a) => a.id == account.id);
    if (idx >= 0) {
      _accounts[idx] = account;
    } else {
      _accounts.add(account);
    }
    _activeAccount = account;
    await _prefs?.setString(
      'xtream_accounts',
      XtreamAccount.encodeList(_accounts),
    );
    await _prefs?.setString('active_account_id', account.id);
    downloads.setMaxConcurrent(
      _prefs?.getInt('max_concurrent_dl') ?? account.maxConnections.clamp(1, 3),
    );
    _selectedNavIndex = 0;

    final hasCache = await db.hasCatalog(account.id);
    notifyListeners();

    if (forceSync || !hasCache) {
      await syncCatalog();
    } else {
      await _loadLocalState(account.id);
    }
  }

  Future<void> removeSavedAccount(String accountId) async {
    _accounts.removeWhere((a) => a.id == accountId);
    await _prefs?.setString(
      'xtream_accounts',
      XtreamAccount.encodeList(_accounts),
    );
    if (_activeAccount?.id == accountId) {
      await logout();
    } else {
      notifyListeners();
    }
  }

  Future<void> logout() async {
    stopActivePlayback();
    _activeAccount = null;
    await _prefs?.remove('active_account_id');
    _liveCategories = [];
    _vodCategories = [];
    _seriesCategories = [];
    _liveGroups = [];
    _vodGroups = [];
    _seriesGroups = [];
    _favorites = [];
    _favoriteKeys.clear();
    _history = [];
    _syncProgress = CatalogSyncProgress.idle;
    notifyListeners();
  }

  Future<void> syncCatalog({bool refreshXmltv = false}) async {
    final account = _activeAccount;
    if (account == null || _syncProgress.isSyncing) return;

    void report(String stage, double progress) {
      _syncProgress = CatalogSyncProgress(stage: stage, progress: progress);
      notifyListeners();
    }

    try {
      report('Fetching live TV categories...', 0.08);
      final liveCats = await api.fetchCategories(account, MediaType.live);
      report('Fetching live channels...', 0.22);
      final liveStreams = await api.fetchLiveStreams(account);
      final liveCounts = <String, int>{};
      for (final ch in liveStreams) {
        if (!ch.isDivider) {
          liveCounts[ch.categoryId] = (liveCounts[ch.categoryId] ?? 0) + 1;
        }
      }
      await db.replaceCategories(account.id, MediaType.live, liveCats, liveCounts);
      await db.replaceLiveChannels(account.id, liveStreams);

      report('Fetching movie categories...', 0.42);
      final vodCats = await api.fetchCategories(account, MediaType.vod);
      report('Fetching VOD library...', 0.56);
      final vodStreams = await api.fetchVodStreams(account);
      final vodCounts = <String, int>{};
      for (final v in vodStreams) {
        vodCounts[v.categoryId] = (vodCounts[v.categoryId] ?? 0) + 1;
      }
      await db.replaceCategories(account.id, MediaType.vod, vodCats, vodCounts);
      await db.replaceVodStreams(account.id, vodStreams);

      report('Fetching series categories...', 0.74);
      final seriesCats = await api.fetchCategories(account, MediaType.series);
      report('Fetching series catalog...', 0.85);
      final seriesItems = await api.fetchSeries(account);
      final seriesCounts = <String, int>{};
      for (final s in seriesItems) {
        seriesCounts[s.categoryId] = (seriesCounts[s.categoryId] ?? 0) + 1;
      }
      await db.replaceCategories(account.id, MediaType.series, seriesCats, seriesCounts);
      await db.replaceSeries(account.id, seriesItems);

      final now = DateTime.now();
      _lastSyncedAt = now;
      await _prefs?.setString('last_sync_${account.id}', now.toIso8601String());

      report('Organizing catalog...', 0.96);
      await _loadLocalState(account.id);

      if (refreshXmltv) {
        report('Downloading XMLTV EPG...', 0.98);
        try {
          await epg.refreshXmltv(account);
        } catch (_) {}
      }

      _syncProgress = CatalogSyncProgress.idle;
      notifyListeners();
    } catch (e) {
      _syncProgress = CatalogSyncProgress(
        stage: 'Sync failed',
        progress: 0,
        isSyncing: false,
        error: e.toString(),
      );
      notifyListeners();
    }
  }

  Future<void> _loadLocalState(String accountId) async {
    _liveCategories = await db.getCategories(accountId, MediaType.live);
    _vodCategories = await db.getCategories(accountId, MediaType.vod);
    _seriesCategories = await db.getCategories(accountId, MediaType.series);

    _liveGroups = CategoryOrganizer.organizeLive(_liveCategories);
    _vodGroups = CategoryOrganizer.organizeVod(_vodCategories);
    _seriesGroups = CategoryOrganizer.organizeSeries(_seriesCategories);
    _seriesTopGenres = await db.getTopSeriesGenres(accountId);
    _catalogCounts = await db.getCatalogCounts(accountId);

    _favorites = await db.getFavorites(accountId);
    _favoriteKeys
      ..clear()
      ..addAll(_favorites.map((f) => f.key));
    _history = await db.getHistory(accountId);

    final lastSyncRaw = _prefs?.getString('last_sync_$accountId');
    _lastSyncedAt = lastSyncRaw != null ? DateTime.tryParse(lastSyncRaw) : null;

    await epg.loadCachedXmltvIfAvailable(accountId);
    notifyListeners();
  }

  Future<void> refreshXmltvGuide() async {
    final account = _activeAccount;
    if (account == null) return;
    await epg.refreshXmltv(account);
    notifyListeners();
  }

  bool isFavorite(String key) => _favoriteKeys.contains(key);

  Future<void> toggleFavorite({
    required String key,
    required MediaType type,
    required String itemId,
    required String title,
    String? posterUrl,
    String? subtitle,
  }) async {
    final account = _activeAccount;
    if (account == null) return;
    if (_favoriteKeys.contains(key)) {
      _favoriteKeys.remove(key);
      _favorites.removeWhere((f) => f.key == key);
      await db.removeFavorite(account.id, key);
    } else {
      final entry = FavoriteEntry(
        key: key,
        type: type,
        itemId: itemId,
        title: title,
        posterUrl: posterUrl,
        subtitle: subtitle,
        addedAt: DateTime.now(),
      );
      _favoriteKeys.add(key);
      _favorites.insert(0, entry);
      await db.upsertFavorite(account.id, entry);
    }
    notifyListeners();
  }

  Future<void> recordHistory(HistoryEntry entry) async {
    final account = _activeAccount;
    if (account == null) return;
    _history.removeWhere((h) => h.key == entry.key);
    _history.insert(0, entry);
    if (_history.length > 100) {
      _history = _history.sublist(0, 100);
    }
    await db.upsertHistory(account.id, entry);
    notifyListeners();
  }

  HistoryEntry? getHistoryForKey(String key) =>
      _history.where((h) => h.key == key).firstOrNull;

  Future<void> clearWatchHistory() async {
    final account = _activeAccount;
    if (account == null) return;
    _history.clear();
    await db.clearHistory(account.id);
    notifyListeners();
  }

  bool isGroupCollapsed(String scopeAndId) => _collapsedGroups.contains(scopeAndId);

  void toggleGroupCollapsed(String scopeAndId) {
    if (!_collapsedGroups.remove(scopeAndId)) {
      _collapsedGroups.add(scopeAndId);
    }
    _prefs?.setStringList('collapsed_groups', _collapsedGroups.toList());
    notifyListeners();
  }

  void setAllGroupsCollapsed(String scope, List<CategoryGroup> groups, bool collapsed) {
    for (final g in groups) {
      final k = '${scope}_${g.id}';
      if (collapsed) {
        _collapsedGroups.add(k);
      } else {
        _collapsedGroups.remove(k);
      }
    }
    _prefs?.setStringList('collapsed_groups', _collapsedGroups.toList());
    notifyListeners();
  }

  Future<void> setDarkMode(bool value) async {
    _darkMode = value;
    await _prefs?.setBool('dark_mode', value);
    notifyListeners();
  }

  Future<void> setDeduplicateVersions(bool value) async {
    _deduplicateVersions = value;
    await _prefs?.setBool('dedup_versions', value);
    notifyListeners();
  }

  Future<void> setHideLiveDividers(bool value) async {
    _hideLiveDividers = value;
    await _prefs?.setBool('hide_live_dividers', value);
    notifyListeners();
  }

  Future<void> setUseSoftwareDecoding(bool value) async {
    _useSoftwareDecoding = value;
    await _prefs?.setBool('use_sw_decoding', value);
    notifyListeners();
  }

  Future<void> setSubdlApiKey(String key) async {
    _subdlApiKey = key.trim();
    await _prefs?.setString('subdl_api_key', _subdlApiKey);
    notifyListeners();
  }

  Future<void> setWyzieApiKey(String key) async {
    _wyzieApiKey = key.trim();
    await _prefs?.setString('wyzie_api_key', _wyzieApiKey);
    notifyListeners();
  }

  Future<void> setPreferredLiveFormat(String format) async {
    final account = _activeAccount;
    if (account == null) return;
    final updated = account.copyWith(preferredLiveFormat: format);
    _activeAccount = updated;
    final idx = _accounts.indexWhere((a) => a.id == updated.id);
    if (idx >= 0) _accounts[idx] = updated;
    await _prefs?.setString(
      'xtream_accounts',
      XtreamAccount.encodeList(_accounts),
    );
    notifyListeners();
  }

  Future<void> setDownloadDirectory(String dir) async {
    await Directory(dir).create(recursive: true);
    downloads.setDownloadDir(dir);
    await _prefs?.setString('download_dir', dir);
    notifyListeners();
  }

  Future<void> setMaxConcurrentDownloads(int value) async {
    downloads.setMaxConcurrent(value);
    await _prefs?.setInt('max_concurrent_dl', value);
    notifyListeners();
  }

  String exportCategoriesSummary() {
    return jsonEncode({
      'live_groups': _liveGroups.map((g) => g.label).toList(),
      'vod_groups': _vodGroups.map((g) => g.label).toList(),
      'series_groups': _seriesGroups.map((g) => g.label).toList(),
    });
  }
}
