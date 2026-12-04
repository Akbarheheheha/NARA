import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_router.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../data/mock/mock_data.dart';

/// Soft overshoot: rises slightly past the target, then settles.
class _SoftOvershoot extends Curve {
  const _SoftOvershoot();

  static const double _s = 2.0;

  @override
  double transformInternal(double t) {
    final u = t - 1.0;
    return u * u * ((_s + 1) * u + _s) + 1.0;
  }
}

/// Reveals its child from left to right without moving or resizing it.
class _RevealClipper extends CustomClipper<Rect> {
  const _RevealClipper(this.progress);

  final double progress;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * progress.clamp(0.0, 1.0), size.height);

  @override
  bool shouldReclip(covariant _RevealClipper oldClipper) =>
      oldClipper.progress != progress;
}

/// Brand moment:
/// - NARA ribbon mark fades & scales in smoothly.
/// - Letters N-A-R-A spring in one by one, tagline reveals left to right.
/// - Short hold while pre-caching Home hero artwork & warming backend catalog.
/// - 300ms Seamless Editorial Exit: logo scales 1.0 -> 0.96, slides slightly
///   upward, and fades out while keeping the warm ivory background solid.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  // Timeline (milliseconds on a single controller).
  static const double _logoAt = 40;
  static const double _logoDuration = 420;
  static const double _firstLetterAt = 160;
  static const double _letterStagger = 95;
  static const double _letterDuration = 440; // spring settle
  static const double _taglineAt = 820;
  static const double _taglineDuration = 660;
  static const double _holdUntil = 1920; // hold after tagline
  static const double _totalMs = 2220; // 300ms exit (within 250-350ms target)
  static const double _travel = 16; // px letters rise from

  static const String _word = 'NARA';

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2220),
  );

  late final Animation<double> _logoFade;
  late final Animation<double> _logoScale;
  late final List<Animation<double>> _letterMove;
  late final List<Animation<double>> _letterFade;
  late final Animation<double> _taglineReveal;
  late final Animation<double> _taglineFade;
  late final Animation<double> _exitOpacity;
  late final Animation<double> _exitScale;
  late final Animation<Offset> _exitSlide;

  bool _started = false;

  Interval _span(double startMs, double durationMs, Curve curve) => Interval(
        startMs / _totalMs,
        (startMs + durationMs) / _totalMs,
        curve: curve,
      );

  @override
  void initState() {
    super.initState();
    SplashSession.resetForSplash();

    final logoCurve = CurvedAnimation(
      parent: _controller,
      curve: _span(_logoAt, _logoDuration, Curves.easeOutCubic),
    );
    _logoFade = logoCurve;
    _logoScale = Tween<double>(begin: 0.92, end: 1.0).animate(logoCurve);

    _letterMove = [];
    _letterFade = [];
    for (var i = 0; i < _word.length; i++) {
      final start = _firstLetterAt + _letterStagger * i;
      _letterMove.add(
        CurvedAnimation(
          parent: _controller,
          curve: _span(start, _letterDuration, const _SoftOvershoot()),
        ),
      );
      _letterFade.add(
        CurvedAnimation(
          parent: _controller,
          curve: _span(start, 250, Curves.easeOut),
        ),
      );
    }

    _taglineReveal = CurvedAnimation(
      parent: _controller,
      curve: _span(_taglineAt, _taglineDuration, Curves.easeOutCubic),
    );
    _taglineFade = CurvedAnimation(
      parent: _controller,
      curve: _span(_taglineAt, 400, Curves.easeOut),
    );

    // 300ms Splash Exit: scale 1.0 -> 0.96, upward drift, smooth opacity fade.
    final exit = CurvedAnimation(
      parent: _controller,
      curve: _span(_holdUntil, _totalMs - _holdUntil, Curves.easeInOutCubic),
    );
    _exitOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(exit);
    _exitScale = Tween<double>(begin: 1.0, end: 0.96).animate(exit);
    _exitSlide = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(0, -0.14),
    ).animate(exit);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _precacheHomeImages();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _run(reduceMotion);
  }

  void _precacheHomeImages() {
    final urls = <String?>[
      MockData.playlists.first.artworkUrl,
      'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=200&q=80',
      for (final t in MockData.tracks.take(4)) t.artworkUrl,
    ];
    for (final url in urls) {
      if (url != null && url.isNotEmpty) {
        precacheImage(CachedNetworkImageProvider(url), context)
            .catchError((_) {});
      }
    }
  }

  Future<void> _run(bool reduceMotion) async {
    if (reduceMotion) {
      _controller.value = (_taglineAt + _taglineDuration) / _totalMs;
    }
    await _controller.forward();
    if (!mounted) return;
    SplashSession.splashCompleted = true;
    final done = ref.read(onboardingDoneProvider);
    context.go(done ? '/home' : '/onboarding');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _letter(int i) {
    final style = AppTypography.brand.copyWith(
      fontSize: 34,
      letterSpacing: 12,
    );
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final dy = (1 - _letterMove[i].value) * _travel;
        return Opacity(
          opacity: _letterFade[i].value.clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(0, dy), child: child),
        );
      },
      child: Text(_word[i], style: style),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: AppColors.obsidian,
      body: Center(
        child: FadeTransition(
          opacity: _exitOpacity,
          child: SlideTransition(
            position: reduceMotion
                ? const AlwaysStoppedAnimation<Offset>(Offset.zero)
                : _exitSlide,
            child: ScaleTransition(
              scale: reduceMotion
                  ? const AlwaysStoppedAnimation<double>(1.0)
                  : _exitScale,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FadeTransition(
                    opacity: _logoFade,
                    child: ScaleTransition(
                      scale: reduceMotion
                          ? const AlwaysStoppedAnimation<double>(1.0)
                          : _logoScale,
                      child: Image.asset(
                        'assets/images/nara_logo.png',
                        width: 88,
                        height: 88,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Semantics(
                    label: 'NARA',
                    excludeSemantics: true,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        const Opacity(
                          opacity: 0,
                          child: Text('NARA', style: TextStyle(fontSize: 1)),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < _word.length; i++) _letter(i),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm + 4),
                  AnimatedBuilder(
                    animation: _taglineReveal,
                    builder: (context, child) => ClipRect(
                      clipper: _RevealClipper(_taglineReveal.value),
                      child: child,
                    ),
                    child: FadeTransition(
                      opacity: _taglineFade,
                      child: Text(
                        'Musik, tanpa gangguan.',
                        style: AppTypography.meta,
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
