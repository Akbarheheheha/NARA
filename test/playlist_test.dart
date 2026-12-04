import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track(String id, {TrackSource source = TrackSource.streaming}) => Track(
      id: id,
      title: 'Lagu $id',
      artist: 'Artis $id',
      album: 'Album $id',
      duration: const Duration(minutes: 3),
      source: source,
    );

void main() {
  late SharedPreferences prefs;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Playlist only(ProviderContainer c) => c.read(userPlaylistsProvider).single;

  group('Playlist -> Track', () {
    test('playlist berisi 1 track -> track muncul (tidak ada di library)', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      c.read(userPlaylistsProvider.notifier).create('A', track: _track('x'));

      final shown = resolvePlaylistTracks(only(c), const [], const []);
      expect(shown.map((t) => t.id), ['x']);
      expect(shown.single.title, 'Lagu x');
    });

    test('playlist berisi 2 track -> kedua track muncul berurutan', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(userPlaylistsProvider.notifier);
      final p = n.create('A', track: _track('x'));
      n.addTrack(p.id, 'y', track: _track('y'));

      final shown = resolvePlaylistTracks(only(c), const [], const []);
      expect(shown.map((t) => t.id), ['x', 'y']);
    });

    test('menambah track kedua tidak menghilangkan track pertama', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(userPlaylistsProvider.notifier);
      final p = n.create('A', track: _track('x'));
      expect(n.addTrack(p.id, 'y', track: _track('y')), isTrue);

      expect(only(c).trackIds, ['x', 'y']);
      expect(only(c).trackSnapshots.keys, containsAll(['x', 'y']));
    });

    test('track yang sama dua kali tidak membuat duplikat', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(userPlaylistsProvider.notifier);
      final p = n.create('A', track: _track('x'));
      expect(n.addTrack(p.id, 'x', track: _track('x')), isFalse);

      expect(only(c).trackIds, ['x']);
    });

    test('playlist dan lagunya tetap benar setelah reload dari prefs', () {
      final c1 = makeContainer();
      final n = c1.read(userPlaylistsProvider.notifier);
      final p = n.create('A', track: _track('x'));
      n.addTrack(p.id, 'y', track: _track('y'));
      c1.dispose();

      final c2 = makeContainer();
      addTearDown(c2.dispose);
      final reloaded = only(c2);
      expect(reloaded.title, 'A');
      expect(reloaded.trackIds, ['x', 'y']);

      final shown = resolvePlaylistTracks(reloaded, const [], const []);
      expect(shown.map((t) => t.id), ['x', 'y']);
    });

    test('id tidak ditemukan dilewati, tanpa fallback ke lagu lain', () {
      const playlist = Playlist(
        id: 'p',
        title: 'A',
        subtitle: 'Daftar putar saya',
        trackIds: ['hilang', 'ada'],
      );
      final library = [_track('lain'), _track('ada')];

      final shown = resolvePlaylistTracks(playlist, library, const []);
      expect(shown.map((t) => t.id), ['ada']);
    });

    test('playlist lama tanpa snapshot pulih dari Baru Diputar', () {
      const playlist = Playlist(
        id: 'p',
        title: 'A',
        subtitle: 'Daftar putar saya',
        trackIds: ['x', 'y'],
      );
      final shown = resolvePlaylistTracks(
        playlist,
        const [],
        [_track('y'), _track('x')],
      );
      expect(shown.map((t) => t.id), ['x', 'y']);
    });

    test('data library menang atas snapshot (mis. status favorit)', () {
      final snap = _track('x');
      final fresh = snap.copyWith(isFavorite: true);
      final playlist = Playlist(
        id: 'p',
        title: 'A',
        subtitle: 'Daftar putar saya',
        trackIds: const ['x'],
        trackSnapshots: {'x': snap},
      );
      final shown = resolvePlaylistTracks(playlist, [fresh], const []);
      expect(shown.single.isFavorite, isTrue);
    });
  });
}
