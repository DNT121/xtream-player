import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/formatters.dart';

class PosterCard extends StatefulWidget {
  const PosterCard({
    super.key,
    required this.title,
    required this.onTap,
    this.posterUrl,
    this.year,
    this.rating = 0,
    this.qualityBadge,
    this.versionCount = 1,
    this.isFinished = false,
    this.isFavorite = false,
    this.onToggleFavorite,
    this.progress,
    this.subtitle,
  });

  final String title;
  final VoidCallback onTap;
  final String? posterUrl;
  final int? year;
  final double rating;
  final String? qualityBadge;
  final int versionCount;
  final bool isFinished;
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;
  final double? progress;
  final String? subtitle;

  @override
  State<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends State<PosterCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRtl = Formatters.hasArabic(widget.title);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hovered ? 1.03 : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _hovered
                          ? theme.colorScheme.primary
                          : theme.dividerColor.withValues(alpha: 0.7),
                      width: _hovered ? 1.8 : 1,
                    ),
                    boxShadow: _hovered
                        ? [
                            BoxShadow(
                              color: theme.colorScheme.primary.withValues(alpha: 0.25),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ]
                        : null,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _buildImage(theme),
                        // Top gradient for badges
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: Container(
                            height: 44,
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.black54, Colors.transparent],
                              ),
                            ),
                          ),
                        ),
                        // Left badges (quality / FIN)
                        Positioned(
                          top: 6,
                          left: 6,
                          child: Wrap(
                            spacing: 4,
                            children: [
                              if (widget.qualityBadge != null &&
                                  widget.qualityBadge!.isNotEmpty)
                                _Badge(
                                  label: widget.qualityBadge!,
                                  color: widget.qualityBadge!.startsWith('4K')
                                      ? const Color(0xFFD97706)
                                      : theme.colorScheme.primary,
                                ),
                              if (widget.isFinished)
                                const _Badge(
                                  label: 'FIN',
                                  color: Color(0xFF059669),
                                ),
                            ],
                          ),
                        ),
                        // Right badges (version count + fav)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.versionCount > 1)
                                _Badge(
                                  label: '${widget.versionCount}v',
                                  color: Colors.black87,
                                ),
                              if (widget.onToggleFavorite != null)
                                GestureDetector(
                                  onTap: widget.onToggleFavorite,
                                  child: Container(
                                    margin: const EdgeInsets.only(left: 4),
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      widget.isFavorite
                                          ? Icons.favorite_rounded
                                          : Icons.favorite_border_rounded,
                                      size: 15,
                                      color: widget.isFavorite
                                          ? Colors.redAccent
                                          : Colors.white70,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        // Bottom rating / progress
                        if (widget.rating > 0)
                          Positioned(
                            bottom: (widget.progress != null && widget.progress! > 0)
                                ? 10
                                : 6,
                            left: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.star_rounded,
                                      size: 12, color: Colors.amber),
                                  const SizedBox(width: 2),
                                  Text(
                                    widget.rating.toStringAsFixed(1),
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (widget.progress != null && widget.progress! > 0)
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            child: LinearProgressIndicator(
                              value: widget.progress!.clamp(0.0, 1.0),
                              minHeight: 4,
                              backgroundColor: Colors.black54,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
              ),
              if (widget.subtitle != null || widget.year != null)
                Text(
                  widget.subtitle ?? widget.year.toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.6),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImage(ThemeData theme) {
    final url = widget.posterUrl;
    if (url == null || url.isEmpty) {
      return Container(
        color: theme.colorScheme.surfaceContainerHighest,
        child: const Center(child: Icon(Icons.movie_outlined, size: 36)),
      );
    }
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 120),
      placeholder: (_, _) => Container(
        color: theme.colorScheme.surfaceContainerHighest,
      ),
      errorWidget: (_, _, _) => Container(
        color: theme.colorScheme.surfaceContainerHighest,
        child: const Center(child: Icon(Icons.broken_image_outlined, size: 28)),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}
