import 'dart:math';

import 'package:apk_musik/data/history/listening_history.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:apk_musik/data/recommendation/recommendation_engine.dart';
import 'package:flutter_test/flutter_test.dart';

Track _track(String id, String artist) => Track(
      id: id,
      title: 'Lagu $id',
      artist: artist,
      album: 'Album',
      duration: const Duration(minutes: 3),
      source: TrackSource.streaming,
    );

final DateTime _now = DateTime.utc(2026, 12, 1, 12);

ListeningEntry _entry(
  Track t,
  int playCount, {
  DateTime? lastPlayedAt,
}) =>
    ListeningEntry(
      trackId: t.id,
      source: t.source,
      title: t.title,
      artist: t.artist,
      album: t.album,
      playCount: playCount,
      lastPlayedAt: lastPlayedAt ?? DateTime.utc(2026, 1, 1),
    );

/// API palsu: jawaban per query, plus catatan query yang dipanggil.
class _FakeApi {
  final Map<String, List<Track>> responses = {};
  final List<String> calls = [];
  bool fail = false;

  Future<List<Track>> search(String query) async {
    calls.add(query);
    if (fail) throw Exception('offline');
    return responses[query] ?? const [];
  }
}

void main() {
  late _FakeApi api;
  var history = <ListeningEntry>[];
  var recent = <Track>[];
  Track? current;

  RecommendationEngine makeEngine({
    RecommendationConfig config = const RecommendationConfig(pickFromTop: 1),
    Random? random,
  }) =>
      RecommendationEngine(
        readHistory: () => history,
        readRecentlyPlayed: () => recent,
        readCurrentTrack: () => current,
        searchTracks: api.search,
        now: () => _now,
        random: random ?? Random(7),
        config: config,
      );

  setUp(() {
    api = _FakeApi();
    history = [];
    recent = [];
    current = null;
  });

  group('history kosong', () {
    test('tanpa kandidat sama sekali -> null', () async {
      final result = await makeEngine().getRecommendation();
      expect(result, isNull);
    });

    test('memakai fallback pencarian umum', () async {
      final fallback = RecommendationConfig.defaultFallbackQueries.first;
      api.responses[fallback] = [_track('f1', 'Artis Umum')];

      final result = await makeEngine().getRecommendation();

      expect(result?.id, 'f1');
      expect(api.calls, containsAll(RecommendationConfig.defaultFallbackQueries));
    });
  });

  group('sinyal artis', () {
    test('artis dengan playCount lebih tinggi mendapat prioritas', () async {
      history = [
        _entry(_track('h1', 'Tulus'), 10),
        _entry(_track('h2', 'Raisa'), 2),
      ];
      api.responses['Tulus'] = [_track('t1', 'Tulus')];
      api.responses['Raisa'] = [_track('r1', 'Raisa')];

      final ranked = await makeEngine().rankCandidates();

      expect(ranked.map((c) => c.track.id), ['t1', 'r1']);
      expect(ranked.first.score, greaterThan(ranked.last.score));
      expect((await makeEngine().getRecommendation())?.id, 't1');
    });

    test('playCount dijumlahkan per artis, bukan per lagu', () async {
      history = [
        _entry(_track('h1', 'Raisa'), 4),
        _entry(_track('h2', 'Raisa'), 4),
        _entry(_track('h3', 'Tulus'), 6),
      ];
      api.responses['Raisa'] = [_track('r1', 'Raisa')];
      api.responses['Tulus'] = [_track('t1', 'Tulus')];

      final ranked = await makeEngine().rankCandidates();

      expect(ranked.first.track.id, 'r1'); // 8 > 6
    });

    test('fallback tidak dipanggil jika kandidat artis tersedia', () async {
      history = [_entry(_track('h1', 'Tulus'), 3)];
      api.responses['Tulus'] = [_track('t1', 'Tulus')];

      await makeEngine().getRecommendation();

      for (final q in RecommendationConfig.defaultFallbackQueries) {
        expect(api.calls, isNot(contains(q)), reason: q);
      }
    });

    test('artis placeholder tidak dipakai sebagai sinyal', () async {
      history = [_entry(_track('h1', 'Perangkat Lokal'), 20)];

      await makeEngine().getRecommendation();

      expect(api.calls, isNot(contains('Perangkat Lokal')));
    });

    test('tidak terpaku pada artis nomor satu', () async {
      history = [
        _entry(_track('h1', 'Tulus'), 10),
        _entry(_track('h2', 'Raisa'), 8),
        _entry(_track('h3', 'Hindia'), 6),
      ];
      api.responses['Tulus'] = [_track('t1', 'Tulus')];
      api.responses['Raisa'] = [_track('r1', 'Raisa')];
      api.responses['Hindia'] = [_track('i1', 'Hindia')];
      final engine = makeEngine(
        config: const RecommendationConfig(),
        random: Random(42),
      );

      final artists = <String>{};
      for (var i = 0; i < 200; i++) {
        artists.add((await engine.getRecommendation())!.artist);
      }

      expect(artists.length, greaterThan(1));
      expect(artists, contains('Tulus'));
    });
  });

  group('lagu yang belum pernah didengar', () {
    test('diprioritaskan di atas lagu yang sudah pernah didengar', () async {
      final heard = _track('heard', 'Tulus');
      history = [_entry(heard, 1)];
      api.responses['Tulus'] = [heard, _track('new', 'Tulus')];

      final ranked = await makeEngine().rankCandidates();

      expect(ranked.first.track.id, 'new');
    });

    test('lagu yang terlalu sering diputar dipenalti', () async {
      final often = _track('often', 'Tulus');
      final few = _track('few', 'Tulus');
      history = [_entry(often, 30), _entry(few, 1)];
      api.responses['Tulus'] = [often, few];

      final ranked = await makeEngine().rankCandidates();

      expect(ranked.map((c) => c.track.id), ['few', 'often']);
    });
  });

  group('lagu yang baru saja diputar', () {
    test('tidak dipilih jika ada kandidat lain', () async {
      history = [_entry(_track('h1', 'Tulus'), 5)];
      final justPlayed = _track('t1', 'Tulus');
      api.responses['Tulus'] = [justPlayed, _track('t2', 'Tulus')];
      recent = [justPlayed];

      final result = await makeEngine().getRecommendation();

      expect(result?.id, 't2');
    });

    test('baru didengar di Listening History juga dipenalti', () async {
      final justHeard = _track('t1', 'Tulus');
      history = [
        _entry(justHeard, 1,
            lastPlayedAt: _now.subtract(const Duration(hours: 1))),
        _entry(_track('t2', 'Tulus'), 1),
      ];
      api.responses['Tulus'] = [justHeard, _track('t2', 'Tulus')];

      final ranked = await makeEngine().rankCandidates();

      expect(ranked.first.track.id, 't2');
    });

    test('tetap dikembalikan jika satu-satunya kandidat', () async {
      history = [_entry(_track('h1', 'Tulus'), 5)];
      final only = _track('t1', 'Tulus');
      api.responses['Tulus'] = [only];
      recent = [only];

      final result = await makeEngine().getRecommendation();

      expect(result?.id, 't1');
    });

    test('lagu yang sedang diputar tidak pernah dipilih', () async {
      history = [_entry(_track('h1', 'Tulus'), 5)];
      final playing = _track('t1', 'Tulus');
      api.responses['Tulus'] = [playing, _track('t2', 'Tulus')];
      current = playing;

      final ranked = await makeEngine().rankCandidates();

      expect(ranked.map((c) => c.track.id), ['t2']);
    });
  });

  group('hasil', () {
    test('lagu yang sama tidak menghasilkan kandidat duplikat', () async {
      history = [
        _entry(_track('h1', 'Tulus'), 5),
        _entry(_track('h2', 'Raisa'), 3),
      ];
      final dup = _track('d1', 'Tulus');
      api.responses['Tulus'] = [dup, dup, _track('d1', 'Tulus')];
      api.responses['Raisa'] = [_track('r1', 'Raisa'), dup];

      final ranked = await makeEngine().rankCandidates();

      final keys = ranked.map((c) => '${c.track.source.name}:${c.track.id}');
      expect(keys.toSet().length, keys.length);
    });

    test('tidak ada kandidat -> tidak crash, hasil null', () async {
      history = [_entry(_track('h1', 'Tulus'), 5)];

      final result = await makeEngine().getRecommendation();

      expect(result, isNull);
    });

    test('API gagal -> tidak crash, hasil null', () async {
      history = [_entry(_track('h1', 'Tulus'), 5)];
      api.fail = true;

      final result = await makeEngine().getRecommendation();

      expect(result, isNull);
    });

    test('pembaca data yang melempar error -> null, tidak crash', () async {
      final engine = RecommendationEngine(
        readHistory: () => throw StateError('rusak'),
        readRecentlyPlayed: () => recent,
        readCurrentTrack: () => current,
        searchTracks: api.search,
        now: () => _now,
      );

      expect(await engine.getRecommendation(), isNull);
    });

    test('menghasilkan maksimal satu lagu dari banyak kandidat', () async {
      history = [_entry(_track('h1', 'Tulus'), 5)];
      api.responses['Tulus'] = [
        for (var i = 0; i < 25; i++) _track('t$i', 'Tulus'),
      ];

      final engine = makeEngine(config: const RecommendationConfig());
      final ranked = await engine.rankCandidates();
      final result = await engine.getRecommendation();

      expect(ranked.length, 25);
      expect(result, isA<Track>());
      expect(ranked.map((c) => c.track.id), contains(result!.id));
    });

    test('tidak pernah membuat lagu di luar hasil API', () async {
      history = [_entry(_track('h1', 'Tulus'), 5)];
      final real = _track('real', 'Tulus');
      api.responses['Tulus'] = [real];

      final result = await makeEngine().getRecommendation();

      expect(identical(result, real), isTrue);
    });
  });

  group('recency-aware artist scoring', () {
    test(
        'artis dengan playCount tinggi tapi lama dikalahkan oleh artis playCount lebih rendah yang baru didengar',
        () async {
      history = [
        _entry(_track('h1', 'Tulus'), 10,
            lastPlayedAt: _now.subtract(const Duration(days: 20))),
        _entry(_track('h2', 'Raisa'), 3,
            lastPlayedAt: _now.subtract(const Duration(days: 1))),
      ];
      api.responses['Tulus'] = [_track('t1', 'Tulus')];
      api.responses['Raisa'] = [_track('r1', 'Raisa')];

      final ranked = await makeEngine().rankCandidates();

      expect(ranked.first.track.id, 'r1');
      expect((await makeEngine().getRecommendation())?.artist, 'Raisa');
    });

    test(
        'artis yang baru didengarkan beberapa kali masuk top artist candidate dan dipanggil API-nya',
        () async {
      history = [
        _entry(_track('h1', 'Tulus'), 10,
            lastPlayedAt: _now.subtract(const Duration(days: 30))),
        _entry(_track('h2', 'Hindia'), 8,
            lastPlayedAt: _now.subtract(const Duration(days: 30))),
        _entry(_track('h3', 'Nadin'), 6,
            lastPlayedAt: _now.subtract(const Duration(days: 30))),
        _entry(_track('h4', 'Raisa'), 2,
            lastPlayedAt: _now.subtract(const Duration(hours: 2))),
      ];
      api.responses['Raisa'] = [_track('r1', 'Raisa')];

      final result = await makeEngine().getRecommendation();

      expect(api.calls, contains('Raisa'));
      expect(result?.artist, 'Raisa');
    });

    test(
        'beberapa artis baru dengan aktivitas terbaru bisa muncul sebagai sumber kandidat bergantian',
        () async {
      history = [
        _entry(_track('h1', 'Tulus'), 10,
            lastPlayedAt: _now.subtract(const Duration(days: 30))),
        _entry(_track('h2', 'Hindia'), 8,
            lastPlayedAt: _now.subtract(const Duration(days: 30))),
        _entry(_track('h3', 'Nadin'), 6,
            lastPlayedAt: _now.subtract(const Duration(days: 30))),
        _entry(_track('h4', 'Raisa'), 2,
            lastPlayedAt: _now.subtract(const Duration(hours: 1))),
        _entry(_track('h5', 'Mahalini'), 2,
            lastPlayedAt: _now.subtract(const Duration(hours: 2))),
        _entry(_track('h6', 'Lyodra'), 1,
            lastPlayedAt: _now.subtract(const Duration(hours: 3))),
      ];
      api.responses['Tulus'] = [_track('t1', 'Tulus')];
      api.responses['Hindia'] = [_track('i1', 'Hindia')];
      api.responses['Raisa'] = [_track('r1', 'Raisa')];
      api.responses['Mahalini'] = [_track('m1', 'Mahalini')];
      api.responses['Lyodra'] = [_track('l1', 'Lyodra')];

      final engine = makeEngine(
        config: const RecommendationConfig(),
        random: Random(11),
      );

      final pickedArtists = <String>{};
      for (var i = 0; i < 60; i++) {
        pickedArtists.add((await engine.getRecommendation())!.artist);
      }

      expect(api.calls, containsAll(['Raisa', 'Mahalini', 'Lyodra']));
      expect(pickedArtists, containsAll(['Raisa', 'Mahalini', 'Lyodra']));
    });

    test(
        'artis lama tetap berpengaruh jika playCount jauh lebih tinggi dan masih relevan',
        () async {
      history = [
        _entry(_track('h1', 'Tulus'), 25,
            lastPlayedAt: _now.subtract(const Duration(days: 2))),
        _entry(_track('h2', 'Raisa'), 2,
            lastPlayedAt: _now.subtract(const Duration(hours: 2))),
      ];
      api.responses['Tulus'] = [_track('t1', 'Tulus')];
      api.responses['Raisa'] = [_track('r1', 'Raisa')];

      final ranked = await makeEngine().rankCandidates();

      expect(ranked.first.track.id, 't1');
      expect((await makeEngine().getRecommendation())?.artist, 'Tulus');
    });

    test('batas request API per recommendation tidak melebihi topArtistCount',
        () async {
      history = [
        for (var i = 0; i < 10; i++)
          _entry(_track('h$i', 'Artis $i'), 5,
              lastPlayedAt: _now.subtract(Duration(days: i))),
      ];
      api.responses['Artis 0'] = [_track('s0', 'Artis 0')];

      await makeEngine(config: const RecommendationConfig()).getRecommendation();

      expect(api.calls.length, RecommendationConfig().topArtistCount);
    });
  });

  group('refresh pilihan NARA', () {
    test('excludeTrack memastikan refresh memilih lagu lain saat tersedia',
        () async {
      history = [_entry(_track('h1', 'Tulus'), 5)];
      final first = _track('t1', 'Tulus');
      final second = _track('t2', 'Tulus');
      api.responses['Tulus'] = [first, second];

      final engine = makeEngine();
      final picked1 = await engine.getRecommendation();
      expect(picked1?.id, 't1');

      final picked2 = await engine.getRecommendation(excludeTrack: picked1);
      expect(picked2?.id, 't2');
    });

    test('excludeTrack tetap mengembalikan kandidat jika hanya ada 1 lagu',
        () async {
      history = [_entry(_track('h1', 'Tulus'), 5)];
      final only = _track('t1', 'Tulus');
      api.responses['Tulus'] = [only];

      final picked = await makeEngine().getRecommendation(excludeTrack: only);
      expect(picked?.id, 't1');
    });

    test('satu artis dengan banyak lagu tetap bervariasi', () async {
      history = [_entry(_track('h1', 'Tulus'), 5)];
      api.responses['Tulus'] = [
        _track('t1', 'Tulus'),
        _track('t2', 'Tulus'),
        _track('t3', 'Tulus'),
      ];
      final engine = makeEngine(
        config: const RecommendationConfig(),
        random: Random(9),
      );

      final ids = <String>{};
      for (var i = 0; i < 30; i++) {
        ids.add((await engine.getRecommendation())!.id);
      }
      expect(ids.length, greaterThan(1));
    });
  });

  group('v2 Spotify-style signals (skip, favorites, radio)', () {
    test('skipPenalty lowers skipped track and favoriteBoost lifts favorited track',
        () async {
      final skippedTrack = _track('t-skip', 'Tulus');
      final favTrack = _track('t-fav', 'Tulus');
      final engine = RecommendationEngine(
        readHistory: () => [_entry(_track('h1', 'Tulus'), 5)],
        readRecentlyPlayed: () => const [],
        readCurrentTrack: () => null,
        readFavorites: () => {'t-fav'},
        readSkippedKeys: () => {'streaming:t-skip'},
        searchTracks: (_) async => [skippedTrack, favTrack],
        now: () => DateTime.utc(2026, 4, 20, 12),
        config: const RecommendationConfig(pickFromTop: 1),
      );

      final ranked = await engine.rankCandidates();
      expect(ranked.first.track.id, 't-fav');
      expect(ranked.last.track.id, 't-skip');
    });

    test('getRecommendationPackage includes related artist discovery, reason, and queue',
        () async {
      final seed = _track('seed-1', 'Tulus');
      final relatedOtherArtist = _track('rel-1', 'Hindia');
      final engine = RecommendationEngine(
        readHistory: () => const [],
        readRecentlyPlayed: () => [seed],
        readCurrentTrack: () => null,
        readFavorites: () => const {},
        readSkippedKeys: () => const {},
        searchTracks: (_) async => const [],
        fetchRelated: (id) async =>
            id == 'seed-1' ? [relatedOtherArtist, _track('rel-2', 'Nadin')] : const [],
        now: () => DateTime.utc(2026, 4, 20, 12),
        config: const RecommendationConfig(pickFromTop: 1),
      );

      final pkg = await engine.getRecommendationPackage();
      expect(pkg.track?.id, anyOf('rel-1', 'rel-2'));
      expect(pkg.reason, contains('Mirip dengan'));
      expect(pkg.queue.length, 2);
    });
  });
}
