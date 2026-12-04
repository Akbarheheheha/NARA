import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../shared/widgets/artwork_tile.dart';

/// Artwork berbentuk lingkaran penuh berdiameter `radius * 2`.
/// Induk menempatkannya agar pusatnya berada di tepi kiri layar, sehingga
/// hanya separuh yang terlihat. Saat lagu berganti: crossfade + rotasi halus.
class HalfCircleArtwork extends StatelessWidget {
  const HalfCircleArtwork({
    super.key,
    required this.trackKey,
    required this.label,
    required this.radius,
    this.url,
    this.isSpinning = false,
  });

  /// Identitas lagu aktif; perubahan nilai ini memicu transisi.
  final String trackKey;
  final String label;
  final String? url;
  final double radius;
  final bool isSpinning;

  @override
  Widget build(BuildContext context) {
    final d = radius * 2;
    return SizedBox(
      width: d,
      height: d,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.hairline),
        ),
        child: ClipOval(
          child: SpinningArtwork(
            spinning: isSpinning,
            child: AnimatedSwitcher(
            duration: AppMotion.artwork,
            switchInCurve: AppMotion.standard,
            switchOutCurve: AppMotion.standard,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: RotationTransition(
                turns: Tween<double>(begin: -0.035, end: 0).animate(animation),
                child: child,
              ),
            ),
            child: SizedBox(
              key: ValueKey<String>(trackKey),
              width: d,
              height: d,
              child: ArtworkTile(
                label: label,
                url: url,
                size: d,
                radius: 0,
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}
