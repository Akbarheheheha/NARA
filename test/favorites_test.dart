import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:apk_musik/features/library/library_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayerNotifier extends PlayerNotifier {
  @override
  NaraPlayerState build() => const NaraPlayerState();
}

void main() {
  test('Favoriting remote track persists snapshot across reload and unfavoriting removes it', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    const remoteTrack = Track(
      id: 'yt-remote-fav-1',
      title: 'Lagu Dari Jelajah',
      artist: 'Artis Remote',
      album: 'Album Remote',
      duration: Duration(minutes: 3, seconds: 20),
      source: TrackSource.streaming,
    );

    final c1 = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        playerProvider.overrideWith(_FakePlayerNotifier.new),
      ],
    );
    addTearDown(c1.dispose);

    c1.read(favoritesProvider.notifier).toggle(remoteTrack.id, track: remoteTrack);

    final favs1 = c1.read(favoriteTracksProvider);
    expect(favs1.any((t) => t.id == remoteTrack.id && t.isFavorite), isTrue);

    // Simulate app restart with a fresh ProviderContainer
    final c2 = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        playerProvider.overrideWith(_FakePlayerNotifier.new),
      ],
    );
    addTearDown(c2.dispose);

    final favs2 = c2.read(favoriteTracksProvider);
    expect(favs2.any((t) => t.id == remoteTrack.id && t.title == 'Lagu Dari Jelajah'), isTrue);

    // Unfavorite removes ID and snapshot
    c2.read(favoritesProvider.notifier).toggle(remoteTrack.id, track: remoteTrack);
    expect(c2.read(favoritesProvider), isNot(contains(remoteTrack.id)));
    expect(c2.read(favoriteTracksProvider).any((t) => t.id == remoteTrack.id), isFalse);
  });

  testWidgets('LibraryScreen Favorit tab shows favorited remote track and updates on toggle', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    const remoteTrack = Track(
      id: 'yt-fav-widget',
      title: 'Lagu Favoritku',
      artist: 'Penyanyi Favorit',
      album: 'Album',
      duration: Duration(minutes: 3),
      source: TrackSource.streaming,
    );

    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        playerProvider.overrideWith(_FakePlayerNotifier.new),
      ],
    );
    addTearDown(container.dispose);

    container.read(favoritesProvider.notifier).toggle(remoteTrack.id, track: remoteTrack);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: LibraryScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Favorit'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Favorit'));
    await tester.pumpAndSettle();

    expect(find.text('Lagu Favoritku'), findsOneWidget);

    // Tap heart button to unfavorite -> disappears from Favorit tab
    await tester.tap(find.byTooltip('Hapus favorit'));
    await tester.pumpAndSettle();

    expect(find.text('Lagu Favoritku'), findsNothing);
    expect(find.text('Belum ada favorit'), findsOneWidget);
  });

  test('favoriteTracksProvider orders favorites from newest to oldest across reload', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    const t1 = Track(
      id: 'fav-1',
      title: 'Pertama',
      artist: 'Artis',
      album: 'Album',
      duration: Duration(minutes: 3),
      source: TrackSource.streaming,
    );
    const t2 = Track(
      id: 'fav-2',
      title: 'Kedua',
      artist: 'Artis',
      album: 'Album',
      duration: Duration(minutes: 3),
      source: TrackSource.streaming,
    );
    const t3 = Track(
      id: 'fav-3',
      title: 'Ketiga',
      artist: 'Artis',
      album: 'Album',
      duration: Duration(minutes: 3),
      source: TrackSource.streaming,
    );

    final c1 = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        playerProvider.overrideWith(_FakePlayerNotifier.new),
      ],
    );
    addTearDown(c1.dispose);

    final notifier = c1.read(favoritesProvider.notifier);
    notifier.toggle(t1.id, track: t1);
    notifier.toggle(t2.id, track: t2);
    notifier.toggle(t3.id, track: t3);

    expect(
      c1.read(favoriteTracksProvider).map((t) => t.id).toList(),
      ['fav-3', 'fav-2', 'fav-1'],
    );

    final c2 = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        playerProvider.overrideWith(_FakePlayerNotifier.new),
      ],
    );
    addTearDown(c2.dispose);

    expect(
      c2.read(favoriteTracksProvider).map((t) => t.id).toList(),
      ['fav-3', 'fav-2', 'fav-1'],
    );
  });
}
