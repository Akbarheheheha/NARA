import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../data/models/models.dart';
import 'artwork_tile.dart';

/// A single track in a list. No card: only a hairline and spacing.
class TrackRow extends StatelessWidget {
  const TrackRow({
    super.key,
    required this.track,
    this.onTap,
    this.onLongPress,
    this.onFavorite,
    this.isActive = false,
    this.showSource = true,
    this.showDivider = true,
  });

  final Track track;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onFavorite;
  final bool isActive;
  final bool showSource;
  final bool showDivider;

  static String formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String get _sourceLabel {
    if (track.isDownloaded) return 'UNDUHAN';
    return track.source == TrackSource.local ? 'LOKAL' : 'STREAMING';
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${track.title}, ${track.artist}',
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.pageMargin,
            vertical: AppSpacing.md - 4,
          ),
          decoration: BoxDecoration(
            border: showDivider
                ? Border(
                    bottom: BorderSide(color: AppColors.hairline),
                  )
                : null,
          ),
          child: Row(
            children: [
              ArtworkTile(label: track.title, url: track.artworkUrl, size: 48),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: AppMotion.micro,
                      style: AppTypography.headingMedium.copyWith(
                        fontSize: 15,
                        color: isActive ? AppColors.ivory : AppColors.ivory,
                        fontWeight:
                            isActive ? FontWeight.w800 : FontWeight.w600,
                      ),
                      child: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      showSource
                          ? '${track.artist}  ·  $_sourceLabel'
                          : track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(formatDuration(track.duration), style: AppTypography.meta),
              if (onFavorite != null)
                IconButton(
                  onPressed: onFavorite,
                  tooltip: track.isFavorite ? 'Hapus favorit' : 'Tambah favorit',
                  icon: Icon(
                    track.isFavorite ? Icons.favorite : Icons.favorite_border,
                    size: 18,
                    color: track.isFavorite ? AppColors.ivory : AppColors.muted,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
