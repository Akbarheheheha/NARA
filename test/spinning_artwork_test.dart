import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/shared/widgets/artwork_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('NaraPlayerState.isAudioFlowing is false when paused, buffering, or errored', () {
    expect(const NaraPlayerState(isPlaying: true).isAudioFlowing, isTrue);
    expect(const NaraPlayerState(isPlaying: false).isAudioFlowing, isFalse);
    expect(
      const NaraPlayerState(isPlaying: true, isBuffering: true).isAudioFlowing,
      isFalse,
    );
    expect(
      const NaraPlayerState(isPlaying: true, error: 'Network error').isAudioFlowing,
      isFalse,
    );
  });

  testWidgets('SpinningArtwork rotates when spinning=true and freezes when spinning=false', (tester) async {
    VinylSpinClock.resetForTest();
    Future<void> pumpSpinning(bool spinning) {
      return tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SpinningArtwork(
              spinning: spinning,
              duration: const Duration(seconds: 4),
              child: const SizedBox(width: 48, height: 48),
            ),
          ),
        ),
      );
    }

    await pumpSpinning(true);
    await tester.pump(const Duration(seconds: 1));
    final rot1 = tester.widget<RotationTransition>(find.byType(RotationTransition));
    final angleWhilePlaying = rot1.turns.value;
    expect(angleWhilePlaying, greaterThan(0));

    // Pause -> freezes at current angle
    await pumpSpinning(false);
    final pausedAngle = tester
        .widget<RotationTransition>(find.byType(RotationTransition))
        .turns
        .value;
    await tester.pump(const Duration(seconds: 1));
    final afterPauseAngle = tester
        .widget<RotationTransition>(find.byType(RotationTransition))
        .turns
        .value;
    expect(afterPauseAngle, pausedAngle);
  });

  testWidgets('SpinningArtwork continues from last rotation angle after remount', (tester) async {
    VinylSpinClock.resetForTest();
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SpinningArtwork(
            spinning: true,
            duration: Duration(seconds: 4),
            child: SizedBox(width: 48, height: 48),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );

    // Unmount (like closing Full Player) and pause briefly
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    VinylSpinClock.setSpinning(false, const Duration(seconds: 4));
    final savedTurns = VinylSpinClock.currentTurns(const Duration(seconds: 4));
    expect(savedTurns, greaterThan(0));

    // Remount (like reopening Full Player) -> resumes from savedTurns, not 0.0
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SpinningArtwork(
            spinning: true,
            duration: Duration(seconds: 4),
            child: SizedBox(width: 48, height: 48),
          ),
        ),
      ),
    );
    final resumedTurns = tester
        .widget<RotationTransition>(find.byType(RotationTransition))
        .turns
        .value;
    expect(resumedTurns, greaterThanOrEqualTo(savedTurns));
  });
}
