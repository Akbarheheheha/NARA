import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_spacing.dart';

final RegExp _googleWhRegex = RegExp(r'=w(\d+)-h(\d+)');
final RegExp _googleSizeRegex = RegExp(r'=s(\d+)');
final RegExp _deezerSizeRegex = RegExp(r'/(\d+)x(\d+)-');
final RegExp _appleSizeRegex = RegExp(r'/(\d+)x(\d+)bb\.(png|jpg|webp)$');

/// Upgrades low-resolution CDN thumbnail URLs (e.g. YouTube Music `w120-h120`
/// or Deezer `250x250`) to sharp high-resolution cover art while leaving other
/// URLs untouched.
String? upgradeArtworkUrl(String? url) {
  if (url == null || url.isEmpty) return url;
  if (url.contains('googleusercontent.com')) {
    var upgraded = url.replaceFirstMapped(_googleWhRegex, (m) {
      final w = int.tryParse(m.group(1) ?? '') ?? 0;
      return w > 0 && w < 800 ? '=w800-h800' : m.group(0)!;
    });
    if (upgraded == url) {
      upgraded = url.replaceFirstMapped(_googleSizeRegex, (m) {
        final s = int.tryParse(m.group(1) ?? '') ?? 0;
        return s > 0 && s < 800 ? '=s800' : m.group(0)!;
      });
    }
    return upgraded;
  }
  if (url.contains('dzcdn.net/images/cover/')) {
    return url.replaceFirstMapped(_deezerSizeRegex, (m) {
      final w = int.tryParse(m.group(1) ?? '') ?? 0;
      return w > 0 && w < 800 ? '/1000x1000-' : m.group(0)!;
    });
  }
  if (url.contains('mzstatic.com/image/thumb/')) {
    return url.replaceFirstMapped(_appleSizeRegex, (m) {
      final w = int.tryParse(m.group(1) ?? '') ?? 0;
      return w > 0 && w < 600 ? '/600x600bb.jpg' : m.group(0)!;
    });
  }
  return url;
}

/// Square or custom-proportioned artwork tile.
/// Renders photographic cover art via [CachedNetworkImage], and falls back
/// to a fine-art procedural editorial sleeve canvas (never a blank letter box)
/// when offline or for local audio tracks without embedded cover URLs.
class ArtworkTile extends StatelessWidget {
  const ArtworkTile({
    super.key,
    required this.label,
    this.url,
    this.size,
    this.width,
    this.height,
    this.radius = AppRadius.artwork,
  });

  final String label;
  final String? url;
  final double? size;
  final double? width;
  final double? height;
  final double radius;

  Widget _editorialCanvas() {
    return CustomPaint(
      painter: _EditorialSleevePainter(seed: label.hashCode.abs()),
      child: const SizedBox.expand(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Artwork $label',
      image: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fallbackEdge =
              constraints.maxWidth.isFinite ? constraints.maxWidth : 120.0;
          final w = width ?? size ?? fallbackEdge;
          final h = height ?? size ?? w;
          final imageUrl = upgradeArtworkUrl(url);

          return ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: SizedBox(
              width: w,
              height: h,
              child: imageUrl == null || imageUrl.isEmpty
                  ? _editorialCanvas()
                  : CachedNetworkImage(
                      imageUrl: imageUrl,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                      fadeInDuration: AppMotion.artwork,
                      fadeOutDuration: AppMotion.micro,
                      placeholder: (_, _) => _editorialCanvas(),
                      errorWidget: (_, _, _) => _editorialCanvas(),
                    ),
            ),
          );
        },
      ),
    );
  }
}

/// Draws a curated vinyl/architectural sleeve composition so even offline or
/// local MP3 tracks have a refined gallery-grade album cover.
class _EditorialSleevePainter extends CustomPainter {
  const _EditorialSleevePainter({required this.seed});

  final int seed;

  static const List<(Color, Color, Color)> _palettes = [
    (Color(0xFF23211E), Color(0xFFD8D2C5), Color(0xFF8C7A6B)),
    (Color(0xFF2C3531), Color(0xFFE5E1D8), Color(0xFFA29587)),
    (Color(0xFFDAD5CA), Color(0xFF1E1E1C), Color(0xFF7D7468)),
    (Color(0xFF332E2A), Color(0xFFEBE8E0), Color(0xFF9E8C7A)),
    (Color(0xFFE4E0D6), Color(0xFF26292B), Color(0xFF8A8175)),
    (Color(0xFF1D2226), Color(0xFFDCD8CF), Color(0xFF7A8288)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final palette = _palettes[seed % _palettes.length];
    final variant = seed % 4;

    final bgPaint = Paint()..color = palette.$1;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final primaryPaint = Paint()
      ..color = palette.$2
      ..style = PaintingStyle.fill;

    final accentPaint = Paint()
      ..color = palette.$3.withValues(alpha: 0.55)
      ..style = PaintingStyle.fill;

    final linePaint = Paint()
      ..color = palette.$2.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final w = size.width;
    final h = size.height;

    if (variant == 0) {
      // Architectural horizon + offset disc
      canvas.drawRect(Rect.fromLTWH(0, h * 0.62, w, h * 0.38), accentPaint);
      canvas.drawCircle(
        Offset(w * 0.5, h * 0.45),
        math.min(w, h) * 0.24,
        primaryPaint,
      );
      canvas.drawLine(Offset(w * 0.14, h * 0.62), Offset(w * 0.86, h * 0.62), linePaint);
    } else if (variant == 1) {
      // Vinyl groove rings & warm block
      canvas.drawRect(Rect.fromLTWH(w * 0.15, h * 0.15, w * 0.7, h * 0.7), accentPaint);
      final center = Offset(w * 0.5, h * 0.5);
      final maxR = math.min(w, h) * 0.34;
      canvas.drawCircle(center, maxR, linePaint);
      canvas.drawCircle(center, maxR * 0.65, linePaint);
      canvas.drawCircle(center, maxR * 0.28, primaryPaint);
    } else if (variant == 2) {
      // Minimalist Bauhaus split arch
      final path = Path()
        ..moveTo(w * 0.18, h * 0.85)
        ..lineTo(w * 0.18, h * 0.42)
        ..arcToPoint(
          Offset(w * 0.82, h * 0.42),
          radius: Radius.circular(w * 0.32),
        )
        ..lineTo(w * 0.82, h * 0.85)
        ..close();
      canvas.drawPath(path, accentPaint);
      canvas.drawCircle(
        Offset(w * 0.62, h * 0.34),
        math.min(w, h) * 0.13,
        primaryPaint,
      );
    } else {
      // Editorial vertical column & acoustic wave bars
      canvas.drawRect(Rect.fromLTWH(w * 0.16, 0, w * 0.28, h), accentPaint);
      canvas.drawCircle(
        Offset(w * 0.66, h * 0.5),
        math.min(w, h) * 0.20,
        primaryPaint,
      );
      canvas.drawLine(Offset(w * 0.44, 0), Offset(w * 0.44, h), linePaint);
    }

    // Subtle sleeve inner frame border
    final borderPaint = Paint()
      ..color = palette.$2.withValues(alpha: 0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawRect(
      Rect.fromLTWH(0.5, 0.5, w - 1, h - 1),
      borderPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _EditorialSleevePainter oldDelegate) =>
      oldDelegate.seed != seed;
}

/// Shared rotation clock so Mini Player and Full Player stay in phase and
/// reopening Full Player continues from the exact last rotation angle.
abstract final class VinylSpinClock {
  static double _accumulatedTurns = 0;
  static DateTime? _runningSince;
  static Duration _period = const Duration(seconds: 18);

  static double currentTurns([Duration? period]) {
    final p = period ?? _period;
    final runningSince = _runningSince;
    if (runningSince == null || p.inMicroseconds <= 0) {
      return _accumulatedTurns % 1.0;
    }
    final elapsed = DateTime.now().difference(runningSince).inMicroseconds;
    return (_accumulatedTurns + (elapsed / p.inMicroseconds)) % 1.0;
  }

  static void setSpinning(bool spinning, Duration period) {
    _period = period;
    if (spinning) {
      _runningSince ??= DateTime.now();
    } else if (_runningSince != null) {
      _accumulatedTurns = currentTurns(period);
      _runningSince = null;
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _accumulatedTurns = 0;
    _runningSince = null;
  }
}

/// Continuously rotates [child] while [spinning] is true and pauses cleanly
/// in-place when playback stops (pause, buffering, or error).
class SpinningArtwork extends StatefulWidget {
  const SpinningArtwork({
    super.key,
    required this.spinning,
    required this.child,
    this.duration = const Duration(seconds: 18),
  });

  final bool spinning;
  final Widget child;
  final Duration duration;

  @override
  State<SpinningArtwork> createState() => _SpinningArtworkState();
}

class _SpinningArtworkState extends State<SpinningArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  @override
  void initState() {
    super.initState();
    VinylSpinClock.setSpinning(widget.spinning, widget.duration);
    _controller.value = VinylSpinClock.currentTurns(widget.duration);
    if (widget.spinning) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant SpinningArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning != oldWidget.spinning) {
      VinylSpinClock.setSpinning(widget.spinning, widget.duration);
      if (widget.spinning) {
        _controller.value = VinylSpinClock.currentTurns(widget.duration);
        _controller.repeat();
      } else {
        _controller.stop(canceled: false);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: widget.child,
    );
  }
}
