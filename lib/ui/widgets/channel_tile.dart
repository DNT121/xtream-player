import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/media_models.dart';
import '../../core/utils/formatters.dart';

class ChannelTile extends StatelessWidget {
  const ChannelTile({
    super.key,
    required this.channel,
    required this.onTap,
    this.isSelected = false,
    this.isFavorite = false,
    this.onToggleFavorite,
    this.nowEpg,
    this.nextEpg,
  });

  final LiveChannel channel;
  final VoidCallback onTap;
  final bool isSelected;
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;
  final EpgEntry? nowEpg;
  final EpgEntry? nextEpg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (channel.isDivider) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Row(
          children: [
            Container(
              width: 3,
              height: 14,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                channel.cleanName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final isRtl = Formatters.hasArabic(channel.cleanName);

    return Material(
      color: isSelected
          ? theme.colorScheme.primary.withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              // Channel Logo
              Container(
                width: 44,
                height: 36,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                clipBehavior: Clip.antiAlias,
                child: (channel.iconUrl != null && channel.iconUrl!.isNotEmpty)
                    ? CachedNetworkImage(
                        imageUrl: channel.iconUrl!,
                        fit: BoxFit.contain,
                        errorWidget: (_, _, _) => const Icon(
                          Icons.live_tv_rounded,
                          size: 18,
                        ),
                      )
                    : const Icon(Icons.live_tv_rounded, size: 18),
              ),
              const SizedBox(width: 10),
              // Title + EPG Now/Next
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        if (channel.countryCode != null)
                          Container(
                            margin: const EdgeInsets.only(right: 5),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: theme.dividerColor.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              channel.countryCode!,
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        Expanded(
                          child: Text(
                            channel.cleanName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight:
                                  isSelected ? FontWeight.w700 : FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (nowEpg != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        '${Formatters.timeHm(nowEpg!.start)}  ${nowEpg!.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.secondary,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 2),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: nowEpg!.progress,
                          minHeight: 2.5,
                          backgroundColor: theme.dividerColor.withValues(alpha: 0.4),
                        ),
                      ),
                    ] else if (channel.tags.isNotEmpty || channel.qualityBadge != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (channel.qualityBadge != null) channel.qualityBadge!,
                          ...channel.tags,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.55),
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (channel.tvArchive)
                Tooltip(
                  message: 'Catch-up available (${channel.tvArchiveDurationDays}d)',
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Icon(
                      Icons.history_toggle_off_rounded,
                      size: 16,
                      color: theme.colorScheme.secondary,
                    ),
                  ),
                ),
              if (onToggleFavorite != null)
                IconButton(
                  onPressed: onToggleFavorite,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  icon: Icon(
                    isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    size: 16,
                    color: isFavorite
                        ? Colors.redAccent
                        : theme.textTheme.bodySmall?.color?.withValues(alpha: 0.4),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
