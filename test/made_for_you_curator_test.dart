import 'package:flutter_test/flutter_test.dart';
import 'package:apk_musik/data/curation/made_for_you_curator.dart';
import 'package:apk_musik/data/history/listening_history.dart';
import 'package:apk_musik/data/models/models.dart';

Track _track(String id, String title, String artist) => Track(
  id: id,
  title: title,
  artist: artist,
  album: 'Album',
  duration: const Duration(minutes: 3, seconds: 30),
  source: TrackSource.streaming,
  artworkUrl: 'https://example.com/$id.jpg',
);

void main() {
  group('MadeForYouCurator', () {
    test('builds personalized Mix Artis, Putar Lagi, Temuan Baru, and time mix', () async {
      final now = DateTime(2026, 12, 3, 9, 0);
      final t1 = _track('yt-1', 'Hati-Hati di Jalan', 'Tulus');
      final t2 = _track('yt-2', 'Monokrom', 'Tulus');
      final t3 = _track('yt-3', 'Evaluasi', 'Hindia');
      final t4 = _track('yt-4', 'Satu Bulan', 'Bernadya');
      final t5 = _track('yt-5', 'Sial', 'Mahalini');

      final history = [
        ListeningEntry(
          trackId: 'yt-1',
          source: TrackSource.streaming,
          title: 'Hati-Hati di Jalan',
          artist: 'Tulus',
          album: 'Album',
          playCount: 5,
          lastPlayedAt: now.subtract(const Duration(hours: 1)),
        ),
      ];

      final mixes = await MadeForYouCurator.buildMixes(
        history: history,
        favoriteIds: {'yt-3'},
        recentTracks: [t1],
        catalogTracks: [t1, t2, t3],
        indonesiaTopTracks: [t1, t4, t5],
        now: now,
        search: (query) async {
          if (query == 'Tulus') return [t2, t1];
          return [t4, t5];
        },
      );

      expect(mixes.length, 4);
      expect(mixes[0].id, 'mfy-artist');
      expect(mixes[0].title, 'Mix Tulus');
      expect(mixes[0].artworkUrl, t2.artworkUrl);

      expect(mixes[1].id, 'mfy-replay');
      expect(mixes[1].title, 'Putar Lagi');
      expect(mixes[1].tracks.map((t) => t.id), containsAll(['yt-1', 'yt-3']));

      expect(mixes[2].id, 'mfy-discovery');
      expect(mixes[2].title, 'Temuan Baru');
      expect(mixes[2].tracks.map((t) => t.id), isNot(contains('yt-1')));
      expect(mixes[2].tracks.map((t) => t.id), containsAll(['yt-4', 'yt-5']));

      expect(mixes[3].id, 'mfy-time');
      expect(mixes[3].title, 'Teman Pagi');
    });

    test('falls back cleanly when user has no history or favorites', () async {
      final now = DateTime(2026, 12, 3, 21, 0);
      final tracks = [
        _track('c-1', 'Terbelah Jadi Dua', 'Jeyma Monica'),
        _track('c-2', 'Negoro Angin', 'Denny Caknan'),
        _track('c-3', 'Teh Hijau', 'Tulus'),
        _track('c-4', 'Dunia Yang Nanti', 'Raim Laode'),
      ];

      final mixes = await MadeForYouCurator.buildMixes(
        history: const [],
        favoriteIds: const {},
        recentTracks: const [],
        catalogTracks: tracks,
        indonesiaTopTracks: tracks,
        now: now,
        search: (_) async => const [],
      );

      expect(mixes.length, 4);
      expect(mixes[0].title, 'Mix Jeyma Monica');
      expect(mixes[1].title, 'Pilihan Populer');
      expect(mixes[2].title, 'Temuan Baru');
      expect(mixes[3].title, 'Teman Malam');
    });

    test('timeMixTitle matches time of day', () {
      expect(MadeForYouCurator.timeMixTitle(DateTime(2026, 1, 1, 7)), 'Teman Pagi');
      expect(MadeForYouCurator.timeMixTitle(DateTime(2026, 1, 1, 13)), 'Santai Siang');
      expect(MadeForYouCurator.timeMixTitle(DateTime(2026, 1, 1, 17)), 'Mix Sore');
      expect(MadeForYouCurator.timeMixTitle(DateTime(2026, 1, 1, 22)), 'Teman Malam');
    });
  });
}
