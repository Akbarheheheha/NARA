import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/api/nara_api_client.dart';
import 'package:apk_musik/data/mock/mock_data.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('parseArtistsResponse parses /v1/charts/artists and upgrades cover URL', () {
    final payload = {
      'country': 'ID',
      'items': [
        {
          'id': 'UC_DHlXllTSMB8pTC38_leFg',
          'name': 'Tulus',
          'cover_url': 'https://yt3.googleusercontent.com/abc=w120-h120-p-l90-rj',
        },
        {'id': '', 'name': 'Invalid'},
      ],
    };

    final artists = NaraApiClient.parseArtistsResponse(payload, listKey: 'items');
    expect(artists.length, 1);
    expect(artists.first.id, 'UC_DHlXllTSMB8pTC38_leFg');
    expect(artists.first.name, 'Tulus');
    expect(artists.first.genre, 'Artis');
    expect(
      artists.first.imageUrl,
      'https://yt3.googleusercontent.com/abc=w800-h800-p-l90-rj',
    );
  });

  test('fetchArtistTracks filters matching artist tracks and falls back cleanly', () async {
    const artist = Artist(id: 'a1', name: 'Denny Caknan', genre: 'Artis');

    final tracks = await NaraApiClient.fetchArtistTracks(
      artist,
      search: (_) async => const [
        Track(
          id: '1',
          title: 'Kartonyono Medot Janji',
          artist: 'Denny Caknan',
          album: 'Single',
          duration: Duration(minutes: 4),
          source: TrackSource.streaming,
        ),
        Track(
          id: '2',
          title: 'Other Song',
          artist: 'Other Artist',
          album: 'Album',
          duration: Duration(minutes: 3),
          source: TrackSource.streaming,
        ),
      ],
    );

    expect(tracks.map((t) => t.id), ['1']);
  });

  test('artistsProvider returns remote artists when loaded and falls back to MockData.artists', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(container.read(artistsProvider), MockData.artists);

    container.read(chartArtistsProvider.notifier).state = const [
      Artist(id: 'api-1', name: 'Hindia', genre: 'Artis'),
    ];

    final artists = container.read(artistsProvider);
    expect(artists.length, 1);
    expect(artists.first.name, 'Hindia');
  });
}
