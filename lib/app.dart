import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/router/app_router.dart';
import 'core/state/app_state.dart';
import 'core/theme/app_theme.dart';

/// Root widget: NARA Light Luxury Editorial theme (default) + Dark mode toggle + GoRouter.
class NaraApp extends ConsumerWidget {
  const NaraApp({super.key});

  static void _markSubtreeNeedsBuild(Element element) {
    element.markNeedsBuild();
    element.visitChildren(_markSubtreeNeedsBuild);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final activeTheme = AppTheme.forMode(mode);

    // Ensure every mounted widget (including const widgets, SliverList items,
    // and KeepAlive tab pages) re-evaluates AppColors/AppTypography on switch.
    ref.listen<ThemeMode>(themeModeProvider, (prev, next) {
      if (prev == next) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        _markSubtreeNeedsBuild(context as Element);
      });
    });

    return MaterialApp.router(
      title: 'NARA',
      debugShowCheckedModeBanner: false,
      themeMode: mode,
      theme: activeTheme,
      darkTheme: activeTheme,
      routerConfig: appRouter,
    );
  }
}
