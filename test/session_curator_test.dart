import 'package:apk_musik/data/curation/session_curator.dart';
import 'package:apk_musik/data/api/nara_api_client.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Track _track(
  String id, {
  TrackSource source = TrackSource.streaming,
  String album = 'Album',
  Duration duration = const Duration(minutes: 3),
}) =>
    Track(
      id: id,
      title: 'Lagu $id',
      artist: 'Artis',
      album: album,
      duration: duration,
      source: source,
    );

/// Fake API sederhana: jawaban per query, plus catatan query yang dipanggil.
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
  const galau = 'galau';
  final rule = SessionCurator.rules[galau]!;
  final primaryQueries = rule.queries;
  final generalQueries = <String>{
    ...rule.fallbackQueries,
    ...SessionCurator.fallbackQueries,
  };
  late _FakeApi api;

  setUp(() {
    api = _FakeApi();
    SessionCurator.searchTracks = api.search;
  });

  tearDown(() {
    SessionCurator.searchTracks = NaraApiClient.searchTracks;
  });

  /// Kandidat Indonesia yang cukup (>= targetCount), sehingga tanpa fallback.
  void seedEnoughCandidates() {
    api.responses[primaryQueries.first] = [
      for (var i = 0; i < 14; i++) _track('t$i'),
    ];
  }

  group('aturan query', () {
    test('empat kategori baru dengan query utama masing-masing', () {
      expect(
        SessionCurator.rules.keys.toSet(),
        {'galau', 'santai', 'semangat', 'malam'},
      );
      expect(SessionCurator.rules['galau']!.queries, [
        'lagu indonesia galau',
        'lagu indonesia patah hati',
        'lagu indonesia sedih',
        'lagu indonesia mellow',
        'lagu indonesia heartbreak',
      ]);
      expect(SessionCurator.rules['santai']!.queries, [
        'lagu indonesia santai',
        'lagu indonesia chill',
        'indonesia acoustic',
        'lagu indonesia slow',
        'indonesian soft pop',
      ]);
      expect(SessionCurator.rules['semangat']!.queries, [
        'lagu indonesia semangat',
        'lagu indonesia upbeat',
        'lagu indonesia happy',
        'lagu indonesia ceria',
        'pop indonesia energik',
      ]);
      expect(SessionCurator.rules['malam']!.queries, [
        'lagu indonesia malam',
        'lagu indonesia mellow',
        'lagu indonesia slow',
        'indonesia rnb',
        'indonesia jazz',
      ]);
    });

    test('query utama semua sesi mengarah ke musik Indonesia', () {
      final indo = RegExp(r'indonesia', caseSensitive: false);
      for (final entry in SessionCurator.rules.entries) {
        expect(entry.value.queries, isNotEmpty, reason: entry.key);
        for (final q in entry.value.queries) {
          expect(indo.hasMatch(q), isTrue, reason: '${entry.key}: $q');
        }
        expect(entry.value.fallbackQueries, isNotEmpty, reason: entry.key);
      }
    });
  });

  group('getTracksForSession', () {
    test('dedupe berdasarkan source + id', () async {
      api.responses[primaryQueries[0]] = [
        _track('x'),
        _track('x'), // duplikat di list yang sama
        _track('x', source: TrackSource.local), // id sama, source beda
      ];
      api.responses[primaryQueries[1]] = [_track('x')]; // duplikat antar query

      final result = await SessionCurator.getTracksForSession(galau);

      final keys = result.map(SessionCurator.trackKey).toList();
      expect(keys.toSet().length, keys.length);
      expect(keys, containsAll(['streaming:x', 'local:x']));
      expect(result.length, 2);
    });

    test('track yang muncul di banyak query Indonesia diprioritaskan', () async {
      final star = _track('star');
      for (final q in primaryQueries) {
        api.responses[q] = [star];
      }
      // 15 kandidat yang masing-masing hanya muncul di satu query.
      api.responses[primaryQueries.last] = [
        star,
        for (var i = 0; i < 15; i++) _track('single$i'),
      ];

      final result = await SessionCurator.getTracksForSession(galau);

      expect(result.length, SessionCurator.targetCount);
      // 5 kemunculan (skor >= 10) selalu mengalahkan 1 kemunculan (maks 3.5).
      expect(result.first.id, 'star');
    });

    test('kata Indonesia di title/artist/album memberi bonus skor', () async {
      api.responses[primaryQueries.first] = [
        for (var i = 0; i < 15; i++) _track('plain$i'),
        _track('indo', album: 'Pop Indonesia Hits'),
      ];

      final result = await SessionCurator.getTracksForSession(galau);

      // Sama-sama 1 kemunculan: bonus 2 membuatnya selalu di puncak.
      expect(result.first.id, 'indo');
    });

    test('kandidat umum selalu di bawah kandidat Indonesia', () async {
      api.responses[primaryQueries.first] = [
        _track('p1'),
        _track('p2'),
        _track('p3'),
      ];
      // Lagu luar muncul di SEMUA query umum (hit banyak), tetap harus di bawah.
      for (final q in generalQueries) {
        api.responses[q] = [for (var i = 0; i < 20; i++) _track('f$i')];
      }

      final result = await SessionCurator.getTracksForSession(galau);

      expect(result.length, SessionCurator.targetCount);
      expect(result.take(3).map((t) => t.id).toSet(), {'p1', 'p2', 'p3'});
      expect(result.skip(3).every((t) => t.id.startsWith('f')), isTrue);
    });

    test('fallback umum (termasuk chill + relax) saat kandidat kurang', () async {
      api.responses[primaryQueries.first] = [_track('a'), _track('b')];
      api.responses['chill'] = [_track('c')];
      api.responses['relax'] = [_track('d')];

      final result = await SessionCurator.getTracksForSession(galau);

      expect(api.calls, containsAll(['chill', 'relax']));
      expect(result.map((t) => t.id), containsAll(['a', 'b', 'c', 'd']));
    });

    test('sesi tetap berisi lagu jika hanya kandidat umum yang ada', () async {
      api.responses['chill'] = [_track('c1'), _track('c2'), _track('c3')];

      final result = await SessionCurator.getTracksForSession(galau);

      expect(result.map((t) => t.id).toSet(), {'c1', 'c2', 'c3'});
    });

    test('tanpa fallback saat kandidat Indonesia sudah cukup', () async {
      seedEnoughCandidates();

      await SessionCurator.getTracksForSession(galau);

      for (final q in generalQueries) {
        expect(api.calls, isNot(contains(q)), reason: q);
      }
    });

    test('hasil kosong tidak diisi dummy', () async {
      final result = await SessionCurator.getTracksForSession(galau);
      expect(result, isEmpty);
    });
  });

  group('durationLabel', () {
    test('menjumlahkan durasi lagu dan membulatkan ke menit', () {
      final label = SessionCurator.durationLabel([
        _track('a', duration: const Duration(minutes: 3, seconds: 20)),
        _track('b', duration: const Duration(minutes: 4, seconds: 10)),
        _track('c', duration: const Duration(minutes: 2, seconds: 50)),
      ]);
      expect(label, '10 mnt');
    });
  });

  group('SessionCuratorNotifier (cache)', () {
    late ProviderContainer container;
    late SessionCuratorNotifier notifier;

    setUp(() {
      container = ProviderContainer();
      notifier = container.read(sessionCuratorProvider.notifier);
    });

    tearDown(() => container.dispose());

    test('pemanggilan ulang dalam TTL tidak request ulang', () async {
      seedEnoughCandidates();

      await notifier.ensure(galau);
      final callsAfterFirst = api.calls.length;
      final first = container.read(sessionCuratorProvider)[galau]!;
      expect(first.tracks, isNotEmpty);

      await notifier.ensure(galau);

      expect(api.calls.length, callsAfterFirst);
      expect(
        identical(container.read(sessionCuratorProvider)[galau], first),
        isTrue,
      );
    });

    test('request yang sama tidak jalan dua kali bersamaan', () async {
      seedEnoughCandidates();

      await Future.wait([
        notifier.ensure(galau),
        notifier.ensure(galau),
      ]);

      expect(api.calls.length, primaryQueries.length);
    });

    test('force: true melakukan refresh', () async {
      seedEnoughCandidates();
      await notifier.ensure(galau);
      final callsAfterFirst = api.calls.length;
      final firstLoadedAt =
          container.read(sessionCuratorProvider)[galau]!.loadedAt!;

      await Future<void>.delayed(const Duration(milliseconds: 5));
      await notifier.ensure(galau, force: true);

      expect(api.calls.length, greaterThan(callsAfterFirst));
      final refreshed = container.read(sessionCuratorProvider)[galau]!;
      expect(refreshed.loadedAt!.isAfter(firstLoadedAt), isTrue);
    });

    test('refresh gagal (exception) mempertahankan cache lama', () async {
      seedEnoughCandidates();
      await notifier.ensure(galau);
      final before = container.read(sessionCuratorProvider)[galau]!;

      api.fail = true;
      await notifier.ensure(galau, force: true);

      final after = container.read(sessionCuratorProvider)[galau]!;
      expect(after.tracks, before.tracks);
      expect(after.loading, isFalse);
    });

    test('refresh kosong mempertahankan cache lama', () async {
      seedEnoughCandidates();
      await notifier.ensure(galau);
      final before = container.read(sessionCuratorProvider)[galau]!;

      api.responses.clear();
      await notifier.ensure(galau, force: true);

      final after = container.read(sessionCuratorProvider)[galau]!;
      expect(after.tracks, before.tracks);
      expect(after.loading, isFalse);
    });
  });
}
