import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/audio/nara_equalizer.dart';

const double _itemW = 76;
const double _itemH = 58;
const double _stepRad = 25 * math.pi / 180;
const int _count = 9;

String _shortLabel(EqPreset p) => switch (p) {
      EqPreset.bassBoost => 'Bass',
      EqPreset.trebleBoost => 'Treble',
      EqPreset.vocal => 'Vocal',
      EqPreset.rock => 'Rock',
      EqPreset.electronic => 'Dance',
      EqPreset.pop => 'Pop',
      EqPreset.jazz => 'Jazz',
      EqPreset.classical => 'Classic',
      EqPreset.flat => 'Flat',
    };

IconData _iconFor(EqPreset p) => switch (p) {
      EqPreset.bassBoost => Icons.waves_rounded,
      EqPreset.trebleBoost => Icons.music_note_rounded,
      EqPreset.vocal => Icons.mic_none_rounded,
      EqPreset.rock => Icons.bolt_rounded,
      EqPreset.electronic => Icons.graphic_eq_rounded,
      EqPreset.pop => Icons.star_outline_rounded,
      EqPreset.jazz => Icons.piano_rounded,
      EqPreset.classical => Icons.library_music_outlined,
      EqPreset.flat => Icons.horizontal_rule_rounded,
    };

/// Membungkus selisih posisi ke rentang [-count/2, count/2).
double _wrap(double x) => x - _count * ((x / _count) + 0.5).floorToDouble();

/// Ring equalizer setengah lingkaran yang bisa diputar (rotary dial).
///
/// Pusat lingkaran berada di tepi kiri widget ini (x = 0), sama dengan pusat
/// artwork. Titik seleksi ada di sudut 0 derajat (kanan, tengah vertikal).
///
/// Posisi dial adalah bilangan real tanpa batas (tidak di-clamp). Preset
/// aktif = posisi dibulatkan lalu modulo 9, sehingga rotasi berulang dan
/// Flat -> Bass / Bass -> Flat berlangsung mulus.
class RotaryEqRing extends StatefulWidget {
  const RotaryEqRing({
    super.key,
    required this.artRadius,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
    this.onDisabledTap,
  });

  final double artRadius;
  final EqPreset selected;
  final ValueChanged<EqPreset> onSelected;
  final bool enabled;
  final VoidCallback? onDisabledTap;

  static double ringRadiusFor(double artRadius) => artRadius + 30;
  static double widthFor(double artRadius) =>
      ringRadiusFor(artRadius) + _itemW / 2 + 4;
  static double heightFor(double artRadius) =>
      ringRadiusFor(artRadius) * 2 + _itemH;

  @override
  State<RotaryEqRing> createState() => _RotaryEqRingState();
}

class _RotaryEqRingState extends State<RotaryEqRing>
    with SingleTickerProviderStateMixin {
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 170,
    ratio: 0.88, // sedikit underdamped: snap dengan pantulan halus
  );

  late final AnimationController _ctrl;
  bool _dragging = false;
  bool _angleValid = false;
  double _lastAngle = 0;
  Offset _downPos = Offset.zero;
  double _travel = 0;
  int _lastRounded = 0;

  /// Target snap terakhir (indeks tak terbatas, bukan 0..8).
  late int _target;

  double get _rr => RotaryEqRing.ringRadiusFor(widget.artRadius);
  double get _cy => RotaryEqRing.heightFor(widget.artRadius) / 2;

  @override
  void initState() {
    super.initState();
    _target = widget.selected.index;
    _ctrl = AnimationController.unbounded(value: _target.toDouble(), vsync: this);
  }

  @override
  void didUpdateWidget(covariant RotaryEqRing old) {
    super.didUpdateWidget(old);
    // Sinkronisasi dari luar (mis. preset tersimpan dimuat): putar lewat
    // jalur terpendek pada lingkaran.
    if (!_dragging && widget.selected.index != _target % _count) {
      var diff = widget.selected.index - (_target % _count);
      if (diff > _count ~/ 2) diff -= _count;
      if (diff < -(_count ~/ 2)) diff += _count;
      _settle(_target + diff, 0, commit: false);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double _angleOf(Offset local) =>
      math.atan2(local.dy - _cy, math.max(local.dx, 1));

  bool _nearCenter(Offset local) {
    final r = Offset(local.dx, local.dy - _cy);
    return r.distanceSquared < 40 * 40;
  }

  void _onDown(Offset local) {
    _ctrl.stop();
    _dragging = true;
    _downPos = local;
    _travel = 0;
    _angleValid = !_nearCenter(local);
    _lastAngle = _angleOf(local);
    _lastRounded = _ctrl.value.round();
  }

  void _onMove(Offset local) {
    _travel = math.max(_travel, (local - _downPos).distance);
    // Terlalu dekat pusat: sudut tidak stabil. Tunda sampai jari keluar,
    // lalu mulai ulang dari sudut baru agar tidak ada lompatan.
    if (_nearCenter(local)) {
      _angleValid = false;
      return;
    }
    final angle = _angleOf(local);
    if (!_angleValid) {
      _angleValid = true;
      _lastAngle = angle;
      return;
    }
    // atan2 dengan dx >= 1 selalu di (-90, 90) derajat, jadi delta tidak
    // pernah melintasi batas +-180 dan tidak perlu unwrapping.
    final delta = angle - _lastAngle;
    _lastAngle = angle;
    _ctrl.value = _ctrl.value - delta / _stepRad; // tanpa clamp: tak terbatas
    final rounded = _ctrl.value.round();
    if (rounded != _lastRounded) {
      _lastRounded = rounded;
      HapticFeedback.selectionClick();
    }
  }

  void _onUp(Offset local, Offset velocity) {
    _dragging = false;
    if (_travel < 12) {
      _onTap(local);
      return;
    }
    final r = Offset(local.dx, local.dy - _cy);
    final r2 = math.max(r.distanceSquared, 1600);
    final omega = (r.dx * velocity.dy - r.dy * velocity.dx) / r2; // rad/s
    final itemsVel = (-omega / _stepRad).clamp(-14.0, 14.0);
    final target = (_ctrl.value + itemsVel * 0.10).round();
    _settle(target, itemsVel);
  }

  void _onCancel() {
    _dragging = false;
    _settle(_ctrl.value.round(), 0);
  }

  void _onTap(Offset local) {
    final pos = _ctrl.value;
    var best = pos.round();
    var bestDist = 46.0;
    for (var i = 0; i < _count; i++) {
      final d = _wrap(i - pos);
      final a = d * _stepRad;
      if (a.abs() > math.pi / 2) continue;
      final p = Offset(math.cos(a) * _rr, _cy + math.sin(a) * _rr);
      final dist = (p - local).distance;
      if (dist < bestDist) {
        bestDist = dist;
        best = (pos + d).round();
      }
    }
    _settle(best, 0);
  }

  void _settle(int target, double velocity, {bool commit = true}) {
    _target = target;
    _ctrl.animateWith(
      SpringSimulation(_spring, _ctrl.value, target.toDouble(), velocity),
    );
    final preset = EqPreset.values[target % _count];
    if (commit && preset != widget.selected) {
      HapticFeedback.lightImpact();
      widget.onSelected(preset);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = RotaryEqRing.widthFor(widget.artRadius);
    final h = RotaryEqRing.heightFor(widget.artRadius);

    final content = SizedBox(
      width: w,
      height: h,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final pos = _ctrl.value;
          return Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _ArcPainter(
                    radius: _rr,
                    centerY: _cy,
                    color: AppColors.hairline,
                  ),
                ),
              ),
              for (var i = 0; i < _count; i++) _buildItem(i, pos),
            ],
          );
        },
      ),
    );

    if (!widget.enabled) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onDisabledTap,
        child: Opacity(opacity: 0.45, child: content),
      );
    }

    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        _EagerDragRecognizer:
            GestureRecognizerFactoryWithHandlers<_EagerDragRecognizer>(
          () => _EagerDragRecognizer(),
          (r) {
            r
              ..onDown = _onDown
              ..onMove = _onMove
              ..onUp = _onUp
              ..onCancel = _onCancel;
          },
        ),
      },
      child: content,
    );
  }

  Widget _buildItem(int i, double pos) {
    // Jarak melingkar ke posisi dial, dibungkus ke [-4.5, 4.5).
    final d = _wrap(i - pos);
    final angle = d * _stepRad;
    if (angle.abs() > math.pi / 2 + 0.12) return const SizedBox.shrink();

    final preset = EqPreset.values[i];
    final t = Curves.easeOut.transform((1 - d.abs()).clamp(0.0, 1.0));
    final edgeFade = 1 - ((angle.abs() - 1.1) / 0.5).clamp(0.0, 1.0) * 0.8;
    final x = math.cos(angle) * _rr;
    final y = _cy + math.sin(angle) * _rr;

    return Positioned(
      left: x - _itemW / 2,
      top: y - _itemH / 2,
      width: _itemW,
      height: _itemH,
      child: Opacity(
        opacity: edgeFade * (0.55 + 0.45 * t),
        child: Semantics(
          button: true,
          selected: t > 0.5,
          label: 'Equalizer ${preset.label}',
          child: Center(
            child: Transform.scale(
              scale: 1 + 0.14 * t,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _iconFor(preset),
                    size: 20,
                    color: Color.lerp(AppColors.muted, AppColors.ivory, t),
                  ),
                  ClipRect(
                    child: Align(
                      heightFactor: t,
                      child: Opacity(
                        opacity: t,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            _shortLabel(preset),
                            maxLines: 1,
                            softWrap: false,
                            style: AppTypography.meta.copyWith(
                              fontSize: 9,
                              letterSpacing: 0.3,
                              fontWeight: FontWeight.w600,
                              color: AppColors.ivory,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  const _ArcPainter({
    required this.radius,
    required this.centerY,
    required this.color,
  });

  final double radius;
  final double centerY;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawArc(
      Rect.fromCircle(center: Offset(0, centerY), radius: radius),
      -math.pi / 2,
      math.pi,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _ArcPainter old) =>
      old.radius != radius || old.centerY != centerY || old.color != color;
}

/// Recognizer yang langsung menang di gesture arena. Tanpa ini, drag vertikal
/// pada ring akan "dicuri" oleh gesture tutup bottom sheet pemutar.
class _EagerDragRecognizer extends OneSequenceGestureRecognizer {
  _EagerDragRecognizer();

  void Function(Offset local)? onDown;
  void Function(Offset local)? onMove;
  void Function(Offset local, Offset velocity)? onUp;
  VoidCallback? onCancel;

  int? _pointer;
  VelocityTracker? _tracker;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null) return; // hanya satu jari
    _pointer = event.pointer;
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
    _tracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.localPosition);
    onDown?.call(event.localPosition);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      _tracker?.addPosition(event.timeStamp, event.localPosition);
      onMove?.call(event.localPosition);
    } else if (event is PointerUpEvent) {
      _tracker?.addPosition(event.timeStamp, event.localPosition);
      final v = _tracker?.getVelocity().pixelsPerSecond ?? Offset.zero;
      _pointer = null;
      stopTrackingPointer(event.pointer);
      onUp?.call(event.localPosition, v);
    } else if (event is PointerCancelEvent) {
      _pointer = null;
      stopTrackingPointer(event.pointer);
      onCancel?.call();
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'eager rotary drag';
}
