import 'dart:convert';

import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _remoteTrack(
  String id,
  String title,
  String artist,
  String artworkUrl,
) =>
    Track(
      id: id,
      title: title,
      artist: artist,
      album: 'Single',
      duration: const Duration(minutes: 3, seconds: 15),
      source: TrackSource.streaming,
      artworkUrl: artworkUrl,
      streamUrl: 'http://10.123.3.23:8000/v1/tracks/$id/audio',
    );

void main() {
  test('Playlist.toJson and Playlist.fromJson preserve trackIds and trackSnapshots', () {
    final t1 = _remoteTrack('yt-1', 'Sisa Rasa', 'Mahalini', 'https://img/1.jpg');
    final t2 = _remoteTrack('yt-2', 'EMANK ENAK', 'dia', 'https://img/2.jpg');

    final original = Playlist(
      id: 'user-1',
      title: 'Playlist Malam',
      subtitle: 'Daftar putar saya',
      trackIds: [t1.id, t2.id],
      trackSnapshots: {t1.id: t1, t2.id: t2},
    );

    final decoded = Playlist.fromJson(
      jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>,
    );

    expect(decoded.id, original.id);
    expect(decoded.title, original.title);
    expect(decoded.trackIds, ['yt-1', 'yt-2']);
    expect(decoded.trackSnapshots.keys, containsAll(['yt-1', 'yt-2']));
    expect(decoded.trackSnapshots['yt-1']?.source, TrackSource.streaming);
    expect(decoded.trackSnapshots['yt-1']?.title, 'Sisa Rasa');
    expect(decoded.trackSnapshots['yt-2']?.artworkUrl, 'https://img/2.jpg');
  });

  test('simulates APK restart: 2 remote tracks outside library/recent still resolve after reload', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs1 = await SharedPreferences.getInstance();

    final t1 = _remoteTrack('yt-a', 'Andai Dia Tahu', 'Yovie Widianto, RAN', 'https://img/a.jpg');
    final t2 = _remoteTrack('yt-b', 'mejikuhibiniu', 'Tenxi, suisei, Jemsii', 'https://img/b.jpg');

    // Session 1: create playlist & add 2 tracks not in tracksProvider or recent.
    final c1 = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs1)],
    );
    final n1 = c1.read(userPlaylistsProvider.notifier);
    final created = n1.create('yanto krispi', track: t1);
    final added = n1.addTrack(created.id, t2.id, track: t2);
    expect(added, isTrue);

    final beforeRestart = c1.read(userPlaylistsProvider).single;
    expect(beforeRestart.trackIds, ['yt-a', 'yt-b']);
    expect(beforeRestart.trackSnapshots.keys.toSet(), {'yt-a', 'yt-b'});
    c1.dispose();

    // Session 2: brand new container reading persisted SharedPreferences (cold restart).
    final prefs2 = await SharedPreferences.getInstance();
    final c2 = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs2)],
    );
    addTearDown(c2.dispose);

    final afterRestart = c2.read(userPlaylistsProvider).single;
    expect(afterRestart.title, 'yanto krispi');
    expect(afterRestart.trackIds, ['yt-a', 'yt-b']);
    expect(afterRestart.trackSnapshots.keys.toSet(), {'yt-a', 'yt-b'});

    // Resolve with empty library & empty recentlyPlayed (simulates remote tracks).
    final resolved = resolvePlaylistTracks(afterRestart, const [], const []);
    expect(resolved.length, 2);

    expect(resolved[0].id, 'yt-a');
    expect(resolved[0].source, TrackSource.streaming);
    expect(resolved[0].title, 'Andai Dia Tahu');
    expect(resolved[0].artist, 'Yovie Widianto, RAN');
    expect(resolved[0].artworkUrl, 'https://img/a.jpg');

    expect(resolved[1].id, 'yt-b');
    expect(resolved[1].source, TrackSource.streaming);
    expect(resolved[1].title, 'mejikuhibiniu');
    expect(resolved[1].artist, 'Tenxi, suisei, Jemsii');
    expect(resolved[1].artworkUrl, 'https://img/b.jpg');
  });

  test('legacy playlist without tracks snapshot does not crash and resolves via fallback or backfill', () async {
    SharedPreferences.setMockInitialValues({
      'nara_user_playlists': [
        jsonEncode({
          'id': 'user-legacy',
          'title': 'Playlist Lama',
          'trackIds': ['leg-1', 'leg-2'],
        }),
      ],
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    final loaded = container.read(userPlaylistsProvider).single;
    expect(loaded.trackIds, ['leg-1', 'leg-2']);
    expect(loaded.trackSnapshots, isEmpty);

    final fallbackTrack = _remoteTrack('leg-1', 'Lagu Lama', 'Artis Lama', 'https://img/l1.jpg');
    final resolved = resolvePlaylistTracks(loaded, [fallbackTrack], const []);
    expect(resolved.map((t) => t.id).toList(), ['leg-1']);

    // Backfills snapshot if the same track is added again.
    container.read(userPlaylistsProvider.notifier).addTrack('user-legacy', 'leg-1', track: fallbackTrack);
    final updated = container.read(userPlaylistsProvider).single;
    expect(updated.trackSnapshots.containsKey('leg-1'), isTrue);
  });
}
