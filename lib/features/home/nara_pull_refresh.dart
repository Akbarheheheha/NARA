import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/theme/app_colors.dart';

/// Garis logo NARA yang diturunkan dari PNG logo yang sudah ada di project.
///
/// `layers[0]` = siluet logo (garis luar logo itu sendiri, bukan contour
/// tambahan). `layers[1..]` = garis detail DI DALAM logo, mengikuti batas
/// terang-gelap pada bentuk N. Semua layer berupa segmen garis
/// (x1, y1, x2, y2) berkoordinat 0..1, sehingga bisa digambar sebagian demi
/// sebagian mengikuti jarak tarikan.
class NaraLogoOutline {
  NaraLogoOutline._(this.layers);

  final List<Float32List> layers;

  static const int _pad = 2;

  static Future<NaraLogoOutline?>? _cache;

  static Future<NaraLogoOutline?> load() => _cache ??= _build();

  static Future<NaraLogoOutline?> _build() async {
    try {
      final data = await rootBundle.load('assets/images/nara_logo.png');
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        targetWidth: 160,
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final w = image.width;
      final h = image.height;
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      codec.dispose();
      if (bytes == null) return null;
      return _trace(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        w,
        h,
      );
    } catch (_) {
      return null;
    }
  }

  static NaraLogoOutline? _trace(Uint8List rgba, int w, int h) {
    final gw = w + 2 * _pad;
    final gh = h + 2 * _pad;
    final mask = Uint8List(gw * gh);
    final lum = Float32List(gw * gh);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final g = (y + _pad) * gw + (x + _pad);
        if (rgba[i + 3] >= 128) mask[g] = 1;
        lum[g] = (rgba[i] * 0.299 + rgba[i + 1] * 0.587 + rgba[i + 2] * 0.114);
      }
    }

    final s = math.max(gw, gh).toDouble();
    final offX = (s - gw) / 2;
    final offY = (s - gh) / 2;
    final layers = <Float32List>[];

    // Layer 0: siluet logo asli.
    final alphaField = Float32List(gw * gh);
    for (var i = 0; i < alphaField.length; i++) {
      alphaField[i] = mask[i] == 1 ? 0 : 255;
    }
    final outline = _contour(alphaField, gw, gh, 127, null, s, offX, offY);
    if (outline == null) return null;
    layers.add(_order(outline, byAngle: true));

    // Inti logo (dikikis 2 px) supaya garis detail tidak menempel di tepi.
    final core = Uint8List(gw * gh);
    for (var y = 2; y < gh - 2; y++) {
      for (var x = 2; x < gw - 2; x++) {
        var ok = true;
        for (var dy = -2; dy <= 2 && ok; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            if (mask[(y + dy) * gw + (x + dx)] == 0) {
              ok = false;
              break;
            }
          }
        }
        if (ok) core[y * gw + x] = 1;
      }
    }

    // Luminance dihaluskan (blur 3x3) agar garis detail bersih.
    final smooth = Float32List(gw * gh);
    for (var y = 1; y < gh - 1; y++) {
      for (var x = 1; x < gw - 1; x++) {
        var sum = 0.0;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            sum += lum[(y + dy) * gw + (x + dx)];
          }
        }
        smooth[y * gw + x] = sum / 9;
      }
    }

    final samples = <double>[];
    for (var i = 0; i < core.length; i++) {
      if (core[i] == 1) samples.add(smooth[i]);
    }
    if (samples.length > 64) {
      samples.sort();
      final lo = samples[(samples.length * 0.05).floor()];
      final hi = samples[(samples.length * 0.95).floor()];
      if (hi - lo >= 30) {
        // Garis detail pada batas terang-gelap struktur N.
        for (final f in const [0.3, 0.55, 0.8]) {
          final seg =
              _contour(smooth, gw, gh, lo + (hi - lo) * f, core, s, offX, offY);
          if (seg != null) layers.add(_order(seg, byAngle: false));
        }
      }
    }
    return NaraLogoOutline._(layers);
  }

  /// Marching squares dengan interpolasi linear. Sel dilewati jika salah satu
  /// sudutnya tidak valid menurut [valid].
  static Float32List? _contour(
    Float32List f,
    int gw,
    int gh,
    double iso,
    Uint8List? valid,
    double s,
    double offX,
    double offY,
  ) {
    final pts = <double>[];
    final ex = Float64List(4);
    final ey = Float64List(4);

    void addSeg(int a, int b) {
      pts
        ..add((ex[a] + 0.5 + offX) / s)
        ..add((ey[a] + 0.5 + offY) / s)
        ..add((ex[b] + 0.5 + offX) / s)
        ..add((ey[b] + 0.5 + offY) / s);
    }

    for (var cy = 0; cy < gh - 1; cy++) {
      for (var cx = 0; cx < gw - 1; cx++) {
        final itl = cy * gw + cx;
        final itr = itl + 1;
        final ibl = itl + gw;
        final ibr = ibl + 1;
        if (valid != null &&
            (valid[itl] == 0 ||
                valid[itr] == 0 ||
                valid[ibl] == 0 ||
                valid[ibr] == 0)) {
          continue;
        }
        final ftl = f[itl];
        final ftr = f[itr];
        final fbr = f[ibr];
        final fbl = f[ibl];
        final idx = (ftl <= iso ? 8 : 0) +
            (ftr <= iso ? 4 : 0) +
            (fbr <= iso ? 2 : 0) +
            (fbl <= iso ? 1 : 0);
        if (idx == 0 || idx == 15) continue;

        // Titik potong di sisi sel: 0 = atas, 1 = kanan, 2 = bawah, 3 = kiri.
        if ((ftl <= iso) != (ftr <= iso)) {
          ex[0] = cx + (iso - ftl) / (ftr - ftl);
          ey[0] = cy.toDouble();
        }
        if ((ftr <= iso) != (fbr <= iso)) {
          ex[1] = cx + 1.0;
          ey[1] = cy + (iso - ftr) / (fbr - ftr);
        }
        if ((fbl <= iso) != (fbr <= iso)) {
          ex[2] = cx + (iso - fbl) / (fbr - fbl);
          ey[2] = cy + 1.0;
        }
        if ((ftl <= iso) != (fbl <= iso)) {
          ex[3] = cx.toDouble();
          ey[3] = cy + (iso - ftl) / (fbl - ftl);
        }

        switch (idx) {
          case 1:
          case 14:
            addSeg(3, 2);
          case 2:
          case 13:
            addSeg(2, 1);
          case 3:
          case 12:
            addSeg(3, 1);
          case 4:
          case 11:
            addSeg(0, 1);
          case 6:
          case 9:
            addSeg(0, 2);
          case 7:
          case 8:
            addSeg(3, 0);
          case 5:
            addSeg(0, 1);
            addSeg(3, 2);
          case 10:
            addSeg(3, 0);
            addSeg(2, 1);
        }
      }
    }

    final n = pts.length ~/ 4;
    if (n < 8) return null;
    return Float32List.fromList(pts);
  }

  /// Urutan menggambar: siluet searah jarum jam dari atas; garis detail dari
  /// kiri ke kanan, seperti huruf N sedang ditulis.
  static Float32List _order(Float32List pts, {required bool byAngle}) {
    final n = pts.length ~/ 4;
    final key = List<double>.filled(n, 0);
    if (byAngle) {
      var sx = 0.0, sy = 0.0;
      for (var i = 0; i < n; i++) {
        sx += (pts[i * 4] + pts[i * 4 + 2]) / 2;
        sy += (pts[i * 4 + 1] + pts[i * 4 + 3]) / 2;
      }
      final cx = sx / n;
      final cy = sy / n;
      for (var i = 0; i < n; i++) {
        final mx = (pts[i * 4] + pts[i * 4 + 2]) / 2;
        final my = (pts[i * 4 + 1] + pts[i * 4 + 3]) / 2;
        var a = math.atan2(my - cy, mx - cx) + math.pi / 2;
        if (a < 0) a += 2 * math.pi;
        key[i] = a;
      }
    } else {
      for (var i = 0; i < n; i++) {
        key[i] = (pts[i * 4] + pts[i * 4 + 2]) / 2;
      }
    }
    final order = List<int>.generate(n, (i) => i)
      ..sort((a, b) => key[a].compareTo(key[b]));
    final out = Float32List(n * 4);
    for (var k = 0; k < n; k++) {
      final i = order[k];
      out[k * 4] = pts[i * 4];
      out[k * 4 + 1] = pts[i * 4 + 1];
      out[k * 4 + 2] = pts[i * 4 + 2];
      out[k * 4 + 3] = pts[i * 4 + 3];
    }
    return out;
  }
}

/// State visual pull-to-refresh. Hanya painter yang mendengarkan model ini,
/// jadi isi Beranda tidak di-rebuild per frame.
class _PullModel extends ChangeNotifier {
  /// Jarak overscroll saat ini (px, >= 0), dibaca dari posisi scroll.
  double pull = 0;

  /// Progres menggambar logo 0..1.
  double progress = 0;
  bool complete = false;
  bool hiding = false;
  double scale = 1;

  void update({
    double? pull,
    double? progress,
    bool? complete,
    bool? hiding,
    double? scale,
  }) {
    this.pull = pull ?? this.pull;
    this.progress = progress ?? this.progress;
    this.complete = complete ?? this.complete;
    this.hiding = hiding ?? this.hiding;
    this.scale = scale ?? this.scale;
    notifyListeners();
  }
}

/// Bouncing physics yang menahan posisi overscroll selama refresh berjalan.
/// Posisi tetap murni overscroll (pixels < 0), tidak pernah menjadi offset
/// permanen: saat refresh selesai, spring bawaan mengembalikannya ke 0.
class _HoldPhysics extends BouncingScrollPhysics {
  const _HoldPhysics({super.parent, required this.holding, required this.holdAt});

  final bool Function() holding;
  final double holdAt;

  @override
  _HoldPhysics applyTo(ScrollPhysics? ancestor) => _HoldPhysics(
        parent: buildParent(ancestor),
        holding: holding,
        holdAt: holdAt,
      );

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) => true;

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if (holding() && position.pixels < -holdAt) {
      return ScrollSpringSimulation(
        spring,
        position.pixels,
        -holdAt,
        0,
        tolerance: toleranceFor(position),
      );
    }
    return super.createBallisticSimulation(position, velocity);
  }
}

/// Pull-to-refresh khusus Beranda NARA berbasis overscroll. Logo digambar di
/// strip kecil di belakang konten; konten hanya terdorong oleh overscroll.
/// Refresh hanya berjalan saat jari dilepas setelah progres penuh, dan hanya
/// sekali per gesture.
class NaraPullRefresh extends StatefulWidget {
  const NaraPullRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
  });

  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  State<NaraPullRefresh> createState() => _NaraPullRefreshState();
}

class _NaraPullRefreshState extends State<NaraPullRefresh>
    with SingleTickerProviderStateMixin {
  /// Jarak overscroll (px) sampai logo utuh dan refresh siap.
  static const double _fullPull = 100;

  /// Posisi overscroll yang ditahan saat refresh berjalan.
  static const double _hold = 56;

  /// Tinggi strip logo di belakang konten (bukan overlay, tidak menutupi).
  static const double _areaHeight = 120;

  /// Logo dipertahankan minimal selama ini sebagai umpan balik visual.
  static const Duration _minRefresh = Duration(milliseconds: 700);

  final _PullModel _model = _PullModel();
  late final AnimationController _bump = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  late final ScrollPhysics _physics = _HoldPhysics(
    holding: () => _armed || _refreshing,
    holdAt: _hold,
  );
  NaraLogoOutline? _outline;
  ScrollPosition? _position;
  bool _dragging = false;
  bool _armed = false;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    // Efek settle sangat kecil ketika threshold tercapai.
    _bump.addListener(
      () => _model.update(scale: 1 + 0.03 * math.sin(math.pi * _bump.value)),
    );
    NaraLogoOutline.load().then((o) {
      if (mounted) setState(() => _outline = o);
    });
  }

  @override
  void dispose() {
    _bump.dispose();
    _model.dispose();
    super.dispose();
  }

  void _sync(double pull) {
    final progress = (pull / _fullPull).clamp(0.0, 1.0);
    if (_dragging && !_refreshing) {
      final now = progress >= 1;
      if (now && !_armed) {
        _armed = true;
        HapticFeedback.selectionClick();
        _bump.forward(from: 0);
      } else if (!now) {
        _armed = false;
      }
    }
    if (_model.hiding && pull <= 2.0 && !_refreshing) {
      _model.update(pull: 0, progress: 0, complete: false, hiding: false);
    } else {
      _model.update(pull: pull, progress: progress);
    }
  }

  void _release() {
    _dragging = false;
    if (_armed && !_refreshing) {
      _armed = false;
      _startRefresh();
    } else {
      _armed = false;
    }
  }

  Future<void> _startRefresh() async {
    _refreshing = true;
    _model.update(complete: true, hiding: false);
    try {
      await Future.wait<void>([
        widget.onRefresh().timeout(const Duration(seconds: 12)),
        Future<void>.delayed(_minRefresh),
      ]);
    } catch (_) {
      // Kegagalan / timeout jaringan tidak boleh membuat pull-to-refresh macet.
    } finally {
      _refreshing = false;
    }
    if (!mounted) return;
    _model.update(hiding: true);
    final pos = _position;
    if (pos == null || pos.pixels >= -2.0) {
      _model.update(pull: 0, progress: 0, complete: false, hiding: false);
    } else if (!_dragging) {
      // Spring bawaan mengembalikan overscroll ke 0, tanpa jump.
      if (pos is ScrollPositionWithSingleContext) pos.goBallistic(0);
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final ctx = n.context;
    if (ctx != null) _position = Scrollable.maybeOf(ctx)?.position;
    if (n is ScrollStartNotification) {
      _dragging = n.dragDetails != null;
      if (_dragging && !_refreshing && (_model.hiding || _model.complete)) {
        _model.update(complete: false, hiding: false);
      }
    } else if (n is ScrollUpdateNotification) {
      if (n.dragDetails != null) {
        _dragging = true;
      } else if (_dragging) {
        _release();
      }
    } else if (n is ScrollEndNotification) {
      if (_dragging) _release();
      if (!_refreshing && n.metrics.pixels >= -2.0) {
        _model.update(pull: 0, progress: 0, complete: false, hiding: false);
      }
    }
    _sync(math.max(0.0, -n.metrics.pixels));
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context).copyWith(
      overscroll: false,
      physics: _physics,
    );
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: _areaHeight,
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _OutlinePainter(
                  model: _model,
                  outline: _outline,
                  color: AppColors.ivory,
                  hold: _hold,
                ),
              ),
            ),
          ),
        ),
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: ScrollConfiguration(behavior: behavior, child: widget.child),
        ),
      ],
    );
  }
}

class _OutlinePainter extends CustomPainter {
  _OutlinePainter({
    required this.model,
    required this.outline,
    required this.color,
    required this.hold,
  }) : super(repaint: model);

  final _PullModel model;
  final NaraLogoOutline? outline;
  final Color color;
  final double hold;

  /// Ukuran kotak logo dalam px (tetap konstan, tidak membesar dari kecil).
  static const double _maxBox = 40;

  static const double _silhouetteSpan = 0.65;
  static const double _detailStart = 0.35;
  static const double _detailStagger = 0.15;
  static const double _detailSpan = 0.35;
  static const List<double> _detailAlpha = [0.55, 0.7, 0.85];

  final Paint _paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final o = outline;
    if (o == null) return;
    final pull = model.pull;
    final p = model.complete ? 1.0 : model.progress;
    final opacity = (p / 0.10).clamp(0.0, 1.0);
    if (opacity <= 0 || pull < 6) return;

    const box = _maxBox;

    // Saat menghilang, garis detail lepas lebih dulu, siluet terakhir.
    final hideT = model.hiding ? (1 - pull / hold).clamp(0.0, 1.0) : 0.0;
    final layers = o.layers;

    canvas.save();
    // Clip ke area strip overscroll supaya logo tetap ukuran penuh sambil tergambar bertahap.
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, pull));
    canvas.translate(size.width / 2, math.min(pull / 2, 40.0));
    canvas.scale(model.scale);
    canvas.translate(-box / 2, -box / 2);
    canvas.scale(box);
    for (var i = 0; i < layers.length; i++) {
      final isSilhouette = i == 0;
      final double t;
      if (isSilhouette) {
        t = (p / _silhouetteSpan).clamp(0.0, 1.0);
      } else {
        t = ((p - _detailStart - (i - 1) * _detailStagger) / _detailSpan)
            .clamp(0.0, 1.0);
      }
      if (t <= 0) continue;
      var a = (isSilhouette
              ? 1.0
              : _detailAlpha[math.min(i - 1, _detailAlpha.length - 1)]) *
          opacity;
      if (!isSilhouette) {
        final f = ((hideT - (i - 1) * 0.1) / 0.4).clamp(0.0, 1.0);
        a *= 1 - f;
      }
      if (a <= 0.01) continue;
      final seg = layers[i];
      final count = ((seg.length ~/ 4) * t).floor();
      if (count <= 0) continue;
      _paint
        ..color = color.withValues(alpha: a)
        ..strokeWidth = (isSilhouette ? 1.4 : 1.0) / box;
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(seg, 0, count * 4),
        _paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OutlinePainter old) =>
      old.outline != outline || old.color != color;
}
