import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:apk_musik/shared/widgets/track_list_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track(String id, String title, {TrackSource source = TrackSource.streaming}) =>
    Track(
      id: id,
      title: title,
      artist: 'Artis $id',
      album: 'Album $id',
      duration: const Duration(minutes: 3),
      source: source,
      filePath: source == TrackSource.local ? '/music/$id.mp3' : null,
      streamUrl: source == TrackSource.streaming ? 'https://example.com/$id.m4a' : null,
    );

class _PlayingFakePlayerNotifier extends PlayerNotifier {
  _PlayingFakePlayerNotifier(this._initial);
  final NaraPlayerState _initial;

  @override
  NaraPlayerState build() => _initial;
}

void main() {
  test('removeTrack updates trackIds, trackSnapshots, persists across reload, and supports Undo', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs1 = await SharedPreferences.getInstance();

    final a = _track('t-a', 'Lagu A');
    final b = _track('t-b', 'Lagu B');

    final c1 = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs1)],
    );
    final n1 = c1.read(userPlaylistsProvider.notifier);
    final pl = n1.create('Playlist Test', track: a);
    n1.addTrack(pl.id, b.id, track: b);

    // 1. Hapus lagu pertama -> tersisa 1 (Lagu B)
    expect(n1.removeTrack(pl.id, a.id), isTrue);
    var cur = c1.read(userPlaylistsProvider).single;
    expect(cur.trackIds, [b.id]);
    expect(cur.trackSnapshots.keys.toList(), [b.id]);
    expect(cur.trackSnapshots.containsKey(a.id), isFalse);

    // Undo -> Lagu A kembali ke posisi 0
    expect(n1.restoreTrack(pl.id, 0, a.id, track: a), isTrue);
    cur = c1.read(userPlaylistsProvider).single;
    expect(cur.trackIds, [a.id, b.id]);
    expect(cur.trackSnapshots.keys.toSet(), {a.id, b.id});

    // Hapus lagi Lagu A lalu reload dari SharedPreferences
    expect(n1.removeTrack(pl.id, a.id), isTrue);
    c1.dispose();

    final prefs2 = await SharedPreferences.getInstance();
    final c2 = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs2)],
    );
    final reloaded = c2.read(userPlaylistsProvider).single;
    expect(reloaded.trackIds, [b.id]);
    expect(reloaded.trackSnapshots.keys.toList(), [b.id]);
    expect(resolvePlaylistTracks(reloaded, const [], const []).map((t) => t.id), [b.id]);

    // 2. Hapus lagu kedua -> playlist kosong
    expect(c2.read(userPlaylistsProvider.notifier).removeTrack(pl.id, b.id), isTrue);
    final emptyPl = c2.read(userPlaylistsProvider).single;
    expect(emptyPl.trackIds, isEmpty);
    expect(emptyPl.trackSnapshots, isEmpty);
    c2.dispose();
  });

  test('removing from Playlist A does not affect Playlist B, Library, Favorite, History, or active playback', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final localA = _track('loc-a', 'Lagu A', source: TrackSource.local);
    final localB = _track('loc-b', 'Lagu B', source: TrackSource.local);

    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        tracksProvider.overrideWith((ref) => [localA, localB]),
        playerProvider.overrideWith(
          () => _PlayingFakePlayerNotifier(
            NaraPlayerState(
              current: localA,
              queue: [localA, localB],
              currentIndex: 0,
              isPlaying: true,
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    // Seed Favorite & Listening History
    container.read(favoritesProvider.notifier).toggle(localA.id);
    container.read(listeningHistoryProvider.notifier).recordValidPlay(localA);

    final playlists = container.read(userPlaylistsProvider.notifier);
    final plA = playlists.create('Playlist A', track: localA);
    playlists.addTrack(plA.id, localB.id, track: localB);
    final plB = playlists.create('Playlist B', track: localA);

    // Remove Lagu A (currently playing!) from Playlist A
    expect(playlists.removeTrack(plA.id, localA.id), isTrue);

    final list = container.read(userPlaylistsProvider);
    final afterA = list.firstWhere((p) => p.id == plA.id);
    final afterB = list.firstWhere((p) => p.id == plB.id);

    expect(afterA.trackIds, [localB.id]);
    expect(afterB.trackIds, [localA.id]);
    expect(afterB.trackSnapshots.containsKey(localA.id), isTrue);

    // Library, Favorite, History, and Playback remain intact
    expect(container.read(tracksProvider).map((t) => t.id), contains(localA.id));
    expect(container.read(favoritesProvider), contains(localA.id));
    expect(container.read(listeningHistoryProvider).any((e) => e.trackId == localA.id), isTrue);
    expect(container.read(playerProvider).current?.id, localA.id);
    expect(container.read(playerProvider).isPlaying, isTrue);
  });

  testWidgets('TrackListSheet shows one-time swipe hint and swipe-to-delete updates count & list', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final a = _track('w-1', 'Lagu Pertama');
    final b = _track('w-2', 'Lagu Kedua');

    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        playerProvider.overrideWith(
          () => _PlayingFakePlayerNotifier(const NaraPlayerState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    final pl = container.read(userPlaylistsProvider.notifier).create('Swipe PL', track: a);
    container.read(userPlaylistsProvider.notifier).addTrack(pl.id, b.id, track: b);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showTrackListSheet(
                  ctx,
                  eyebrow: 'Playlist',
                  title: pl.title,
                  subtitle: '2 lagu  ·  Daftar putar saya',
                  tracks: [a, b],
                  playlistId: pl.id,
                ),
                child: const Text('Buka'),
              ),
            ),
          ),
        ),
      ),
    );

    // First open -> hint appears once
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    expect(find.text('Geser lagu ke kiri untuk menghapus'), findsOneWidget);
    expect(find.text('2 lagu  ·  Daftar putar saya'), findsOneWidget);

    // Swipe Lagu Pertama left to delete
    await tester.drag(find.text('Lagu Pertama'), const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(find.text('Lagu Pertama'), findsNothing);
    expect(find.text('Lagu Kedua'), findsOneWidget);
    expect(find.text('1 lagu  ·  Daftar putar saya'), findsOneWidget);
    expect(find.text('Lagu dihapus dari playlist'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    // Close sheet & reopen -> hint must NOT show again
    Navigator.of(tester.element(find.text('Lagu Kedua'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    expect(find.text('Geser lagu ke kiri untuk menghapus'), findsNothing);
    expect(find.text('Lagu Kedua'), findsOneWidget);
  });
}
