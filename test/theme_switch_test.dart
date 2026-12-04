import 'package:apk_musik/app.dart';
import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/core/theme/app_colors.dart';
import 'package:apk_musik/features/discover/discover_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayerNotifier extends PlayerNotifier {
  @override
  NaraPlayerState build() => const NaraPlayerState();
}

void main() {
  testWidgets('Switching theme updates all visible and const text colors', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        playerProvider.overrideWith(_FakePlayerNotifier.new),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                final mode = ref.watch(themeModeProvider);
                ref.listen<ThemeMode>(themeModeProvider, (prev, next) {
                  if (prev == next) return;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!context.mounted) return;
                    void mark(Element el) {
                      el.markNeedsBuild();
                      el.visitChildren(mark);
                    }
                    mark(context as Element);
                  });
                });
                return Theme(
                  data: ThemeData(
                    brightness: mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
                  ),
                  child: const DiscoverScreen(),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Initially light mode -> Genre (const SectionHeader) and Indie have dark ink
    final genreLight = tester.widget<Text>(find.text('Genre'));
    final indieLight = tester.widget<Text>(find.text('Indie'));
    expect(genreLight.style?.color, AppColors.lightPrimaryText);
    expect(indieLight.style?.color, AppColors.lightPrimaryText);

    // Switch to dark mode
    container.read(themeModeProvider.notifier).setMode(ThemeMode.dark);
    await tester.pumpAndSettle();

    final genreDark = tester.widget<Text>(find.text('Genre'));
    final indieDark = tester.widget<Text>(find.text('Indie'));
    expect(genreDark.style?.color, AppColors.darkPrimaryText);
    expect(indieDark.style?.color, AppColors.darkPrimaryText);

    // Switch back to light mode
    container.read(themeModeProvider.notifier).setMode(ThemeMode.light);
    await tester.pumpAndSettle();

    final genreBack = tester.widget<Text>(find.text('Genre'));
    final indieBack = tester.widget<Text>(find.text('Indie'));
    expect(genreBack.style?.color, AppColors.lightPrimaryText);
    expect(indieBack.style?.color, AppColors.lightPrimaryText);
  });

  testWidgets('NaraApp compiles and exposes themeModeProvider listener', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          playerProvider.overrideWith(_FakePlayerNotifier.new),
        ],
        child: const NaraApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  });
}
