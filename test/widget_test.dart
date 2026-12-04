import 'package:apk_musik/app.dart';
import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Silent stand-in for PlayerNotifier. The real one needs the just_audio and
/// audio_service platform channels, which do not exist in widget tests.
class _FakePlayerNotifier extends PlayerNotifier {
  @override
  NaraPlayerState build() => const NaraPlayerState();

  @override
  Future<void> play(Track track) async {}

  @override
  Future<void> playCustomQueue(
    List<Track> customQueue, [
    int startIndex = 0,
    bool loopQueue = false,
  ]) async {}

  @override
  Future<void> skipToQueueItem(int index) async {}

  @override
  Future<void> toggle() async {}

  @override
  Future<void> next() async {}

  @override
  Future<void> previous() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  void toggleShuffle() {}

  @override
  void cycleRepeat() {}
}

void main() {
  testWidgets('NARA: splash -> onboarding -> skip -> home with 4 tabs',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerProvider.overrideWith(_FakePlayerNotifier.new)],
        child: const NaraApp(),
      ),
    );

    // Splash shows the brand.
    expect(find.text('NARA'), findsOneWidget);

    // Wait for the splash timer (2.2s) and the route transition.
    await tester.pump(const Duration(milliseconds: 2300));
    await tester.pumpAndSettle();

    // Onboarding is visible with a skip action.
    expect(find.text('LEWATI'), findsOneWidget);

    await tester.tap(find.text('LEWATI'));
    await tester.pumpAndSettle();

    // Beranda dengan empat tab navigasi.
    expect(find.text('Beranda'), findsOneWidget);
    expect(find.text('Jelajah'), findsOneWidget);
    expect(find.text('Koleksi'), findsOneWidget);
    expect(find.text('Profil'), findsOneWidget);
  });
}
