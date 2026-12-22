import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../../core/models/media_models.dart';
import '../../core/state/app_state.dart';
import '../../core/services/android_platform_service.dart';
import '../../core/services/subtitle_service.dart';
import '../../core/utils/formatters.dart';

class PlaybackQueueItem {
  const PlaybackQueueItem({
    required this.title,
    required this.url,
    required this.historyKey,
    required this.itemId,
    required this.type,
    this.subtitle,
    this.posterUrl,
    this.containerExtension,
    this.seriesId,
    this.seasonNum,
    this.episodeNum,
    this.tmdbId,
    this.year,
    this.resumeFromSeconds = 0,
  });

  final String title;
  final String url;
  final String historyKey;
  final String itemId;
  final MediaType type;
  final String? subtitle;
  final String? posterUrl;
  final String? containerExtension;
  final int? seriesId;
  final int? seasonNum;
  final int? episodeNum;
  final String? tmdbId;
  final int? year;
  final int resumeFromSeconds;

  PlaybackQueueItem copyWithUrl(String newUrl, {String? newSubtitle}) {
    return PlaybackQueueItem(
      title: title,
      url: newUrl,
      historyKey: historyKey,
      itemId: itemId,
      type: type,
      subtitle: newSubtitle ?? subtitle,
      posterUrl: posterUrl,
      containerExtension: containerExtension,
      seriesId: seriesId,
      seasonNum: seasonNum,
      episodeNum: episodeNum,
      tmdbId: tmdbId,
      year: year,
      resumeFromSeconds: resumeFromSeconds,
    );
  }
}

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.item,
    this.playlist = const [],
    this.initialIndex = 0,
  });

  final PlaybackQueueItem item;
  final List<PlaybackQueueItem> playlist;
  final int initialIndex;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late Player _player;
  late VideoController _controller;
  final FocusNode _focusNode = FocusNode();

  late List<PlaybackQueueItem> _queue;
  late int _currentIndex;
  PlaybackQueueItem get _current => _queue[_currentIndex];

  bool _useSoftwareDecoding = false;
  bool _isAndroidEmulator = false;
  bool _playerReady = false;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = true;
  bool _buffering = true;
  bool _stalledHint = false;
  double _volume = 100;
  double _rate = 1.0;
  String? _error;
  bool _showControls = true;
  bool _isFullscreen = false;
  BoxFit _videoFit = BoxFit.contain;
  bool _seekedInitial = false;
  String _liveFormat = 'm3u8';
  double _subDelaySecs = 0.0;
  final SubtitleService _subtitleService = SubtitleService();

  Tracks _tracks = const Tracks();
  Track _activeTrack = const Track();

  Timer? _hideTimer;
  Timer? _stallTimer;
  Timer? _progressSaveTimer;
  Timer? _nextCountdownTimer;
  int? _nextCountdownSecs;

  final List<StreamSubscription<dynamic>> _subs = [];
  AppState? _appState;

  @override
  void initState() {
    super.initState();
    _queue = List<PlaybackQueueItem>.from(
      widget.playlist.isNotEmpty ? widget.playlist : [widget.item],
    );
    _currentIndex = widget.initialIndex.clamp(0, _queue.length - 1);
    _appState = context.read<AppState>();
    _useSoftwareDecoding = _appState!.useSoftwareDecoding;
    _liveFormat = _current.url.toLowerCase().endsWith('.ts')
        ? 'ts'
        : (_appState?.activeAccount?.preferredLiveFormat ?? 'm3u8');

    _initPlayer();
    _appState?.registerActivePlayback(onStop: () {
      _player.stop();
      if (mounted) Navigator.of(context).maybePop();
    });

    _progressSaveTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _persistProgress(),
    );
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    _scheduleHideControls();
  }

  Future<void> _initPlayer({int? seekToSeconds}) async {
    _isAndroidEmulator = await AndroidPlatformService.isEmulator();

    final isLiveInit = _current.type == MediaType.live;
    _player = Player(
      configuration: PlayerConfiguration(
        // Use a lighter 8 MB buffer for Live TV so streams start in 1-2s
        // instead of stalling trying to fill 32 MB before the first frame.
        bufferSize: isLiveInit ? 8 * 1024 * 1024 : 32 * 1024 * 1024,
      ),
    );

    // On Android API 34+ emulators (gfxstream/ANGLE), libmpv's default gpu VO
    // fails with EGL_BAD_ATTRIBUTE (0x3004), giving audio/subs with black video.
    // Using mediacodec_embed renders directly to the Surface, bypassing EGL.
    // androidAttachSurfaceAfterVideoParameters MUST be false so WinID is bound
    // before mpv initializes vo_mediacodec_embed (avoids assertion WinID != 0).
    final VideoControllerConfiguration vcConfig;
    if (_isAndroidEmulator && !_useSoftwareDecoding) {
      vcConfig = const VideoControllerConfiguration(
        vo: 'mediacodec_embed',
        hwdec: 'mediacodec',
        enableHardwareAcceleration: true,
        androidAttachSurfaceAfterVideoParameters: false,
      );
    } else if (_useSoftwareDecoding) {
      vcConfig = const VideoControllerConfiguration(
        vo: 'gpu',
        hwdec: 'no',
        enableHardwareAcceleration: false,
      );
    } else {
      vcConfig = const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
      );
    }

    _controller = VideoController(_player, configuration: vcConfig);

    // Tune mpv for Xtream Live TV compatibility (standard User-Agent, fast
    // probing, automatic reconnect) & avoid manual vo=mediacodec_embed before WinID.
    if (_player.platform is NativePlayer) {
      final np = _player.platform as NativePlayer;
      await np.setProperty('user-agent', 'VLC/3.0.20 LibVLC/3.0.20');
      await np.setProperty('network-timeout', '15');
      // Help Arabic subtitles encoded in Windows-1256 display cleanly
      await np.setProperty('sub-codepage', 'auto');
      if (isLiveInit) {
        await np.setProperty('demuxer-lavf-probesize', '1000000');
        await np.setProperty('demuxer-lavf-analyzeduration', '2');
        await np.setProperty('demuxer-readahead-secs', '6');
        await np.setProperty('cache-secs', '6');
        await np.setProperty(
          'demuxer-lavf-o',
          'reconnect=1,reconnect_streamed=1,reconnect_delay_max=3',
        );
      }
      if (!(_isAndroidEmulator && !_useSoftwareDecoding)) {
        await np.setProperty('hwdec', _useSoftwareDecoding ? 'no' : 'auto-safe');
      }
    }

    _subs.add(_player.stream.position.listen((p) {
      if (mounted) {
        final clearBuffering = _buffering && p > _position && p > Duration.zero;
        setState(() {
          _position = p;
          if (clearBuffering) {
            _buffering = false;
            _stalledHint = false;
          }
        });
        if (clearBuffering) _stallTimer?.cancel();
      }
      final target = seekToSeconds ?? _current.resumeFromSeconds;
      if (!_seekedInitial && target > 15 && _duration.inSeconds > 30) {
        _seekedInitial = true;
        _player.seek(Duration(seconds: target));
      }
    }));
    _subs.add(_player.stream.duration.listen((d) {
      if (mounted) setState(() => _duration = d);
    }));
    _subs.add(_player.stream.playing.listen((p) {
      if (mounted) setState(() => _playing = p);
    }));
    _subs.add(_player.stream.buffering.listen((b) {
      if (mounted) setState(() => _buffering = b);
    }));
    _subs.add(_player.stream.volume.listen((v) {
      if (mounted) setState(() => _volume = v);
    }));
    _subs.add(_player.stream.tracks.listen((t) {
      if (mounted) setState(() => _tracks = t);
    }));
    _subs.add(_player.stream.track.listen((t) {
      if (mounted) setState(() => _activeTrack = t);
    }));
    _subs.add(_player.stream.error.listen((e) {
      if (mounted && e.isNotEmpty) setState(() => _error = e);
    }));
    _subs.add(_player.stream.completed.listen((done) {
      if (done && mounted) _onTrackCompleted();
    }));

    if (mounted) setState(() => _playerReady = true);
    if (_isAndroidEmulator && !_useSoftwareDecoding) {
      // Wait for Video widget to mount and bind Android Surface (WinID != 0)
      await _controller.platform.future;
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (!mounted) return;
    await _openCurrent();
  }

  Future<void> _toggleDecoder() async {
    final savedPos = _position.inSeconds;
    final nextSw = !_useSoftwareDecoding;
    await _appState?.setUseSoftwareDecoding(nextSw);

    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _player.dispose();

    if (!mounted) return;
    setState(() {
      _useSoftwareDecoding = nextSw;
      _playerReady = false;
      _seekedInitial = false;
    });
    await _initPlayer(seekToSeconds: savedPos);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextSw
                ? 'Switched to Software Decoding (SW)'
                : 'Switched to Hardware Decoding (HW)',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  bool _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    // Ignore global keys if a modal sheet (Audio/Subtitle picker) is open on top
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final isLive = _current.type == MediaType.live;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      if (_isFullscreen) {
        _toggleFullscreen();
      } else {
        Navigator.of(context).maybePop();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.keyF || key == LogicalKeyboardKey.f11) {
      _toggleFullscreen();
      return true;
    }
    if (key == LogicalKeyboardKey.space) {
      _player.playOrPause();
      _pokeControls();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight && !isLive) {
      _player.seek(_position + const Duration(seconds: 10));
      _pokeControls();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft && !isLive) {
      final target = _position - const Duration(seconds: 10);
      _player.seek(target.isNegative ? Duration.zero : target);
      _pokeControls();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      final next = (_volume + 5).clamp(0.0, 100.0);
      _player.setVolume(next);
      setState(() => _volume = next);
      _pokeControls();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      final next = (_volume - 5).clamp(0.0, 100.0);
      _player.setVolume(next);
      setState(() => _volume = next);
      _pokeControls();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    _focusNode.dispose();
    if (_isFullscreen) {
      if (Platform.isAndroid || Platform.isIOS) {
        unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
        unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
      } else {
        unawaited(defaultExitNativeFullscreen());
      }
    }
    _persistProgress();
    _appState?.clearActivePlayback();
    _hideTimer?.cancel();
    _stallTimer?.cancel();
    _progressSaveTimer?.cancel();
    _nextCountdownTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  Future<void> _switchLiveFormat(String fmt) async {
    final account = _appState?.activeAccount;
    if (account == null || _current.type != MediaType.live) return;
    final streamId = int.tryParse(_current.itemId);
    if (streamId == null) return;

    await _appState?.setPreferredLiveFormat(fmt);
    final newUrl = account.liveStreamUrl(streamId, formatOverride: fmt);
    if (!mounted) return;
    setState(() {
      _liveFormat = fmt;
      _queue[_currentIndex] = _current.copyWithUrl(newUrl);
      _stalledHint = false;
    });
    await _player.stop();
    await _openCurrent();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Switched Live TV format to ${fmt.toUpperCase()}'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _openCurrent() async {
    _cancelNextCountdown();
    _stallTimer?.cancel();
    setState(() {
      _error = null;
      _buffering = true;
      _stalledHint = false;
      _position = Duration.zero;
      _duration = Duration.zero;
      _seekedInitial = false;
    });
    await _player.open(
      Media(
        _current.url,
        httpHeaders: const {'User-Agent': 'VLC/3.0.20 LibVLC/3.0.20'},
      ),
    );
    // Auto-load any sidecar subtitle saved alongside a local downloaded video
    if (!_current.url.toLowerCase().startsWith('http')) {
      final sidecars = SubtitleService.findSidecarSubtitles(_current.url);
      if (sidecars.isNotEmpty) {
        final first = sidecars.first;
        final lower = first.toLowerCase();
        final lang = lower.contains('.ar.')
            ? 'ar'
            : (lower.contains('.it.') ? 'it' : null);
        final label = lang == 'ar'
            ? 'Arabic (Local)'
            : (lang == 'it' ? 'Italian (Local)' : 'Local Subtitle');
        await _player.setSubtitleTrack(
          SubtitleTrack.uri(first, title: label, language: lang),
        );
      }
    }
    if (_current.type == MediaType.live) {
      _stallTimer = Timer(const Duration(seconds: 10), () {
        if (mounted && _buffering && _position == Duration.zero) {
          setState(() {
            _stalledHint = true;
            _showControls = true;
          });
        }
      });
    }
    await _persistProgress();
  }

  Future<void> _persistProgress() async {
    final state = _appState;
    if (state == null || state.activeAccount == null) return;
    await state.recordHistory(HistoryEntry(
      key: _current.historyKey,
      type: _current.type,
      itemId: _current.itemId,
      title: _current.title,
      streamUrl: _current.url,
      posterUrl: _current.posterUrl,
      subtitle: _current.subtitle,
      watchedAt: DateTime.now(),
      positionSeconds: _position.inSeconds,
      durationSeconds: _duration.inSeconds,
      containerExtension: _current.containerExtension,
      seriesId: _current.seriesId,
      seasonNum: _current.seasonNum,
      episodeNum: _current.episodeNum,
    ));
  }

  void _onTrackCompleted() {
    if (_current.type == MediaType.live) return;
    if (_currentIndex + 1 >= _queue.length) return;
    setState(() => _nextCountdownSecs = 8);
    _nextCountdownTimer?.cancel();
    _nextCountdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final left = (_nextCountdownSecs ?? 1) - 1;
      if (left <= 0) {
        timer.cancel();
        _playNext();
      } else {
        setState(() => _nextCountdownSecs = left);
      }
    });
  }

  void _cancelNextCountdown() {
    _nextCountdownTimer?.cancel();
    _nextCountdownTimer = null;
    if (_nextCountdownSecs != null && mounted) {
      setState(() => _nextCountdownSecs = null);
    }
  }

  Future<void> _playNext() async {
    if (_currentIndex + 1 >= _queue.length) return;
    _persistProgress();
    await _player.stop();
    if (!mounted) return;
    setState(() => _currentIndex++);
    await _openCurrent();
  }

  Future<void> _playPrev() async {
    if (_currentIndex <= 0) return;
    _persistProgress();
    await _player.stop();
    if (!mounted) return;
    setState(() => _currentIndex--);
    await _openCurrent();
  }

  void _scheduleHideControls() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _playing && _nextCountdownSecs == null) {
        setState(() => _showControls = false);
      }
    });
  }

  void _pokeControls() {
    if (!_showControls) setState(() => _showControls = true);
    _scheduleHideControls();
  }

  Future<void> _adjustSubDelay(double delta) async {
    final next = delta == 0 ? 0.0 : double.parse((_subDelaySecs + delta).toStringAsFixed(1));
    _subDelaySecs = next;
    if (_player.platform is NativePlayer) {
      await (_player.platform as NativePlayer).setProperty('sub-delay', next.toString());
    }
    if (mounted) setState(() {});
  }

  Future<void> _importLocalSubtitle() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: 'Select Subtitle File (.srt, .ass, .vtt)',
      type: FileType.custom,
      allowedExtensions: const ['srt', 'ass', 'ssa', 'vtt'],
    );
    final path = result.firstOrNull?.path;
    if (path == null || path.isEmpty) return;

    await _player.setSubtitleTrack(
      SubtitleTrack.uri(
        path,
        title: 'Local: ${path.split(RegExp(r'[\\/]')).last}',
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Loaded external subtitle file.')),
      );
    }
  }

  void _showOnlineSubtitlesSheet() {
    final state = _appState ?? context.read<AppState>();
    var selectedLangs = <String>['ar', 'it'];
    var loading = false;
    var downloadingId = '';
    SubtitleSearchResult? searchResult;
    var hasSearched = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> runSearch() async {
            setSheetState(() {
              loading = true;
              hasSearched = true;
            });
            final subUpper = (_current.subtitle ?? '').toUpperCase();
            final targetQuality = subUpper.contains('4K')
                ? '4K'
                : (subUpper.contains('FHD')
                    ? 'FHD'
                    : (subUpper.contains('HD') ? 'HD' : null));
            final targetIsHevc = subUpper.contains('HEVC');

            final res = await _subtitleService.search(
              tmdbId: _current.tmdbId,
              title: _current.title,
              year: _current.year,
              isSeries: _current.type == MediaType.series,
              season: _current.seasonNum,
              episode: _current.episodeNum,
              languages: selectedLangs,
              subdlApiKey: state.subdlApiKey,
              wyzieApiKey: state.wyzieApiKey,
              targetQuality: targetQuality,
              targetIsHevc: targetIsHevc,
            );
            if (ctx.mounted) {
              setSheetState(() {
                searchResult = res;
                loading = false;
              });
            }
          }

          if (!hasSearched) {
            WidgetsBinding.instance.addPostFrameCallback((_) => runSearch());
          }

          final hasAnyKey =
              state.subdlApiKey.isNotEmpty || state.wyzieApiKey.isNotEmpty;

          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * 0.72,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.subtitles_rounded),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Online Subtitles (Arabic & Italian)',
                            style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Refresh search',
                          onPressed: loading ? null : runSearch,
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('AR + IT'),
                          selected: selectedLangs.length == 2,
                          onSelected: (_) {
                            setSheetState(() => selectedLangs = ['ar', 'it']);
                            runSearch();
                          },
                        ),
                        ChoiceChip(
                          label: const Text('Arabic (العربية)'),
                          selected: selectedLangs.length == 1 &&
                              selectedLangs.first == 'ar',
                          onSelected: (_) {
                            setSheetState(() => selectedLangs = ['ar']);
                            runSearch();
                          },
                        ),
                        ChoiceChip(
                          label: const Text('Italian (Italiano)'),
                          selected: selectedLangs.length == 1 &&
                              selectedLangs.first == 'it',
                          onSelected: (_) {
                            setSheetState(() => selectedLangs = ['it']);
                            runSearch();
                          },
                        ),
                      ],
                    ),
                    if (!hasAnyKey)
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.blueAccent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.blueAccent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Text(
                          'Using free OpenSubtitles (no API key needed). '
                          'Optional: add a SubDL or Wyzie key in Settings for more sources.',
                          style: TextStyle(fontSize: 11.5),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: loading
                          ? const Center(child: CircularProgressIndicator())
                          : (searchResult == null || searchResult!.items.isEmpty)
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Text(
                                        'No online subtitles found.',
                                        style: TextStyle(fontWeight: FontWeight.w600),
                                      ),
                                      if (searchResult?.errors.isNotEmpty == true)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 6),
                                          child: Text(
                                            searchResult!.errors.join('\n'),
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: Colors.redAccent,
                                            ),
                                          ),
                                        ),
                                      const SizedBox(height: 12),
                                      OutlinedButton.icon(
                                        onPressed: () {
                                          Navigator.pop(ctx);
                                          _importLocalSubtitle();
                                        },
                                        icon: const Icon(Icons.folder_open_rounded),
                                        label: const Text('Load Local .srt / .ass'),
                                      ),
                                    ],
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: searchResult!.items.length,
                                  separatorBuilder: (_, _) => const Divider(height: 1),
                                  itemBuilder: (_, idx) {
                                    final s = searchResult!.items[idx];
                                    final isDownloading = downloadingId == s.id;
                                    final rankColor = idx == 0
                                        ? const Color(0xFFD97706) // Gold
                                        : (idx == 1
                                            ? const Color(0xFF94A3B8) // Silver
                                            : (idx == 2
                                                ? const Color(0xFFB45309) // Bronze
                                                : Colors.white24));
                                    final dlLabel = s.downloadCount >= 1000
                                        ? '${(s.downloadCount / 1000).toStringAsFixed(s.downloadCount >= 10000 ? 0 : 1)}k DL'
                                        : (s.downloadCount > 0 ? '${s.downloadCount} DL' : null);

                                    return ListTile(
                                      contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 4,
                                      ),
                                      leading: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: rankColor.withValues(
                                                  alpha: idx < 3 ? 0.9 : 0.35),
                                              borderRadius: BorderRadius.circular(5),
                                            ),
                                            child: Text(
                                              '#${idx + 1}',
                                              style: const TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            s.language.toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w800,
                                              color: s.language == 'ar'
                                                  ? const Color(0xFF34D399)
                                                  : const Color(0xFF60A5FA),
                                            ),
                                          ),
                                        ],
                                      ),
                                      title: Text(
                                        s.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      subtitle: Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 5,
                                                vertical: 1,
                                              ),
                                              decoration: BoxDecoration(
                                                color: Theme.of(ctx)
                                                    .colorScheme
                                                    .primary
                                                    .withValues(alpha: 0.2),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                'Score ${s.rankScore.round()}',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: Theme.of(ctx)
                                                      .colorScheme
                                                      .primary,
                                                ),
                                              ),
                                            ),
                                            if (s.voteCount > 0 && s.ratingOutOf10 > 0)
                                              Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(Icons.star_rounded,
                                                      size: 13, color: Colors.amber),
                                                  Text(
                                                    ' ${s.ratingOutOf5.toStringAsFixed(1)} (${s.voteCount})',
                                                    style: const TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            if (dlLabel != null)
                                              Text(
                                                dlLabel,
                                                style: const TextStyle(fontSize: 10.5),
                                              ),
                                            if (s.isFeatured)
                                              const Text(
                                                '★ Featured',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF34D399),
                                                ),
                                              ),
                                            if (s.badCount > 0)
                                              Text(
                                                '⚠ ${s.badCount} bad',
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.redAccent,
                                                ),
                                              ),
                                            if (s.isHearingImpaired)
                                              const Text(
                                                'HI',
                                                style: TextStyle(fontSize: 10),
                                              ),
                                            Text(
                                              s.source,
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: Colors.white.withValues(alpha: 0.55),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      trailing: isDownloading
                                          ? const SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(Icons.download_rounded),
                                      onTap: isDownloading
                                          ? null
                                          : () async {
                                              setSheetState(
                                                  () => downloadingId = s.id);
                                              try {
                                                final localPath =
                                                    await _subtitleService
                                                        .downloadToLocal(
                                                  s,
                                                  season: _current.seasonNum,
                                                  episode: _current.episodeNum,
                                                );
                                                await _player.setSubtitleTrack(
                                                  SubtitleTrack.uri(
                                                    localPath,
                                                    title:
                                                        '${s.displayLanguage} (${s.source})',
                                                    language: s.language,
                                                  ),
                                                );
                                                if (ctx.mounted) {
                                                  Navigator.pop(ctx);
                                                }
                                                if (mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                        'Loaded ${s.displayLanguage} subtitle!',
                                                      ),
                                                    ),
                                                  );
                                                }
                                              } catch (e) {
                                                if (ctx.mounted) {
                                                  setSheetState(
                                                      () => downloadingId = '');
                                                  ScaffoldMessenger.of(ctx)
                                                      .showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                        'Failed to load subtitle: $e',
                                                      ),
                                                    ),
                                                  );
                                                }
                                              }
                                            },
                                    );
                                  },
                                ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showTrackSheet({required bool subtitles}) {
    final audioTracks = _tracks.audio;
    final subTracks = _tracks.subtitle;

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        subtitles ? 'Subtitle Tracks' : 'Audio Tracks',
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    if (subtitles && _current.type != MediaType.live) ...[
                      TextButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _importLocalSubtitle();
                        },
                        icon: const Icon(Icons.folder_open_rounded, size: 17),
                        label: const Text('File'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showOnlineSubtitlesSheet();
                        },
                        icon: const Icon(Icons.language_rounded, size: 17),
                        label: const Text('Online AR/IT'),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: subtitles
                        ? [
                            for (final t in subTracks)
                              ListTile(
                                leading: Icon(
                                  t.id == _activeTrack.subtitle.id
                                      ? Icons.check_circle_rounded
                                      : Icons.subtitles_outlined,
                                ),
                                title: Text(
                                  t.id == 'no'
                                      ? 'Off'
                                      : (t.title?.isNotEmpty == true
                                          ? t.title!
                                          : (t.language?.isNotEmpty == true
                                              ? t.language!.toUpperCase()
                                              : 'Track ${t.id}')),
                                ),
                                subtitle: t.language != null && t.title != null
                                    ? Text(t.language!.toUpperCase())
                                    : null,
                                onTap: () {
                                  _player.setSubtitleTrack(t);
                                  Navigator.pop(ctx);
                                },
                              ),
                          ]
                        : [
                            for (final t in audioTracks)
                              ListTile(
                                leading: Icon(
                                  t.id == _activeTrack.audio.id
                                      ? Icons.check_circle_rounded
                                      : Icons.audiotrack_rounded,
                                ),
                                title: Text(
                                  t.title?.isNotEmpty == true
                                      ? t.title!
                                      : (t.language?.isNotEmpty == true
                                          ? t.language!.toUpperCase()
                                          : 'Track ${t.id}'),
                                ),
                                subtitle: t.codec != null
                                    ? Text('${t.codec} ${t.channels ?? ""}'.trim())
                                    : null,
                                onTap: () {
                                  _player.setAudioTrack(t);
                                  Navigator.pop(ctx);
                                },
                              ),
                          ],
                  ),
                ),
                if (subtitles) ...[
                  const Divider(),
                  Row(
                    children: [
                      const Text('Sync Delay:', style: TextStyle(fontSize: 12.5)),
                      const Spacer(),
                      IconButton(
                        onPressed: () async {
                          await _adjustSubDelay(-0.5);
                          setSheetState(() {});
                        },
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                      ),
                      Text(
                        '${_subDelaySecs >= 0 ? "+" : ""}${_subDelaySecs.toStringAsFixed(1)}s',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      IconButton(
                        onPressed: () async {
                          await _adjustSubDelay(0.5);
                          setSheetState(() {});
                        },
                        icon: const Icon(Icons.add_circle_outline_rounded),
                      ),
                      TextButton(
                        onPressed: () async {
                          await _adjustSubDelay(0);
                          setSheetState(() {});
                        },
                        child: const Text('Reset'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _cycleSpeed() {
    const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
    final nextIdx = (speeds.indexOf(_rate) + 1) % speeds.length;
    final next = speeds[nextIdx];
    _player.setRate(next);
    setState(() => _rate = next);
  }

  void _cycleFit() {
    final next = switch (_videoFit) {
      BoxFit.contain => BoxFit.cover,
      BoxFit.cover => BoxFit.fill,
      _ => BoxFit.contain,
    };
    setState(() => _videoFit = next);
  }

  /// Toggles fullscreen directly WITHOUT pushing a separate media_kit Video
  /// route, so all controls, overlays, hover, and shortcuts stay alive.
  /// On Android/iOS, enters immersive landscape mode; on desktop, toggles
  /// native window fullscreen.
  Future<void> _toggleFullscreen() async {
    final entering = !_isFullscreen;
    setState(() {
      _isFullscreen = entering;
      _showControls = true;
    });
    if (Platform.isAndroid || Platform.isIOS) {
      if (entering) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      }
    } else {
      if (entering) {
        await defaultEnterNativeFullscreen();
      } else {
        await defaultExitNativeFullscreen();
      }
    }
    _scheduleHideControls();
  }

  Future<void> _exitPlayer() async {
    if (_isFullscreen) {
      if (Platform.isAndroid || Platform.isIOS) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      } else {
        await defaultExitNativeFullscreen();
      }
      if (mounted) setState(() => _isFullscreen = false);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isLive = _current.type == MediaType.live;
    final hasPrev = _currentIndex > 0;
    final hasNext = _currentIndex + 1 < _queue.length;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: MouseRegion(
          onHover: (_) => _pokeControls(),
          child: GestureDetector(
            onDoubleTap: _toggleFullscreen,
            onTap: () {
              setState(() => _showControls = !_showControls);
              if (_showControls) _scheduleHideControls();
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_playerReady)
                  Video(
                    controller: _controller,
                    controls: NoVideoControls,
                    fit: _videoFit,
                  ),
                  if (_buffering && _error == null)
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(color: Colors.white),
                          if (_stalledHint && isLive) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.white24),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Taking longer than expected on ${_liveFormat.toUpperCase()}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      FilledButton.tonal(
                                        onPressed: () => _switchLiveFormat(
                                          _liveFormat == 'm3u8' ? 'ts' : 'm3u8',
                                        ),
                                        child: Text(
                                          'Try ${_liveFormat == 'm3u8' ? 'TS' : 'HLS (m3u8)'}',
                                        ),
                                      ),
                                      OutlinedButton(
                                        onPressed: _openCurrent,
                                        child: const Text('Retry'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (_error != null)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(24),
                        constraints: const BoxConstraints(maxWidth: 420),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.redAccent),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline_rounded,
                                color: Colors.redAccent, size: 36),
                            const SizedBox(height: 10),
                            const Text(
                              'Playback Error',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                            ),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: _openCurrent,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  // Top Bar
                  AnimatedOpacity(
                    opacity: _showControls ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: IgnorePointer(
                      ignoring: !_showControls,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.black87, Colors.transparent],
                            ),
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                onPressed: _exitPlayer,
                                icon: const Icon(Icons.arrow_back_rounded,
                                    color: Colors.white),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _current.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 16,
                                      ),
                                    ),
                                    if (_current.subtitle != null)
                                      Text(
                                        _current.subtitle!,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (isLive)
                                InkWell(
                                  onTap: () => _switchLiveFormat(
                                    _liveFormat == 'm3u8' ? 'ts' : 'm3u8',
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    margin: const EdgeInsets.only(right: 6),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white24,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      _liveFormat == 'm3u8' ? 'HLS' : 'TS',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              if (isLive)
                                Container(
                                  margin: const EdgeInsets.only(right: 10),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.redAccent,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'LIVE',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              IconButton(
                                tooltip: 'Audio Track',
                                onPressed: () => _showTrackSheet(subtitles: false),
                                icon: const Icon(Icons.audiotrack_rounded,
                                    color: Colors.white),
                              ),
                              IconButton(
                                tooltip: 'Subtitles',
                                onPressed: () => _showTrackSheet(subtitles: true),
                                icon: const Icon(Icons.subtitles_rounded,
                                    color: Colors.white),
                              ),
                              IconButton(
                                tooltip: 'Aspect Ratio',
                                onPressed: _cycleFit,
                                icon: const Icon(Icons.aspect_ratio_rounded,
                                    color: Colors.white),
                              ),
                              TextButton(
                                onPressed: _toggleDecoder,
                                child: Text(
                                  _useSoftwareDecoding
                                      ? 'SW'
                                      : (_isAndroidEmulator ? 'MC' : 'HW'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Bottom Controls
                  AnimatedOpacity(
                    opacity: _showControls ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: IgnorePointer(
                      ignoring: !_showControls,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(16, 28, 16, 16),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [Colors.black87, Colors.transparent],
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!isLive) ...[
                                Row(
                                  children: [
                                    Text(
                                      Formatters.duration(_position),
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 12),
                                    ),
                                    Expanded(
                                      child: Slider(
                                        value: _duration.inMilliseconds > 0
                                            ? _position.inMilliseconds
                                                .clamp(0, _duration.inMilliseconds)
                                                .toDouble()
                                            : 0,
                                        max: _duration.inMilliseconds > 0
                                            ? _duration.inMilliseconds.toDouble()
                                            : 1,
                                        onChanged: (v) {
                                          _player.seek(
                                            Duration(milliseconds: v.round()),
                                          );
                                          _pokeControls();
                                        },
                                      ),
                                    ),
                                    Text(
                                      Formatters.duration(_duration),
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ],
                              Row(
                                children: [
                                  if (hasPrev)
                                    IconButton(
                                      onPressed: _playPrev,
                                      icon: const Icon(Icons.skip_previous_rounded,
                                          color: Colors.white),
                                    ),
                                  if (!isLive)
                                    IconButton(
                                      tooltip: 'Back 10s',
                                      onPressed: () {
                                        final t = _position -
                                            const Duration(seconds: 10);
                                        _player.seek(
                                            t.isNegative ? Duration.zero : t);
                                      },
                                      icon: const Icon(Icons.replay_10_rounded,
                                          color: Colors.white),
                                    ),
                                  IconButton(
                                    onPressed: () {
                                      _player.playOrPause();
                                      _pokeControls();
                                    },
                                    iconSize: 34,
                                    icon: Icon(
                                      _playing
                                          ? Icons.pause_circle_filled_rounded
                                          : Icons.play_circle_filled_rounded,
                                      color: Colors.white,
                                    ),
                                  ),
                                  if (!isLive)
                                    IconButton(
                                      tooltip: 'Forward 10s',
                                      onPressed: () => _player.seek(
                                        _position + const Duration(seconds: 10),
                                      ),
                                      icon: const Icon(Icons.forward_10_rounded,
                                          color: Colors.white),
                                    ),
                                  if (hasNext)
                                    IconButton(
                                      onPressed: _playNext,
                                      icon: const Icon(Icons.skip_next_rounded,
                                          color: Colors.white),
                                    ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    _volume <= 0
                                        ? Icons.volume_off_rounded
                                        : Icons.volume_up_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                  SizedBox(
                                    width: 110,
                                    child: Slider(
                                      value: _volume.clamp(0, 100),
                                      max: 100,
                                      onChanged: (v) {
                                        _player.setVolume(v);
                                        setState(() => _volume = v);
                                      },
                                    ),
                                  ),
                                  const Spacer(),
                                  if (!isLive)
                                    TextButton(
                                      onPressed: _cycleSpeed,
                                      child: Text(
                                        '${_rate}x',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  IconButton(
                                    tooltip: _isFullscreen
                                        ? 'Exit Fullscreen (F / F11)'
                                        : 'Fullscreen (F / F11)',
                                    onPressed: _toggleFullscreen,
                                    icon: Icon(
                                      _isFullscreen
                                          ? Icons.fullscreen_exit_rounded
                                          : Icons.fullscreen_rounded,
                                      color: Colors.white,
                                      size: 26,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Next Episode Countdown Overlay (Another IPTV style!)
                  if (_nextCountdownSecs != null && hasNext)
                    Positioned(
                      right: 24,
                      bottom: 92,
                      child: Card(
                        color: const Color(0xEE141923),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Next episode in ${_nextCountdownSecs}s',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  SizedBox(
                                    width: 200,
                                    child: Text(
                                      _queue[_currentIndex + 1].title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(width: 12),
                              TextButton(
                                onPressed: _cancelNextCountdown,
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: _playNext,
                                child: const Text('Play Now'),
                              ),
                            ],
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
