import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/discover/discover_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/library/library_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/shell/shell_scaffold.dart';
import '../../features/shell/swipe_tab_view.dart';
import '../../features/splash/splash_screen.dart';

/// Ensures Splash is always the first screen rendered on cold start / hot restart,
/// and tracks whether the one-time Home reveal animation has already played
/// so switching tabs never replays it.
abstract final class SplashSession {
  static bool splashCompleted = false;
  static bool homeRevealCompleted = false;
  static bool navRevealCompleted = false;

  static void resetForSplash() {
    splashCompleted = false;
    homeRevealCompleted = false;
    navRevealCompleted = false;
  }
}

/// Seamless page wrapper with zero blank/cross-fade gap between Splash Exit and Home Reveal.
/// Both Splash Exit and Home Reveal share the exact same warm ivory background (#F7F6F2)
/// and coordinate their own internal AnimationControllers.
CustomTransitionPage<void> _seamlessPage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    transitionsBuilder: (context, animation, secondary, child) => child,
  );
}

final GoRouter appRouter = GoRouter(
  initialLocation: '/splash',
  redirect: (context, state) {
    final loc = state.matchedLocation;
    if (!SplashSession.splashCompleted && loc != '/splash') {
      return '/splash';
    }
    return null;
  },
  routes: [
    GoRoute(
      path: '/splash',
      pageBuilder: (context, state) => _seamlessPage(state, const SplashScreen()),
    ),
    GoRoute(
      path: '/onboarding',
      pageBuilder: (context, state) =>
          _seamlessPage(state, const OnboardingScreen()),
    ),
    StatefulShellRoute(
      navigatorContainerBuilder: (context, navigationShell, children) =>
          SwipeTabView(navigationShell: navigationShell, children: children),
      pageBuilder: (context, state, navigationShell) => _seamlessPage(
        state,
        ShellScaffold(navigationShell: navigationShell),
      ),
      branches: [
        StatefulShellBranch(
          preload: true,
          routes: [
            GoRoute(
              path: '/home',
              pageBuilder: (context, state) =>
                  _seamlessPage(state, const HomeScreen()),
            ),
          ],
        ),
        StatefulShellBranch(
          preload: true,
          routes: [
            GoRoute(
              path: '/discover',
              pageBuilder: (context, state) =>
                  _seamlessPage(state, const DiscoverScreen()),
            ),
          ],
        ),
        StatefulShellBranch(
          preload: true,
          routes: [
            GoRoute(
              path: '/library',
              pageBuilder: (context, state) =>
                  _seamlessPage(state, const LibraryScreen()),
            ),
          ],
        ),
        StatefulShellBranch(
          preload: true,
          routes: [
            GoRoute(
              path: '/profile',
              pageBuilder: (context, state) =>
                  _seamlessPage(state, const ProfileScreen()),
            ),
          ],
        ),
      ],
    ),
  ],
);
