import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/api/nara_api_client.dart';
import 'package:apk_musik/data/mock/mock_data.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('parseItunesTopSongs parses iTunes Indonesia RSS entries and upgrades artwork', () {
    final payload = {
      'feed': {
        'entry': [
          {
            'id': {
              'attributes': {'im:id': '6768797211'},
            },
            'im:name': {'label': 'Terbelah Jadi Dua'},
            'im:artist': {'label': 'Gloria Jessica & Ade Govinda'},
            'im:collection': {
              'im:name': {'label': 'Terbelah Jadi Dua - Single'},
            },
            'im:image': [
              {'label': 'https://is1-ssl.mzstatic.com/image/thumb/x/55x55bb.png'},
              {'label': 'https://is1-ssl.mzstatic.com/image/thumb/x/170x170bb.png'},
            ],
          },
        ],
      },
    };

    final tracks = NaraApiClient.parseItunesTopSongs(payload);
    expect(tracks.length, 1);
    expect(tracks.first.id, 'itunes:6768797211');
    expect(tracks.first.title, 'Terbelah Jadi Dua');
    expect(tracks.first.artist, 'Gloria Jessica & Ade Govinda');
    expect(tracks.first.album, 'Terbelah Jadi Dua - Single');
    expect(
      tracks.first.artworkUrl,
      'https://is1-ssl.mzstatic.com/image/thumb/x/600x600bb.jpg',
    );
  });

  test('indonesiaTopTracksProvider and globalTopTracksProvider use remote data when loaded and fallback to MockData', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final container = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(
      container.read(indonesiaTopTracksProvider).map((t) => t.id),
      MockData.tracks.map((t) => t.id),
    );
    expect(
      container.read(globalTopTracksProvider).map((t) => t.id),
      MockData.tracks.map((t) => t.id),
    );

    const indoTrack = Track(
      id: 'indo-1',
      title: 'Tanpa Cinta',
      artist: 'Yovie Widianto, Tiara Andini',
      album: 'Single',
      duration: Duration(minutes: 4),
      source: TrackSource.streaming,
    );
    const globalTrack = Track(
      id: 'dz:3818963601',
      title: 'Dracula (with JENNIE)',
      artist: 'Tame Impala',
      album: 'Dracula',
      duration: Duration(minutes: 3, seconds: 29),
      source: TrackSource.streaming,
    );

    container.read(indonesiaChartProvider.notifier).state = const [indoTrack];
    container.read(backendTracksProvider.notifier).state = const [globalTrack];

    expect(container.read(indonesiaTopTracksProvider).map((t) => t.id), ['indo-1']);
    expect(container.read(globalTopTracksProvider).map((t) => t.id), ['dz:3818963601']);
  });
}
