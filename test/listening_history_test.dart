import 'dart:convert';

import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/history/listening_history.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track(
  String id, {
  TrackSource source = TrackSource.streaming,
  Duration duration = const Duration(minutes: 3),
}) =>
    Track(
      id: id,
      title: 'Lagu $id',
      artist: 'Artis $id',
      album: 'Album $id',
      duration: duration,
      source: source,
    );

/// Menjalankan tracker seperti PlayerNotifier: satu update per detik.
class _Sim {
  _Sim() {
    tracker = ListeningSessionTracker(onValidPlay: counted.add);
  }

  late final ListeningSessionTracker tracker;
  final List<Track> counted = [];

  /// Memutar [seconds] detik pada [session], mulai dari posisi [from].
  void listen(
    int session,
    Track track,
    int seconds, {
    int from = 0,
    bool playing = true,
    bool hasError = false,
  }) {
    for (var s = from; s <= from + seconds; s++) {
      tracker.update(
        session: session,
        track: track,
        position: Duration(seconds: s),
        duration: track.duration,
        playing: playing,
        hasError: hasError,
      );
    }
  }
}

void main() {
  group('ListeningSessionTracker (threshold)', () {
    test('belum 30 detik dan belum 50% -> tidak tercatat', () {
      final sim = _Sim();
      sim.listen(1, _track('a'), 29);
      expect(sim.counted, isEmpty);
    });

    test('mencapai 30 detik -> tercatat', () {
      final sim = _Sim();
      sim.listen(1, _track('a'), 30);
      expect(sim.counted.map((t) => t.id), ['a']);
    });

    test('mencapai 50% sebelum 30 detik -> tercatat', () {
      final sim = _Sim();
      final short = _track('s', duration: const Duration(seconds: 40));
      sim.listen(1, short, 19);
      expect(sim.counted, isEmpty);
      sim.listen(1, short, 20);
      expect(sim.counted.map((t) => t.id), ['s']);
    });

    test('di-skip sebelum threshold -> tidak tercatat', () {
      final sim = _Sim();
      sim.listen(1, _track('a'), 5);
      sim.listen(2, _track('b'), 5); // skip ke lagu berikutnya
      sim.listen(3, _track('c'), 29); // skip lagi sebelum 30 detik
      expect(sim.counted, isEmpty);
    });

    test('lagu gagal dimainkan -> tidak tercatat', () {
      final sim = _Sim();
      // Error dari AudioController (URL gagal / sumber audio gagal).
      sim.listen(1, _track('a'), 60, hasError: true);
      // Audio tidak pernah jalan (playing = false).
      sim.listen(2, _track('b'), 60, playing: false);
      expect(sim.counted, isEmpty);
    });

    test('satu sesi hanya dihitung sekali walau diputar jauh melewati ambang',
        () {
      final sim = _Sim();
      sim.listen(1, _track('a'), 150);
      expect(sim.counted.length, 1);
    });

    test('seek jauh tidak dihitung sebagai waktu dengar', () {
      final sim = _Sim();
      final t = _track('a');
      sim.listen(1, t, 5);
      // Lompat ke menit ke-2: bukan 100+ detik mendengar.
      sim.listen(1, t, 5, from: 120);
      expect(sim.counted, isEmpty);
    });

    test('sisa audio lagu sebelumnya tidak dihitung untuk lagu baru', () {
      final sim = _Sim();
      // Sesi baru, tetapi pemutar masih di posisi 100 detik lagu lama.
      sim.listen(2, _track('b'), 60, from: 100);
      expect(sim.counted, isEmpty);
    });

    test('repeat-one: replay otomatis tidak menambah hitungan sebelum ambang',
        () {
      final sim = _Sim();
      final t = _track('a');
      sim.listen(1, t, 30);
      expect(sim.counted.length, 1);

      // Repeat-one memulai sesi baru (token baru) untuk lagu yang sama.
      sim.listen(2, t, 10);
      expect(sim.counted.length, 1);

      // Baru bertambah setelah sesi berikutnya melewati ambang.
      sim.listen(2, t, 30);
      expect(sim.counted.length, 2);
    });
  });

  group('ListeningHistoryNotifier', () {
    late SharedPreferences prefs;
    late DateTime now;

    ProviderContainer makeContainer() => ProviderContainer(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            listeningClockProvider.overrideWithValue(() => now),
          ],
        );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      now = DateTime.utc(2026, 12, 1, 10);
    });

    test('lagu yang sama valid dua kali -> playCount 2', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(listeningHistoryProvider.notifier);

      n.recordValidPlay(_track('a'));
      expect(c.read(listeningHistoryProvider).single.playCount, 1);
      n.recordValidPlay(_track('a'));

      final entry = c.read(listeningHistoryProvider).single;
      expect(entry.playCount, 2);
      expect(entry.trackId, 'a');
      expect(entry.title, 'Lagu a');
      expect(entry.artist, 'Artis a');
      expect(entry.album, 'Album a');
    });

    test('lastPlayedAt diperbarui pada play valid berikutnya', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(listeningHistoryProvider.notifier);

      n.recordValidPlay(_track('a'));
      final first = c.read(listeningHistoryProvider).single.lastPlayedAt;
      expect(first, DateTime.utc(2026, 12, 1, 10));

      now = DateTime.utc(2026, 12, 2, 8, 30);
      n.recordValidPlay(_track('a'));
      final second = c.read(listeningHistoryProvider).single.lastPlayedAt;
      expect(second, DateTime.utc(2026, 12, 2, 8, 30));
      expect(second.isAfter(first), isTrue);
    });

    test('lagu yang sama tidak menghasilkan duplicate entry', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(listeningHistoryProvider.notifier);

      for (var i = 0; i < 5; i++) {
        n.recordValidPlay(_track('a'));
      }
      n.recordValidPlay(_track('b'));
      // id sama tetapi source berbeda = lagu berbeda.
      n.recordValidPlay(_track('a', source: TrackSource.local));

      final list = c.read(listeningHistoryProvider);
      expect(list.length, 3);
      expect(list.map((e) => e.key).toSet().length, 3);
      final a = list.firstWhere((e) => e.key == 'streaming:a');
      expect(a.playCount, 5);
    });

    test('history tetap terbaca setelah persistence/reload', () {
      final c1 = makeContainer();
      final n = c1.read(listeningHistoryProvider.notifier);
      n.recordValidPlay(_track('a'));
      now = DateTime.utc(2026, 12, 3, 9);
      n.recordValidPlay(_track('a'));
      n.recordValidPlay(_track('b'));
      c1.dispose();

      // "Aplikasi dibuka kembali": container baru, prefs yang sama.
      final c2 = makeContainer();
      addTearDown(c2.dispose);
      final list = c2.read(listeningHistoryProvider);
      expect(list.length, 2);
      final a = list.firstWhere((e) => e.trackId == 'a');
      expect(a.playCount, 2);
      expect(a.lastPlayedAt, DateTime.utc(2026, 12, 3, 9));
      expect(a.artist, 'Artis a');
      expect(a.source, TrackSource.streaming);
    });

    test('batas 500 entry unik: yang lastPlayedAt paling lama dikeluarkan', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(listeningHistoryProvider.notifier);

      for (var i = 0; i < ListeningHistoryNotifier.maxEntries + 3; i++) {
        now = DateTime.utc(2026, 1, 1).add(Duration(minutes: i));
        n.recordValidPlay(_track('t$i'));
      }

      final list = c.read(listeningHistoryProvider);
      expect(list.length, ListeningHistoryNotifier.maxEntries);
      final ids = list.map((e) => e.trackId).toSet();
      expect(ids, isNot(contains('t0')));
      expect(ids, isNot(contains('t2')));
      expect(ids, contains('t3'));
      expect(ids, contains('t${ListeningHistoryNotifier.maxEntries + 2}'));
    });

    test('history tidak mengubah RecentlyPlayedNotifier', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final recent = c.read(recentlyPlayedProvider.notifier);
      recent.record(_track('r1'));
      recent.record(_track('r2'));
      final before = c.read(recentlyPlayedProvider).map((t) => t.id).toList();
      final storedBefore = prefs.getStringList('nara_recent_tracks_v2');

      final history = c.read(listeningHistoryProvider.notifier);
      history.recordValidPlay(_track('x'));
      history.recordValidPlay(_track('r1'));

      expect(
        c.read(recentlyPlayedProvider).map((t) => t.id).toList(),
        before,
      );
      expect(prefs.getStringList('nara_recent_tracks_v2'), storedBefore);
      // Dan sebaliknya: Baru Diputar tidak mengisi Listening History.
      expect(c.read(listeningHistoryProvider).map((e) => e.trackId).toSet(),
          {'x', 'r1'});
      expect(
        prefs.getStringList('nara_listening_history_v1')!.every(
              (s) => (jsonDecode(s) as Map).containsKey('playCount'),
            ),
        isTrue,
      );
    });
  });
}
