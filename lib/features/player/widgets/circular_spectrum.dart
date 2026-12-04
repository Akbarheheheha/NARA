import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/app_state.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/audio/audio_visualizer.dart';

/// Audio-reactive circular spectrum ring drawn around the artwork.
///
/// Reads real-time FFT frequency bands from [AudioVisualizerService] (Android
/// `Visualizer` API) when available and permitted. Falls back seamlessly to a
/// subtle playback-aware sine-wave ring when audio capture is unavailable.
class CircularSpectrum extends ConsumerStatefulWidget {
  const CircularSpectrum({
    super.key,
    required this.artRadius,
    this.gap = defaultGap,
    this.phaseShift = 0,
  });

  final double artRadius;
  final double gap;
  final double phaseShift;

  /// Default distance between the artwork edge and the ring at rest.
  static const double defaultGap = 8;

  /// Room reserved for radial spectrum bars and subtle motion.
  static const double margin = 10;

  /// Radius of the outer edge, used by the parent to size/position the box.
  static double outerRadiusFor(double artRadius, {double gap = defaultGap}) =>
      artRadius + gap + margin;

  @override
  ConsumerState<CircularSpectrum> createState() => _CircularSpectrumState();
}

class _CircularSpectrumState extends ConsumerState<CircularSpectrum>
    with TickerProviderStateMixin {
  final AudioVisualizerService _visualizer = AudioVisualizerService.instance;

  /// Continuous 0..1 phase of the fallback waves.
  late final AnimationController _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );

  /// 0 = resting, 1 = active motion. Eases in/out on play/pause.
  late final AnimationController _intensity = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
    reverseDuration: const Duration(milliseconds: 400),
  );

  late final Listenable _repaint = Listenable.merge([
    _phase,
    _intensity,
    _visualizer.bands,
  ]);

  bool _playing = false;
  bool _reduceMotion = false;
  bool _visualizerAcquired = false;

  @override
  void initState() {
    super.initState();
    _playing = ref.read(playerProvider).isPlaying;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  void _sync() {
    if (_reduceMotion || !_playing) {
      if (_visualizerAcquired) {
        _visualizerAcquired = false;
        _visualizer.release();
      }
      if (_reduceMotion) {
        _intensity.value = 0;
        _phase.stop();
      } else {
        _intensity.reverse().whenComplete(() {
          if (mounted && !_playing) _phase.stop();
        });
      }
      return;
    }

    if (!_visualizerAcquired) {
      _visualizerAcquired = true;
      final sessionId = ref.read(audioHandlerProvider).androidAudioSessionId;
      _visualizer.acquire(sessionId: sessionId);
    }
    if (!_phase.isAnimating) _phase.repeat();
    _intensity.forward();
  }

  @override
  void dispose() {
    if (_visualizerAcquired) {
      _visualizerAcquired = false;
      _visualizer.release();
    }
    _phase.dispose();
    _intensity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(playerProvider.select((s) => s.isPlaying), (_, playing) {
      _playing = playing;
      _sync();
    });

    final outer = CircularSpectrum.outerRadiusFor(
      widget.artRadius,
      gap: widget.gap,
    );
    final color = AppColors.isDark ? AppColors.muted : const Color(0xFFB8B8B8);
    return IgnorePointer(
      child: RepaintBoundary(
        child: SizedBox(
          width: outer * 2,
          height: outer * 2,
          child: CustomPaint(
            painter: _RingPainter(
              artRadius: widget.artRadius,
              gap: widget.gap,
              phaseShift: widget.phaseShift,
              phase: _phase,
              intensity: _intensity,
              visualizer: _visualizer,
              color: color,
              repaint: _repaint,
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.artRadius,
    required this.gap,
    required this.phaseShift,
    required this.phase,
    required this.intensity,
    required this.visualizer,
    required this.color,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final double artRadius;
  final double gap;
  final double phaseShift;
  final Animation<double> phase;
  final Animation<double> intensity;
  final AudioVisualizerService visualizer;
  final Color color;

  static double _wave(double p, double shift) {
    final a = math.sin(2 * math.pi * p + shift);
    final b = math.sin(4 * math.pi * p + shift * 1.7 + 1.3);
    return 0.5 + 0.5 * (0.65 * a + 0.35 * b);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final k = Curves.easeInOut.transform(intensity.value);

    if (visualizer.hasLiveAudio && k > 0.01) {
      _paintLiveSpectrum(canvas, center, k);
      return;
    }

    final p = (phase.value + phaseShift) % 1.0;
    final radius = artRadius + gap + 2.0 * k * _wave(p, 0);
    final stroke = 1.2 + 0.3 * k * _wave(p, 0.9);
    final alpha = 0.55 + 0.20 * k * _wave(p, 1.8);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = color.withValues(alpha: alpha)
      ..isAntiAlias = true;

    canvas.drawCircle(center, radius, paint);
  }

  void _paintLiveSpectrum(Canvas canvas, Offset center, double k) {
    final bands = visualizer.bands.value;
    // Inner ring (phaseShift == 0) emphasizes bass/low-mid; outer ring emphasizes mid/treble.
    final isOuter = phaseShift > 0.1;
    final bass = (bands[0] + bands[1] + bands[2]) / 3.0;
    final treble = (bands[12] + bands[14] + bands[16]) / 3.0;
    final ringEnergy = isOuter ? treble : bass;

    // Smooth continuous closed ring whose contour ripples with live FFT bands.
    const pointCount = 48;
    final maxRipple = isOuter ? 6.5 : 8.0;
    final bandOffset = isOuter ? 6 : 0;
    final baseR = artRadius + gap;

    final points = List<Offset>.generate(pointCount, (i) {
      final halfIdx = i < pointCount ~/ 2 ? i : (pointCount - 1 - i);
      final bandIdx = (halfIdx + bandOffset) % bands.length;
      final amp = bands[bandIdx];
      final r = baseR + (1.0 + maxRipple * amp) * k;
      final angle = (i / pointCount) * 2 * math.pi - math.pi / 2;
      return Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
    });

    final path = Path();
    final firstMid = Offset(
      (points.last.dx + points.first.dx) / 2,
      (points.last.dy + points.first.dy) / 2,
    );
    path.moveTo(firstMid.dx, firstMid.dy);
    for (var i = 0; i < pointCount; i++) {
      final p0 = points[i];
      final p1 = points[(i + 1) % pointCount];
      final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
      path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    path.close();

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2 + 0.8 * k * ringEnergy
      ..color = color.withValues(alpha: 0.48 + 0.42 * k * ringEnergy)
      ..isAntiAlias = true;

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.artRadius != artRadius ||
      old.gap != gap ||
      old.phaseShift != phaseShift ||
      old.color != color;
}
