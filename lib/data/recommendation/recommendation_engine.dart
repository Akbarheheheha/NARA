import 'dart:math';

import '../api/nara_api_client.dart';
import '../history/listening_history.dart';
import '../models/models.dart';

/// Bobot scoring Recommendation Engine v1. Semua angka ada di sini supaya
/// mudah diubah tanpa menyentuh logika.
class RecommendationConfig {
  const RecommendationConfig({
    this.topArtistCount = 5,
    this.artistDecayHalfLifeDays = 4.0,
    this.historicalPlayWeight = 0.05,
    this.artistRecencyBonus = 1.5,
    this.artistWeight = 40,
    this.unheardBonus = 30,
    this.playCountPenalty = 4,
    this.maxPlayCountPenalty = 40,
    this.recentlyPlayedPenalty = 60,
    this.recentlyPlayedWindow = 5,
    this.recentHistoryPenalty = 40,
    this.recentHistoryWindow = const Duration(hours: 6),
    this.skipPenalty = 45,
    this.favoriteBoost = 25,
    this.seedArtistScore = 1.0,
    this.relatedDiscoveryBonus = 15,
    this.pickFromTop = 3,
    this.pickBaseWeight = 10,
    this.fallbackQueries = defaultFallbackQueries,
  });

  /// Pencarian umum, hanya dipakai jika kandidat dari artis favorit kosong.
  static const List<String> defaultFallbackQueries = [
    'lagu indonesia populer',
    'pop indonesia',
  ];

  /// Jumlah artis teratas (menurut skor recency + playCount) yang dipakai sebagai
  /// sumber pencarian kandidat. Membatasi jumlah request API per rekomendasi.
  final int topArtistCount;

  /// Waktu paruh (dalam hari) untuk penurunan bobot aktivitas artis:
  /// `decay = 1 / (1 + ageDays / artistDecayHalfLifeDays)`.
  final double artistDecayHalfLifeDays;

  /// Fraksi bobot dari total playCount historis yang tetap dipertahankan
  /// meskipun aktivitas sudah lama.
  final double historicalPlayWeight;

  /// Bonus tambahan berdasarkan seberapa baru artis terakhir kali didengar
  /// (`artistRecencyBonus * decay(mostRecentPlayedAt)`).
  final double artistRecencyBonus;

  /// Skor maksimum untuk artis teratas. Artis lain mendapat bagian
  /// proporsional terhadap skor gabungan (recency + playCount)-nya.
  final double artistWeight;

  /// Bonus untuk lagu yang belum pernah masuk Listening History.
  final double unheardBonus;

  /// Penalti per playCount untuk lagu yang sudah pernah didengar, dibatasi
  /// [maxPlayCountPenalty].
  final double playCountPenalty;
  final double maxPlayCountPenalty;

  /// Penalti jika lagu ada di [recentlyPlayedWindow] entry teratas Baru Diputar.
  final double recentlyPlayedPenalty;
  final int recentlyPlayedWindow;

  /// Penalti jika lagu terakhir didengar dalam [recentHistoryWindow].
  final double recentHistoryPenalty;
  final Duration recentHistoryWindow;

  /// Penalti jika lagu baru saja di-skip cepat (< 25 detik) oleh pengguna.
  final double skipPenalty;

  /// Bonus jika lagu ada di daftar Favorit pengguna.
  final double favoriteBoost;

  /// Bonus skor kecil untuk artis pilihan onboarding. Sengaja lebih kecil dari
  /// skor satu kali dengar, jadi history asli cepat mengalahkannya.
  final double seedArtistScore;

  /// Bonus penemuan untuk lagu terkait dari artis lain (radio/co-listening).
  final double relatedDiscoveryBonus;

  /// Pemenang dipilih secara berbobot dari [pickFromTop] kandidat teratas
  /// dengan artis berbeda, supaya tidak selalu dari artis yang sama. Nilai 1
  /// berarti selalu kandidat dengan skor tertinggi.
  final int pickFromTop;

  /// Bobot dasar pemilihan: bobot = skor - skor terendah + [pickBaseWeight].
  final double pickBaseWeight;

  final List<String> fallbackQueries;
}

/// Kandidat beserta skornya.
class ScoredTrack {
  const ScoredTrack(this.track, this.score);

  final Track track;
  final double score;
}

/// Paket rekomendasi lengkap untuk Hero "Pilihan NARA" (lagu utama + alasan + antrean radio).
class RecommendationPackage {
  const RecommendationPackage({
    this.track,
    this.reason,
    this.queue = const [],
  });

  final Track? track;
  final String? reason;
  final List<Track> queue;
}

class _ArtistSignal {
  _ArtistSignal(this.name, this.norm);

  final String name;
  final String norm;
  int plays = 0;
  double decayedPlays = 0;
  DateTime? latestPlayedAt;
  double score = 0;
}

/// Recommendation Engine v1 untuk "Pilihan NARA" (recency-aware).
///
/// Tanpa genre/mood dan tanpa ML. Sinyal utamanya kombinasi kekuatan historis
/// (total playCount) dan aktivitas terbaru (`lastPlayedAt` dengan time decay).
/// Kandidat hanya berasal dari pencarian API yang sudah ada; jika tidak ada,
/// hasilnya `null`.
class RecommendationEngine {
  RecommendationEngine({
    required this.readHistory,
    required this.readRecentlyPlayed,
    required this.readCurrentTrack,
    this.readFavorites,
    this.readSkippedKeys,
    this.readSeedArtists,
    Future<List<Track>> Function(String query)? searchTracks,
    Future<List<Track>> Function(String trackId)? fetchRelated,
    DateTime Function()? now,
    Random? random,
    this.config = const RecommendationConfig(),
  })  : _search = searchTracks ?? NaraApiClient.searchTracks,
        _fetchRelated = fetchRelated ??
            (searchTracks != null ? null : NaraApiClient.fetchRelatedTracks),
        _now = now ?? DateTime.now,
        _random = random ?? Random();

  /// Pembaca data, dibuat sebagai fungsi supaya engine tidak terikat Riverpod.
  final List<ListeningEntry> Function() readHistory;
  final List<Track> Function() readRecentlyPlayed;
  final Track? Function() readCurrentTrack;
  final Set<String> Function()? readFavorites;
  final Set<String> Function()? readSkippedKeys;

  /// Nama artis pilihan onboarding (opsional), dipakai sebagai sinyal awal.
  final List<String> Function()? readSeedArtists;

  final Future<List<Track>> Function(String query) _search;
  final Future<List<Track>> Function(String trackId)? _fetchRelated;
  final DateTime Function() _now;
  final Random _random;
  final RecommendationConfig config;

  /// Artis tanpa arti sebagai sinyal (placeholder bawaan project).
  static const Set<String> _ignoredArtists = {
    '',
    'perangkat lokal',
    'artis tidak diketahui',
  };

  static String _key(Track t) => ListeningEntry.keyOf(t.source, t.id);

  static String _norm(String artist) => artist.trim().toLowerCase();

  double _timeDecay(DateTime playedAt, DateTime nowUtc) {
    final diffMinutes = nowUtc.difference(playedAt.toUtc()).inMinutes;
    final ageDays = max(0.0, diffMinutes / 1440.0);
    final halfLife = max(0.1, config.artistDecayHalfLifeDays);
    return 1.0 / (1.0 + ageDays / halfLife);
  }

  /// Maksimal satu lagu. `null` jika tidak ada kandidat atau terjadi error.
  /// Jika [excludeTrack] diberikan dan masih ada kandidat lain, lagu tersebut
  /// dilewati supaya refresh menampilkan pilihan yang baru.
  Future<Track?> getRecommendation({Track? excludeTrack}) async {
    final pkg = await getRecommendationPackage(excludeTrack: excludeTrack);
    return pkg.track;
  }

  /// Paket rekomendasi v2: lagu utama + alasan singkat + antrean radio (hingga 15 lagu).
  Future<RecommendationPackage> getRecommendationPackage({
    Track? excludeTrack,
  }) async {
    try {
      final history = readHistory();
      final recent = readRecentlyPlayed();
      final favoriteIds = readFavorites?.call() ?? const <String>{};
      final now = _now().toUtc();
      final artists = _topArtists(history, now);
      final seed = _pickSeedTrack(recent, history, favoriteIds);

      final ranked = await rankCandidates();
      if (ranked.isEmpty) return const RecommendationPackage();
      final pool = excludeTrack == null
          ? ranked
          : ranked
              .where((c) => _key(c.track) != _key(excludeTrack))
              .toList();
      final effective = pool.isEmpty ? ranked : pool;
      final winner = _pick(effective).track;

      final queue = <Track>[winner];
      final winnerKey = _key(winner);
      for (final c in effective) {
        if (_key(c.track) == winnerKey) continue;
        queue.add(c.track);
        if (queue.length >= 15) break;
      }

      final reason = _buildReason(
        winner: winner,
        seed: seed,
        artists: artists,
        favoriteIds: favoriteIds,
      );
      return RecommendationPackage(track: winner, reason: reason, queue: queue);
    } catch (_) {
      return const RecommendationPackage();
    }
  }

  Track? _pickSeedTrack(
    List<Track> recent,
    List<ListeningEntry> history,
    Set<String> favoriteIds,
  ) {
    for (final t in recent) {
      if (favoriteIds.contains(t.id) &&
          t.source == TrackSource.streaming &&
          !t.id.startsWith('dz:') &&
          !t.id.startsWith('itunes:')) {
        return t;
      }
    }
    for (final t in recent) {
      if (t.source == TrackSource.streaming &&
          !t.id.startsWith('dz:') &&
          !t.id.startsWith('itunes:')) {
        return t;
      }
    }
    if (history.isNotEmpty) {
      final sorted = [...history]
        ..sort((a, b) => b.lastPlayedAt.compareTo(a.lastPlayedAt));
      for (final e in sorted) {
        if (e.source == TrackSource.streaming &&
            !e.trackId.startsWith('dz:') &&
            !e.trackId.startsWith('itunes:')) {
          return Track(
            id: e.trackId,
            title: e.title,
            artist: e.artist,
            album: e.album,
            duration: Duration.zero,
            source: e.source,
          );
        }
      }
    }
    return null;
  }

  String _buildReason({
    required Track winner,
    required Track? seed,
    required List<_ArtistSignal> artists,
    required Set<String> favoriteIds,
  }) {
    final winnerArtist = _norm(winner.artist);
    final topArtistMatch = _matchArtist(winner, artists);
    if (topArtistMatch != null) {
      return 'Karena kamu sering putar ${topArtistMatch.name}';
    }
    if (seed != null && _norm(seed.artist) != winnerArtist) {
      return 'Mirip dengan ${seed.title}';
    }
    if (favoriteIds.isNotEmpty) {
      return 'Sesuai lagu favoritmu';
    }
    return 'Pilihan hari ini';
  }

  /// Seluruh kandidat berurutan dari skor tertinggi (tanpa duplikat).
  /// Kandidat dari artis favorit lebih dulu; fallback umum hanya dicari jika
  /// kandidat tersebut kosong.
  Future<List<ScoredTrack>> rankCandidates() async {
    final history = readHistory();
    final recent = readRecentlyPlayed();
    final current = readCurrentTrack();
    final favoriteIds = readFavorites?.call() ?? const <String>{};
    final skippedKeys = readSkippedKeys?.call() ?? const <String>{};
    final now = _now().toUtc();
    final artists = _topArtists(history, now);
    final historyByKey = {for (final e in history) e.key: e};
    final recentKeys = {
      for (final t in recent.take(config.recentlyPlayedWindow)) _key(t),
    };
    final currentKey = current == null ? null : _key(current);
    final seed = _pickSeedTrack(recent, history, favoriteIds);
    final relatedKeys = <String>{};

    List<ScoredTrack> score(Iterable<Track> pool) {
      final maxArtistScore =
          artists.isEmpty || artists.first.score <= 0 ? 1.0 : artists.first.score;
      final scored = <ScoredTrack>[];
      for (final t in pool) {
        final key = _key(t);
        var s = 0.0;
        final match = _matchArtist(t, artists);
        if (match != null) {
          s += config.artistWeight * match.score / maxArtistScore;
        }
        if (favoriteIds.contains(t.id)) {
          s += config.favoriteBoost;
        }
        if (relatedKeys.contains(key) &&
            seed != null &&
            _norm(t.artist) != _norm(seed.artist)) {
          s += config.relatedDiscoveryBonus;
        }
        final entry = historyByKey[key];
        if (entry == null) {
          s += config.unheardBonus;
        } else {
          s -= min(
            entry.playCount * config.playCountPenalty,
            config.maxPlayCountPenalty,
          );
          if (now.difference(entry.lastPlayedAt) < config.recentHistoryWindow) {
            s -= config.recentHistoryPenalty;
          }
        }
        if (recentKeys.contains(key)) s -= config.recentlyPlayedPenalty;
        if (skippedKeys.contains(key)) s -= config.skipPenalty;
        scored.add(ScoredTrack(t, s));
      }
      scored.sort((a, b) {
        final c = b.score.compareTo(a.score);
        return c != 0 ? c : _key(a.track).compareTo(_key(b.track));
      });
      return scored;
    }

    // Tahap 1: kandidat dari artis teratas (recency + playCount) + radio lagu terkait.
    if (artists.isNotEmpty || (_fetchRelated != null && seed != null)) {
      final artistFuture = artists.isNotEmpty
          ? _collect(
              [for (final a in artists) a.name],
              currentKey,
              accept: (t) => _matchArtist(t, artists) != null,
            )
          : Future.value(const <Track>[]);
      final relatedFuture = (_fetchRelated != null && seed != null)
          ? _safeRelated(seed.id)
          : Future.value(const <Track>[]);

      final results = await Future.wait<List<Track>>([
        artistFuture,
        relatedFuture,
      ]);
      final merged = <String, Track>{};
      for (final t in results[0]) {
        merged.putIfAbsent(_key(t), () => t);
      }
      for (final t in results[1]) {
        if (t.id.isEmpty) continue;
        final key = _key(t);
        if (key == currentKey) continue;
        relatedKeys.add(key);
        merged.putIfAbsent(key, () => t);
      }
      if (merged.isNotEmpty) return score(merged.values);
    }

    // Tahap 2: fallback pencarian umum.
    final fallback = await _collect(config.fallbackQueries, currentKey);
    return score(fallback);
  }

  List<_ArtistSignal> _topArtists(List<ListeningEntry> history, DateTime nowUtc) {
    final byNorm = <String, _ArtistSignal>{};
    for (final e in history) {
      final n = _norm(e.artist);
      if (_ignoredArtists.contains(n)) continue;
      final signal = byNorm.putIfAbsent(n, () => _ArtistSignal(e.artist.trim(), n));
      final decay = _timeDecay(e.lastPlayedAt, nowUtc);
      signal.plays += e.playCount;
      signal.decayedPlays += e.playCount * decay;
      if (signal.latestPlayedAt == null ||
          e.lastPlayedAt.isAfter(signal.latestPlayedAt!)) {
        signal.latestPlayedAt = e.lastPlayedAt;
      }
    }

    for (final s in byNorm.values) {
      final latestDecay =
          s.latestPlayedAt == null ? 0.0 : _timeDecay(s.latestPlayedAt!, nowUtc);
      s.score = s.decayedPlays +
          (config.historicalPlayWeight * s.plays) +
          (config.artistRecencyBonus * latestDecay);
    }

    for (final name in readSeedArtists?.call() ?? const <String>[]) {
      final n = _norm(name);
      if (_ignoredArtists.contains(n)) continue;
      final signal =
          byNorm.putIfAbsent(n, () => _ArtistSignal(name.trim(), n));
      signal.score += config.seedArtistScore;
    }

    final list = byNorm.values.toList()
      ..sort((a, b) {
        final c = b.score.compareTo(a.score);
        if (c != 0) return c;
        final p = b.plays.compareTo(a.plays);
        return p != 0 ? p : a.norm.compareTo(b.norm);
      });
    return list.take(config.topArtistCount).toList();
  }

  _ArtistSignal? _matchArtist(Track t, List<_ArtistSignal> artists) {
    final a = _norm(t.artist);
    if (a.isEmpty) return null;
    for (final s in artists) {
      if (a == s.norm || a.contains(s.norm)) return s;
    }
    return null;
  }

  /// Menjalankan [queries] paralel, menggabungkan hasil tanpa duplikat
  /// (source + id), dan membuang lagu yang sedang diputar. Query yang gagal
  /// dianggap kosong.
  Future<List<Track>> _collect(
    List<String> queries,
    String? currentKey, {
    bool Function(Track)? accept,
  }) async {
    final results = await Future.wait([
      for (final q in queries) _safeSearch(q),
    ]);
    final byKey = <String, Track>{};
    for (final list in results) {
      for (final t in list) {
        if (t.id.isEmpty) continue;
        final key = _key(t);
        if (key == currentKey) continue;
        if (accept != null && !accept(t)) continue;
        byKey.putIfAbsent(key, () => t);
      }
    }
    return byKey.values.toList();
  }

  Future<List<Track>> _safeSearch(String query) async {
    try {
      return await _search(query);
    } catch (_) {
      return const [];
    }
  }

  Future<List<Track>> _safeRelated(String trackId) async {
    final fn = _fetchRelated;
    if (fn == null) return const [];
    try {
      return await fn(trackId);
    } catch (_) {
      return const [];
    }
  }

  /// Pilih berbobot dari beberapa kandidat teratas (prioritas artis berbeda,
  /// lalu isi slot tersisa dari skor teratas jika variasi artis kurang dari [pickFromTop]).
  ScoredTrack _pick(List<ScoredTrack> ranked) {
    final k = config.pickFromTop;
    if (k <= 1 || ranked.length == 1) return ranked.first;
    final seenArtists = <String>{};
    final seenKeys = <String>{};
    final top = <ScoredTrack>[];
    for (final c in ranked) {
      if (seenArtists.add(_norm(c.track.artist))) {
        top.add(c);
        seenKeys.add(_key(c.track));
      }
      if (top.length >= k) break;
    }
    if (top.length < k) {
      for (final c in ranked) {
        if (seenKeys.add(_key(c.track))) top.add(c);
        if (top.length >= k) break;
      }
    }
    if (top.length == 1) return top.first;
    final lowest = top.map((c) => c.score).reduce(min);
    final weights = [
      for (final c in top) c.score - lowest + config.pickBaseWeight,
    ];
    final total = weights.fold<double>(0, (a, b) => a + b);
    var roll = _random.nextDouble() * total;
    for (var i = 0; i < top.length; i++) {
      roll -= weights[i];
      if (roll < 0) return top[i];
    }
    return top.last;
  }
}
