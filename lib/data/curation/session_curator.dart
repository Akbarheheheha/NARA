import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/nara_api_client.dart';
import '../models/models.dart';

/// Aturan kurasi sebuah sesi. Yang disimpan hanya kata kunci pencarian,
/// bukan daftar lagu. Kata kunci hanyalah cara mencari kandidat: API tidak
/// menyediakan genre/mood/kebangsaan, jadi hasilnya tidak boleh diklaim
/// "pasti" bergenre, bermood, atau berasal dari Indonesia.
class SessionRule {
  const SessionRule({required this.queries, required this.fallbackQueries});

  /// Sumber utama: query yang mengarah ke musik Indonesia.
  final List<String> queries;

  /// Query umum, hanya dipakai jika kandidat dari [queries] kurang.
  final List<String> fallbackQueries;
}

abstract final class SessionCurator {
  /// Kunci = id sesi di Beranda.
  static const Map<String, SessionRule> rules = {
    'galau': SessionRule(
      queries: [
        'lagu indonesia galau',
        'lagu indonesia patah hati',
        'lagu indonesia sedih',
        'lagu indonesia mellow',
        'lagu indonesia heartbreak',
      ],
      fallbackQueries: ['sad songs', 'heartbreak', 'breakup', 'mellow'],
    ),
    'santai': SessionRule(
      queries: [
        'lagu indonesia santai',
        'lagu indonesia chill',
        'indonesia acoustic',
        'lagu indonesia slow',
        'indonesian soft pop',
      ],
      fallbackQueries: ['chill', 'acoustic', 'relax', 'soft pop'],
    ),
    'semangat': SessionRule(
      queries: [
        'lagu indonesia semangat',
        'lagu indonesia upbeat',
        'lagu indonesia happy',
        'lagu indonesia ceria',
        'pop indonesia energik',
      ],
      fallbackQueries: ['upbeat', 'happy', 'energetic pop', 'dance pop'],
    ),
    'malam': SessionRule(
      queries: [
        'lagu indonesia malam',
        'lagu indonesia mellow',
        'lagu indonesia slow',
        'indonesia rnb',
        'indonesia jazz',
      ],
      fallbackQueries: ['jazz', 'rnb', 'soul', 'mellow', 'night'],
    ),
  };

  /// Query umum terakhir, ikut dijalankan bersama fallback sesi.
  static const List<String> fallbackQueries = ['chill', 'relax'];

  static const int targetCount = 12;

  /// Bobot skor untuk tiap query Indonesia tempat sebuah lagu muncul.
  static const double _primaryHitWeight = 2;

  /// Bonus kecil jika title/artist/album memuat kata Indonesia.
  static const double _keywordBonus = 2;

  static final RegExp _indonesiaKeyword =
      RegExp(r'\bindo(nesia|nesian)?\b', caseSensitive: false);

  /// Fungsi pencarian yang dipakai curator. Default-nya API sungguhan;
  /// hanya diganti di unit test agar tidak ada request jaringan.
  static Future<List<Track>> Function(String query) searchTracks =
      NaraApiClient.searchTracks;

  /// Identitas lagu untuk deduplikasi: source + id.
  static String trackKey(Track t) => '${t.source.name}:${t.id}';

  /// Sinyal sederhana: kata Indonesia muncul di title/artist/album.
  static bool hasIndonesiaKeyword(Track t) =>
      _indonesiaKeyword.hasMatch(t.title) ||
      _indonesiaKeyword.hasMatch(t.artist) ||
      _indonesiaKeyword.hasMatch(t.album);

  /// Mencari lagu real dari API untuk [sessionId]. Mengembalikan list kosong
  /// jika tidak ada hasil (tidak pernah mengisi dengan data dummy).
  static Future<List<Track>> getTracksForSession(
    String sessionId, {
    Random? random,
  }) async {
    final rule = rules[sessionId];
    if (rule == null) return const [];

    // Tahap 1: query Indonesia.
    final primary = <String, Track>{};
    final primaryHits = <String, int>{};
    await _collect(rule.queries, primary, primaryHits);

    // Tahap 2: query umum, hanya untuk menambal kekurangan.
    final general = <String, Track>{};
    final generalHits = <String, int>{};
    if (primary.length < targetCount) {
      final queries = <String>{
        ...rule.fallbackQueries,
        ...fallbackQueries,
      }.where((q) => !rule.queries.contains(q)).toList();
      await _collect(queries, general, generalHits);
      // Lagu yang sudah ada di kandidat utama tidak dihitung dua kali.
      general.removeWhere((key, _) => primary.containsKey(key));
    }

    if (primary.isEmpty && general.isEmpty) return const [];

    // Noise kecil membuat kombinasi bisa berbeda pada regenerate berikutnya.
    final rnd = random ?? Random();

    final primaryScored = <MapEntry<Track, double>>[
      for (final e in primary.entries)
        MapEntry(
          e.value,
          primaryHits[e.key]! * _primaryHitWeight +
              (hasIndonesiaKeyword(e.value) ? _keywordBonus : 0) +
              rnd.nextDouble() * 1.5,
        ),
    ]..sort((a, b) => b.value.compareTo(a.value));

    final result = <Track>[
      for (final e in primaryScored.take(targetCount)) e.key,
    ];

    // Kandidat umum selalu di bawah kandidat Indonesia.
    final missing = targetCount - result.length;
    if (missing > 0 && general.isNotEmpty) {
      final generalScored = <MapEntry<Track, double>>[
        for (final e in general.entries)
          MapEntry(e.value, generalHits[e.key]! + rnd.nextDouble() * 1.5),
      ]..sort((a, b) => b.value.compareTo(a.value));
      result.addAll([for (final e in generalScored.take(missing)) e.key]);
    }
    return result;
  }

  /// Menjalankan [queries] secara paralel, menggabungkan hasilnya ke [byKey]
  /// (dedupe source + id) dan menghitung berapa query yang memuat tiap lagu.
  static Future<void> _collect(
    List<String> queries,
    Map<String, Track> byKey,
    Map<String, int> hits,
  ) async {
    final results = await Future.wait([
      for (final q in queries) searchTracks(q),
    ]);
    for (final list in results) {
      final seenInQuery = <String>{};
      for (final t in list) {
        final key = trackKey(t);
        if (!seenInQuery.add(key)) continue;
        byKey.putIfAbsent(key, () => t);
        hits[key] = (hits[key] ?? 0) + 1;
      }
    }
  }

  /// Total durasi dari lagu yang benar-benar ada di sesi, dibulatkan ke menit.
  static String durationLabel(List<Track> tracks) {
    if (tracks.isEmpty) return '0 mnt';
    var total = Duration.zero;
    for (final t in tracks) {
      total += t.duration;
    }
    final minutes = (total.inSeconds / 60).round();
    return '${minutes < 1 ? 1 : minutes} mnt';
  }
}

/// Hasil kurasi satu sesi yang tersimpan di cache.
class SessionResult {
  const SessionResult({
    this.tracks = const [],
    this.loadedAt,
    this.loading = false,
  });

  final List<Track> tracks;
  final DateTime? loadedAt;
  final bool loading;

  bool get isFresh =>
      loadedAt != null &&
      tracks.isNotEmpty &&
      DateTime.now().difference(loadedAt!) < SessionCuratorNotifier.ttl;

  SessionResult copyWith({
    List<Track>? tracks,
    DateTime? loadedAt,
    bool? loading,
  }) =>
      SessionResult(
        tracks: tracks ?? this.tracks,
        loadedAt: loadedAt ?? this.loadedAt,
        loading: loading ?? this.loading,
      );
}

/// Cache in-memory hasil kurasi per sesi. Rebuild widget hanya membaca state;
/// request ke API hanya terjadi lewat [ensure] ketika cache belum ada,
/// sudah kedaluwarsa, atau diminta ulang dengan `force: true`.
class SessionCuratorNotifier extends Notifier<Map<String, SessionResult>> {
  static const Duration ttl = Duration(hours: 3);

  final Map<String, Future<void>> _inflight = {};

  @override
  Map<String, SessionResult> build() => const {};

  Future<void> ensure(String sessionId, {bool force = false}) {
    final cur = state[sessionId];
    if (!force && cur != null && cur.isFresh) return Future.value();
    return _inflight[sessionId] ??= _load(sessionId).whenComplete(() {
      // Blok tanpa return: jika future hasil remove() dikembalikan,
      // whenComplete akan menunggu dirinya sendiri dan tidak pernah selesai.
      _inflight.remove(sessionId);
    });
  }

  Future<void> _load(String sessionId) async {
    final previous = state[sessionId] ?? const SessionResult();
    state = {...state, sessionId: previous.copyWith(loading: true)};
    try {
      final fresh = await SessionCurator.getTracksForSession(sessionId);
      if (fresh.isNotEmpty) {
        state = {
          ...state,
          sessionId: SessionResult(tracks: fresh, loadedAt: DateTime.now()),
        };
        return;
      }
    } catch (_) {
      // Jatuh ke cache lama di bawah.
    }
    // API gagal / kosong: pertahankan cache lama jika ada.
    state = {...state, sessionId: previous.copyWith(loading: false)};
  }
}

final sessionCuratorProvider =
    NotifierProvider<SessionCuratorNotifier, Map<String, SessionResult>>(
        SessionCuratorNotifier.new);
