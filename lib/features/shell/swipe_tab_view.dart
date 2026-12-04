import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Horizontal swipe container for the four main tabs.
///
/// Replaces the default IndexedStack of [StatefulShellRoute]. The single source
/// of truth for the active tab stays [StatefulNavigationShell.currentIndex]:
/// - swipe -> [PageView.onPageChanged] -> `goBranch` -> navbar updates
/// - tap   -> `goBranch` -> [didUpdateWidget] -> animates the [PageController]
class SwipeTabView extends StatefulWidget {
  const SwipeTabView({
    super.key,
    required this.navigationShell,
    required this.children,
  });

  final StatefulNavigationShell navigationShell;
  final List<Widget> children;

  static const Duration duration = Duration(milliseconds: 280);
  static const Curve curve = Curves.easeOutCubic;

  @override
  State<SwipeTabView> createState() => _SwipeTabViewState();
}

class _SwipeTabViewState extends State<SwipeTabView> {
  late final PageController _controller = PageController(
    initialPage: widget.navigationShell.currentIndex,
  );

  // Number of programmatic page animations in flight. While > 0, page-change
  // callbacks fired by intermediate pages are ignored so a tap from tab 0 to 3
  // doesn't bounce through tabs 1 and 2.
  int _programmaticRuns = 0;

  @override
  void didUpdateWidget(covariant SwipeTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_controller.hasClients) return;
    final target = widget.navigationShell.currentIndex;
    final current = _controller.page?.round() ?? target;
    if (current != target) {
      _jumpTo(target);
    }
  }

  void _jumpTo(int target) {
    _programmaticRuns++;
    try {
      _controller.jumpToPage(target);
    } finally {
      _programmaticRuns--;
    }
  }

  void _onPageChanged(int index) {
    if (_programmaticRuns > 0) return;
    if (index != widget.navigationShell.currentIndex) {
      widget.navigationShell.goBranch(index);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PageView(
      controller: _controller,
      onPageChanged: _onPageChanged,
      // Disable horizontal page-body swipe/slide; tab switching only happens via
      // Bottom Navigation tap or Bottom Navigation horizontal swipe (_GlassNavBar).
      physics: const NeverScrollableScrollPhysics(),
      children: [
        for (final child in widget.children) _KeepAlivePage(child: child),
      ],
    );
  }
}

/// Keeps each tab alive inside the PageView so scroll position and state are
/// preserved when it is swiped off-screen.
class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({required this.child});

  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
