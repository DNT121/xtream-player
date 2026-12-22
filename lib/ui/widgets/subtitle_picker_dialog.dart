import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/services/subtitle_service.dart';
import '../../core/state/app_state.dart';

/// Result returned when the user chooses whether to bundle a subtitle
/// alongside a Movie or Episode download.
class SubtitleDownloadChoice {
  const SubtitleDownloadChoice({
    required this.proceedWithVideo,
    this.subtitle,
  });

  final bool proceedWithVideo;
  final ExternalSubtitle? subtitle;
}

/// Shows the ranked Arabic & Italian subtitle picker right before downloading
/// a Movie or Episode. Returns `null` (or `proceedWithVideo: false`) if cancelled.
Future<SubtitleDownloadChoice> showDownloadSubtitlePicker(
  BuildContext context, {
  required String title,
  String? tmdbId,
  int? year,
  bool isSeries = false,
  int? season,
  int? episode,
  String? qualityHint,
  bool isHevc = false,
}) async {
  final state = context.read<AppState>();
  final res = await showDialog<SubtitleDownloadChoice>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
        child: _SubtitlePickerBody(
          title: title,
          tmdbId: tmdbId,
          year: year,
          isSeries: isSeries,
          season: season,
          episode: episode,
          qualityHint: qualityHint,
          isHevc: isHevc,
          subdlApiKey: state.subdlApiKey,
          wyzieApiKey: state.wyzieApiKey,
        ),
      ),
    ),
  );
  return res ?? const SubtitleDownloadChoice(proceedWithVideo: false);
}

class _SubtitlePickerBody extends StatefulWidget {
  const _SubtitlePickerBody({
    required this.title,
    required this.isSeries,
    required this.subdlApiKey,
    required this.wyzieApiKey,
    this.tmdbId,
    this.year,
    this.season,
    this.episode,
    this.qualityHint,
    this.isHevc = false,
  });

  final String title;
  final String? tmdbId;
  final int? year;
  final bool isSeries;
  final int? season;
  final int? episode;
  final String? qualityHint;
  final bool isHevc;
  final String subdlApiKey;
  final String wyzieApiKey;

  @override
  State<_SubtitlePickerBody> createState() => _SubtitlePickerBodyState();
}

class _SubtitlePickerBodyState extends State<_SubtitlePickerBody> {
  final _service = SubtitleService();
  List<String> _langs = ['ar', 'it'];
  bool _loading = true;
  SubtitleSearchResult? _result;

  @override
  void initState() {
    super.initState();
    _search();
  }

  Future<void> _search() async {
    setState(() => _loading = true);
    final res = await _service.search(
      tmdbId: widget.tmdbId,
      title: widget.title,
      year: widget.year,
      isSeries: widget.isSeries,
      season: widget.season,
      episode: widget.episode,
      languages: _langs,
      subdlApiKey: widget.subdlApiKey,
      wyzieApiKey: widget.wyzieApiKey,
      targetQuality: widget.qualityHint,
      targetIsHevc: widget.isHevc,
    );
    if (mounted) {
      setState(() {
        _result = res;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _result?.items ?? const <ExternalSubtitle>[];

    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.subtitles_rounded),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Download with Subtitle?',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _loading ? null : _search,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('AR + IT'),
                selected: _langs.length == 2,
                onSelected: (_) {
                  _langs = ['ar', 'it'];
                  _search();
                },
              ),
              ChoiceChip(
                label: const Text('Arabic'),
                selected: _langs.length == 1 && _langs.first == 'ar',
                onSelected: (_) {
                  _langs = ['ar'];
                  _search();
                },
              ),
              ChoiceChip(
                label: const Text('Italian'),
                selected: _langs.length == 1 && _langs.first == 'it',
                onSelected: (_) {
                  _langs = ['it'];
                  _search();
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Tap a ranked subtitle to save it next to the video (.ar.srt / .it.srt), or skip.',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 10),
          const Divider(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('No subtitles found for this title.'),
                            if (_result?.errors.isNotEmpty == true)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  _result!.errors.join('\n'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Colors.redAccent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final s = items[idx];
                          final rankColor = idx == 0
                              ? const Color(0xFFD97706)
                              : (idx == 1
                                  ? const Color(0xFF94A3B8)
                                  : (idx == 2
                                      ? const Color(0xFFB45309)
                                      : Colors.white24));
                          final dlLabel = s.downloadCount >= 1000
                              ? '${(s.downloadCount / 1000).toStringAsFixed(s.downloadCount >= 10000 ? 0 : 1)}k DL'
                              : (s.downloadCount > 0
                                  ? '${s.downloadCount} DL'
                                  : null);

                          return ListTile(
                            dense: true,
                            leading: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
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
                                const SizedBox(height: 2),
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
                            subtitle: Wrap(
                              spacing: 6,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Score ${s.rankScore.round()}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                if (s.voteCount > 0 && s.ratingOutOf10 > 0)
                                  Text(
                                    '★ ${s.ratingOutOf5.toStringAsFixed(1)} (${s.voteCount})',
                                    style: const TextStyle(fontSize: 10.5),
                                  ),
                                if (dlLabel != null)
                                  Text(
                                    dlLabel,
                                    style: const TextStyle(fontSize: 10.5),
                                  ),
                                if (s.isFeatured)
                                  const Text(
                                    'Featured',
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
                                      color: Colors.redAccent,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                if (s.isHearingImpaired)
                                  const Text(
                                    'HI',
                                    style: TextStyle(fontSize: 10),
                                  ),
                              ],
                            ),
                            trailing: const Icon(Icons.download_rounded, size: 20),
                            onTap: () => Navigator.pop(
                              context,
                              SubtitleDownloadChoice(
                                proceedWithVideo: true,
                                subtitle: s,
                              ),
                            ),
                          );
                        },
                      ),
          ),
          const Divider(),
          const SizedBox(height: 6),
          Row(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(
                  context,
                  const SubtitleDownloadChoice(proceedWithVideo: false),
                ),
                child: const Text('Cancel'),
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(
                  context,
                  const SubtitleDownloadChoice(proceedWithVideo: true),
                ),
                icon: const Icon(Icons.movie_outlined, size: 17),
                label: const Text('Video Only'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
