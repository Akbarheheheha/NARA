import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';

/// Aksi cepat pada ring, berurutan dalam loop tak terbatas.
enum RingAction { favorite, playlist, timer, equalizer, album, artist, share }

const double _itemW = 76;
const double _itemH = 58;
const double _stepRad = 26 * math.pi / 180;
const int _count = 7;

Color get _activeColor =>
    AppColors.isDark ? AppColors.ivory : const Color(0xFF202020);
Color get _inactiveColor =>
    AppColors.isDark ? AppColors.muted : const Color(0xFFC8C6C0);

String _label(RingAction a) => switch (a) {
      RingAction.favorite => 'Favorit',
      RingAction.playlist => 'Playlist',
      RingAction.timer => 'Timer',
      RingAction.equalizer => 'Equalizer',
      RingAction.album => 'Album',
      RingAction.artist => 'Artis',
      RingAction.share => 'Bagikan',
    };

IconData _iconFor(RingAction a, {required bool fav}) => switch (a) {
      RingAction.favorite =>
        fav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      RingAction.playlist => Icons.playlist_add_rounded,
      RingAction.timer => Icons.timer_outlined,
      RingAction.equalizer => Icons.tune_rounded,
      RingAction.album => Icons.album_outlined,
      RingAction.artist => Icons.person_outline_rounded,
      RingAction.share => Icons.ios_share_rounded,
    };

/// Membungkus selisih posisi ke rentang [-count/2, count/2).
double _wrap(double x) => x - _count * ((x / _count) + 0.5).floorToDouble();

/// Ring aksi setengah lingkaran yang bisa diputar tanpa batas.
///
/// Memutar ring hanya memindahkan fokus. Aksi dijalankan lewat ketukan pada
/// item yang sedang berada di titik tengah (jam 3).
class RotaryActionRing extends StatefulWidget {
  const RotaryActionRing({
    super.key,
    required this.artRadius,
    required this.isFavorite,
    required this.timerActive,
    required this.onAction,
  });

  final double artRadius;
  final bool isFavorite;
  final bool timerActive;
  final ValueChanged<RingAction> onAction;

  static double ringRadiusFor(double artRadius) => artRadius + 30;
  static double widthFor(double artRadius) =>
      ringRadiusFor(artRadius) + _itemW / 2 + 4;
  static double heightFor(double artRadius) =>
      ringRadiusFor(artRadius) * 2 + _itemH;

  @override
  State<RotaryActionRing> createState() => _RotaryActionRingState();
}

class _RotaryActionRingState extends State<RotaryActionRing>
    with SingleTickerProviderStateMixin {
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 170,
    ratio: 0.88,
  );

  late final AnimationController _ctrl;
  bool _angleValid = false;
  double _lastAngle = 0;
  Offset _downPos = Offset.zero;
  double _travel = 0;
  int _lastRounded = 0;

  double get _rr => RotaryActionRing.ringRadiusFor(widget.artRadius);
  double get _cy => RotaryActionRing.heightFor(widget.artRadius) / 2;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController.unbounded(value: 0, vsync: this);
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
    _downPos = local;
    _travel = 0;
    _angleValid = !_nearCenter(local);
    _lastAngle = _angleOf(local);
    _lastRounded = _ctrl.value.round();
  }

  void _onMove(Offset local) {
    _travel = math.max(_travel, (local - _downPos).distance);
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
    final delta = angle - _lastAngle;
    _lastAngle = angle;
    if (_travel < 12) return; // masih dianggap ketukan
    _ctrl.value = _ctrl.value - delta / _stepRad;
    final rounded = _ctrl.value.round();
    if (rounded != _lastRounded) {
      _lastRounded = rounded;
      HapticFeedback.selectionClick();
    }
  }

  void _onUp(Offset local, Offset velocity) {
    if (_travel < 12) {
      _onTap(local);
      return;
    }
    final r = Offset(local.dx, local.dy - _cy);
    final r2 = math.max(r.distanceSquared, 1600);
    final omega = (r.dx * velocity.dy - r.dy * velocity.dx) / r2;
    final itemsVel = (-omega / _stepRad).clamp(-14.0, 14.0);
    _snapTo((_ctrl.value + itemsVel * 0.10).round(), itemsVel);
  }

  void _onCancel() => _snapTo(_ctrl.value.round(), 0);

  void _onTap(Offset local) {
    final pos = _ctrl.value;
    var bestIndex = -1;
    var bestTarget = pos.round();
    var bestDist = 46.0;
    for (var i = 0; i < _count; i++) {
      final d = _wrap(i - pos);
      final a = d * _stepRad;
      if (a.abs() > math.pi / 2) continue;
      final p = Offset(math.cos(a) * _rr, _cy + math.sin(a) * _rr);
      final dist = (p - local).distance;
      if (dist < bestDist) {
        bestDist = dist;
        bestIndex = i;
        bestTarget = (pos + d).round();
      }
    }
    if (bestIndex < 0) {
      _snapTo(pos.round(), 0);
      return;
    }
    if (bestTarget == pos.round() && _wrap(bestIndex - pos).abs() < 0.5) {
      // Item aktif di titik tengah: jalankan aksinya.
      HapticFeedback.lightImpact();
      widget.onAction(RingAction.values[bestIndex]);
    } else {
      // Item tidak aktif: putar ke tengah, belum dijalankan.
      HapticFeedback.selectionClick();
      _snapTo(bestTarget, 0);
    }
  }

  void _snapTo(int target, double velocity) {
    _ctrl.animateWith(
      SpringSimulation(_spring, _ctrl.value, target.toDouble(), velocity),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = RotaryActionRing.widthFor(widget.artRadius);
    final h = RotaryActionRing.heightFor(widget.artRadius);

    final content = SizedBox(
      width: w,
      height: h,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final pos = _ctrl.value;
          return Stack(
            children: [
              for (var i = 0; i < _count; i++) _buildItem(i, pos),
            ],
          );
        },
      ),
    );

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
    final d = _wrap(i - pos);
    final angle = d * _stepRad;
    if (angle.abs() > math.pi / 2 + 0.12) return const SizedBox.shrink();

    final action = RingAction.values[i];
    final t = Curves.easeOut.transform((1 - d.abs()).clamp(0.0, 1.0));
    final edgeFade = 1 - ((angle.abs() - 1.1) / 0.5).clamp(0.0, 1.0) * 0.8;
    final x = math.cos(angle) * _rr;
    final y = _cy + math.sin(angle) * _rr;
    final fav = action == RingAction.favorite && widget.isFavorite;
    final timerOn = action == RingAction.timer && widget.timerActive;
    final label = timerOn ? '${_label(action)} •' : _label(action);

    return Positioned(
      left: x - _itemW / 2,
      top: y - _itemH / 2,
      width: _itemW,
      height: _itemH,
      child: Opacity(
        opacity: edgeFade,
        child: Semantics(
          button: true,
          selected: t > 0.5,
          label: _label(action),
          child: Center(
            child: Transform.scale(
              scale: 1 + 0.14 * t,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _iconFor(action, fav: fav),
                    size: 22,
                    color: Color.lerp(
                      _inactiveColor,
                      _activeColor,
                      t,
                    ),
                  ),
                  ClipRect(
                    child: Align(
                      heightFactor: t,
                      child: Opacity(
                        opacity: t,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            label,
                            maxLines: 1,
                            softWrap: false,
                            style: AppTypography.meta.copyWith(
                              fontSize: 9,
                              letterSpacing: 0.3,
                              fontWeight: FontWeight.w600,
                              color: _activeColor,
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

/// Recognizer yang langsung menang di gesture arena, supaya drag vertikal
/// pada ring tidak dicuri oleh gesture tutup bottom sheet pemutar.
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
    if (_pointer != null) return;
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
  String get debugDescription => 'eager action ring drag';
}
