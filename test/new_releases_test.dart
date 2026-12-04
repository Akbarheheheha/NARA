import 'dart:async';

import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/api/nara_api_client.dart';
import 'package:apk_musik/data/mock/mock_data.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:apk_musik/shared/widgets/state_views.dart';
import 'package:apk_musik/shared/widgets/track_list_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayerNotifier extends PlayerNotifier {
  @override
  NaraPlayerState build() => const NaraPlayerState();
}

void main() {
  test('parseAlbumsResponse parses /v1/charts/albums items and search albums', () {
    final chart = {
      'country': 'ID',
      'items': [
        {
          'id': 'dz:1054315922',
          'title': 'Melankolia Radikal',
          'artist': 'Dongker',
          'cover_url': 'https://example.com/dongker.jpg',
          'source': 'deezer',
        },
        {'id': '', 'title': 'Invalid'},
      ],
    };

    final chartAlbums = NaraApiClient.parseAlbumsResponse(chart, listKey: 'items');
    expect(chartAlbums.length, 1);
    expect(chartAlbums.first.id, 'dz:1054315922');
    expect(chartAlbums.first.title, 'Melankolia Radikal');
    expect(chartAlbums.first.artist, 'Dongker');
    expect(chartAlbums.first.year, 0);
    expect(chartAlbums.first.artworkUrl, 'https://example.com/dongker.jpg');

    final search = {
      'albums': [
        {
          'id': 'MPREb_1',
          'title': 'Cinta Luar Biasa',
          'artist': 'Andmesh',
          'year': '2019',
          'cover_url': 'https://example.com/andmesh.jpg',
        },
      ],
    };

    final searchAlbums = NaraApiClient.parseAlbumsResponse(search, listKey: 'albums');
    expect(searchAlbums.length, 1);
    expect(searchAlbums.first.year, 2019);
  });

  test('fetchAlbumTracks prefers exact album match then artist match', () async {
    const album = Album(
      id: 'dz:1',
      title: 'Melankolia Radikal',
      artist: 'Dongker',
      year: 0,
    );

    final matched = await NaraApiClient.fetchAlbumTracks(
      album,
      search: (_) async => const [
        Track(
          id: '1',
          title: 'Lagu Lain',
          artist: 'Artis Lain',
          album: 'Album Lain',
          duration: Duration(minutes: 3),
          source: TrackSource.streaming,
        ),
        Track(
          id: '2',
          title: 'Kukubur Trauma',
          artist: 'Dongker',
          album: 'Melankolia Radikal',
          duration: Duration(minutes: 3),
          source: TrackSource.streaming,
        ),
      ],
    );

    expect(matched.map((t) => t.id), ['2']);

    final byArtist = await NaraApiClient.fetchAlbumTracks(
      album,
      search: (_) async => const [
        Track(
          id: '3',
          title: 'Lagu Dongker',
          artist: 'Dongker',
          album: 'Single',
          duration: Duration(minutes: 3),
          source: TrackSource.streaming,
        ),
        Track(
          id: '4',
          title: 'Random',
          artist: 'Other',
          album: 'Other',
          duration: Duration(minutes: 3),
          source: TrackSource.streaming,
        ),
      ],
    );

    expect(byArtist.map((t) => t.id), ['3']);
  });

  test('albumsProvider uses remote albums when loaded and MockData.albums as fallback', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(container.read(albumsProvider), MockData.albums);

    container.read(newReleasesProvider.notifier).state = const [
      Album(id: 'live-1', title: 'Live Album', artist: 'Live Artist', year: 2026),
    ];

    final albums = container.read(albumsProvider);
    expect(albums.length, 1);
    expect(albums.first.id, 'live-1');
  });

  testWidgets('showTrackListSheet with loadTracks shows loading then renders API tracks', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final completer = Completer<List<Track>>();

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
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showTrackListSheet(
                  ctx,
                  eyebrow: 'Album',
                  title: 'Melankolia Radikal',
                  subtitle: 'Dongker',
                  tracks: const [],
                  loadTracks: () => completer.future,
                ),
                child: const Text('Buka Album'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka Album'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(LoadingBlocks), findsOneWidget);

    completer.complete(const [
      Track(
        id: 't-remote',
        title: 'Kukubur Trauma',
        artist: 'Dongker',
        album: 'Melankolia Radikal',
        duration: Duration(minutes: 3),
        source: TrackSource.streaming,
      ),
    ]);
    await tester.pumpAndSettle();

    expect(find.byType(LoadingBlocks), findsNothing);
    expect(find.text('Kukubur Trauma'), findsOneWidget);
  });
}
