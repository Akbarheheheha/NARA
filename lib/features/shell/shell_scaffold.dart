import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/widgets/mini_player.dart';
import '../player/now_playing_screen.dart';
import '../widget/widget_bridge.dart';
import '../widget/widget_dispatcher.dart';

/// Sliding indicator timing: ~360ms with a gentle overshoot (subtle spring).
const Duration _kIndicatorDuration = Duration(milliseconds: 360);
const Curve _kIndicatorCurve = Cubic(0.34, 1.3, 0.64, 1.0);

/// Root scaffold for the four main tabs.
/// The mini-player lives here so it persists across tab changes.
/// The bottom navigation is a floating liquid-glass pill: content scrolls
/// behind it and is softly blurred, and fades in last during the Home Reveal.
class ShellScaffold extends ConsumerStatefulWidget {
  const ShellScaffold({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const _items = <_NavItem>[
    _NavItem(Icons.home_outlined, Icons.home_rounded, 'Beranda'),
    _NavItem(Icons.explore_outlined, Icons.explore_rounded, 'Jelajah'),
    _NavItem(
      Icons.library_music_outlined,
      Icons.library_music_rounded,
      'Koleksi',
    ),
    _NavItem(Icons.person_outline_rounded, Icons.person_rounded, 'Profil'),
  ];

  @override
  ConsumerState<ShellScaffold> createState() => _ShellScaffoldState();
}

class _ShellScaffoldState extends ConsumerState<ShellScaffold>
    with SingleTickerProviderStateMixin {
  late final AnimationController _navController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 580),
  );

  late final Animation<double> _navFade;
  late final Animation<Offset> _navSlide;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    final curve = CurvedAnimation(
      parent: _navController,
      curve: const Interval(350 / 580, 1.0, curve: Curves.easeOutCubic),
    );
    _navFade = curve;
    _navSlide = Tween<Offset>(
      begin: const Offset(0, 0.10),
      end: Offset.zero,
    ).animate(curve);

    if (SplashSession.navRevealCompleted) {
      _navController.value = 1.0;
    }

    // NARA Quick Actions widget: jalankan aksi tertahan (cold start) dan
    // dengarkan tap widget saat app sudah hidup.
    WidgetBridge.listenForPending(_drainWidgetAction);
    WidgetsBinding.instance.addPostFrameCallback((_) => _drainWidgetAction());
  }

  void _drainWidgetAction() {
    if (!mounted) return;
    WidgetActionDispatcher.drainPending(
      context: context,
      ref: ref,
      shell: widget.navigationShell,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (SplashSession.navRevealCompleted ||
        MediaQuery.disableAnimationsOf(context)) {
      _navController.value = 1.0;
      SplashSession.navRevealCompleted = true;
    } else {
      SplashSession.navRevealCompleted = true;
      _navController.forward();
    }
  }

  @override
  void dispose() {
    _navController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(themeModeProvider);
    final bgState = ref.watch(appBackgroundProvider);
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final navigationShell = widget.navigationShell;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        extendBody: true,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (bgState.hasCustomBackground) ...[
              Image.file(
                File(bgState.imagePath!),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
              ColoredBox(
                color: AppColors.obsidian.withValues(
                  alpha: bgState.overlayOpacity,
                ),
              ),
            ],
            navigationShell,
          ],
        ),
        bottomNavigationBar: FadeTransition(
          opacity: _navFade,
          child: SlideTransition(
            position: _navSlide,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                MiniPlayerDock(
                  onOpen: () => showNowPlayingSheet(context),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    AppSpacing.sm,
                    20,
                    AppSpacing.md + bottomInset,
                  ),
                  child: _GlassNavBar(
                    items: ShellScaffold._items,
                    currentIndex: navigationShell.currentIndex,
                    onTap: (index) {
                      FocusManager.instance.primaryFocus?.unfocus();
                      navigationShell.goBranch(
                        index,
                        initialLocation: index == navigationShell.currentIndex,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.icon, this.activeIcon, this.label);

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// Draggable nav bar. While the finger is down the single sliding pill follows
/// it continuously (1:1, no animation, clamped to the first/last tab). On
/// release the pill springs to the nearest tab and [onTap] (-> goBranch) is
/// called, so currentIndex stays the single source of truth and the PageView
/// follows it.
class _GlassNavBar extends StatefulWidget {
  const _GlassNavBar({
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  final List<_NavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  State<_GlassNavBar> createState() => _GlassNavBarState();
}

class _GlassNavBarState extends State<_GlassNavBar> {
  // Horizontal padding of the bar's inner area (matches the Container padding).
  static const double _innerPadding = 8;

  // Pill position in slot units (0 .. items.length - 1) while dragging;
  // null when the pill is controlled by currentIndex.
  double? _dragPos;

  double get _maxPos => (widget.items.length - 1).toDouble();

  double _slotWidth() {
    final width = context.size?.width ?? 0;
    return (width - _innerPadding * 2) / widget.items.length;
  }

  void _onDragStart(DragStartDetails details) {
    setState(() => _dragPos = widget.currentIndex.toDouble());
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final pos = _dragPos;
    final slot = _slotWidth();
    if (pos == null || slot <= 0) return;
    setState(() {
      _dragPos = (pos + details.delta.dx / slot).clamp(0.0, _maxPos).toDouble();
    });
  }

  void _finishDrag() {
    final pos = _dragPos;
    if (pos == null) return;
    final index = pos.round().clamp(0, widget.items.length - 1);
    setState(() => _dragPos = null);
    if (index != widget.currentIndex) widget.onTap(index);
  }

  @override
  Widget build(BuildContext context) {
    final dragging = _dragPos != null;
    final pillPosition = _dragPos ?? widget.currentIndex.toDouble();
    final selectedIndex = dragging
        ? pillPosition.round().clamp(0, widget.items.length - 1)
        : widget.currentIndex;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: _onDragStart,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: (_) => _finishDrag(),
      onHorizontalDragCancel: _finishDrag,
      child: _GlassNavBarBody(
        items: widget.items,
        selectedIndex: selectedIndex,
        pillPosition: pillPosition,
        followFinger: dragging,
        onTap: widget.onTap,
      ),
    );
  }
}

/// Liquid glass pill: backdrop blur + translucent tint + bright rim + soft shadow.
/// A single active indicator slides behind the buttons to the selected tab.
class _GlassNavBarBody extends StatelessWidget {
  const _GlassNavBarBody({
    required this.items,
    required this.selectedIndex,
    required this.pillPosition,
    required this.followFinger,
    required this.onTap,
  });

  final List<_NavItem> items;

  /// Tab whose icon and label are shown as active.
  final int selectedIndex;

  /// Indicator position in slot units (0 .. items.length - 1).
  final double pillPosition;

  /// True while dragging: the indicator follows the finger without animation.
  final bool followFinger;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    const radius = 32.0;

    final tintTop = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.72);
    final tintBottom = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.white.withValues(alpha: 0.42);
    final rim = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.85);
    final activeFill = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.white.withValues(alpha: 0.95);

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = (reduceMotion || followFinger)
        ? Duration.zero
        : _kIndicatorDuration;

    // Horizontal alignment (-1..1) that places the indicator at [pillPosition].
    final indicatorX = items.length > 1
        ? -1.0 + 2.0 * pillPosition / (items.length - 1)
        : 0.0;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.10),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
          child: Container(
            height: 68,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [tintTop, tintBottom],
              ),
              border: Border.all(color: rim, width: 1),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // One sliding indicator, never recreated per tap.
                AnimatedAlign(
                  duration: duration,
                  curve: _kIndicatorCurve,
                  alignment: Alignment(indicatorX, 0),
                  child: FractionallySizedBox(
                    widthFactor: 1 / items.length,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        color: activeFill,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: isDark ? 0.25 : 0.06),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(
                        child: _GlassNavButton(
                          item: items[i],
                          selected: i == selectedIndex,
                          onTap: () => onTap(i),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassNavButton extends StatelessWidget {
  const _GlassNavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final target = selected ? AppColors.ivory : AppColors.secondary;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.expand(
          // Icon + label colour follows the indicator in sync.
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: target),
            duration: reduceMotion ? Duration.zero : _kIndicatorDuration,
            curve: Curves.easeOut,
            builder: (context, animated, _) {
              final color = animated ?? target;
              return Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    selected ? item.activeIcon : item.icon,
                    size: 22,
                    color: color,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.label,
                    maxLines: 1,
                    style: AppTypography.headingMedium.copyWith(
                      fontSize: 10.5,
                      letterSpacing: 0,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
