import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:apk_musik/shared/widgets/mini_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeProgressPlayerNotifier extends PlayerNotifier {
  _FakeProgressPlayerNotifier(this._initial);

  final NaraPlayerState _initial;

  @override
  NaraPlayerState build() => _initial;
}

void main() {
  testWidgets('MiniPlayerDock displays progress bar matching playback position/duration', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    const track = Track(
      id: 'mp-1',
      title: 'Lagu Mini',
      artist: 'Artis Mini',
      album: 'Album',
      duration: Duration(seconds: 200),
      source: TrackSource.streaming,
    );

    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        playerProvider.overrideWith(
          () => _FakeProgressPlayerNotifier(
            const NaraPlayerState(
              current: track,
              isPlaying: true,
              position: Duration(seconds: 50),
              duration: Duration(seconds: 200),
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: MiniPlayerDock(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, closeTo(0.25, 0.001));
  });
}
