import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/state/app_state.dart';
import '../api/nara_api_client.dart';
import '../history/listening_history.dart';
import '../models/models.dart';
import 'session_curator.dart';

/// Satu kartu playlist personal pada section "Dibuat Untukmu".
class MadeForYouMix {
  const MadeForYouMix({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.tracks,
    this.artworkUrl,
  });

  final String id;
  final String title;
  final String subtitle;
  final List<Track> tracks;
  final String? artworkUrl;

  Playlist toPlaylist() => Playlist(
    id: id,
    title: title,
    subtitle: subtitle,
    artworkUrl: artworkUrl,
    trackIds: [for (final t in tracks) t.id],
  );
}

class MadeForYouState {
  const MadeForYouState({
    this.mixes = const [],
    this.loadedAt,
    this.loading = false,
  });

  final List<MadeForYouMix> mixes;
  final DateTime? loadedAt;
  final bool loading;

  bool get isFresh =>
      loadedAt != null &&
      mixes.isNotEmpty &&
      DateTime.now().difference(loadedAt!) < MadeForYouNotifier.ttl;

  MadeForYouState copyWith({
    List<MadeForYouMix>? mixes,
    DateTime? loadedAt,
    bool? loading,
  }) => MadeForYouState(
    mixes: mixes ?? this.mixes,
    loadedAt: loadedAt ?? this.loadedAt,
    loading: loading ?? this.loading,
  );
}

typedef MadeForYouSearchFn = Future<List<Track>> Function(String query);

/// Pembangun playlist personal "Dibuat Untukmu" berbasis riwayat dengar,
/// lagu favorit, dan chart Indonesia.
abstract final class MadeForYouCurator {
  static const int maxTracksPerMix = 12;

  static String timeMixTitle(DateTime now) {
    final hour = now.hour;
    if (hour >= 5 && hour < 11) return 'Teman Pagi';
    if (hour >= 11 && hour < 15) return 'Santai Siang';
    if (hour >= 15 && hour < 19) return 'Mix Sore';
    return 'Teman Malam';
  }

  static String _timeMixQuery(DateTime now) {
    final hour = now.hour;
    if (hour >= 5 && hour < 11) return 'lagu pagi santai indonesia';
    if (hour >= 11 && hour < 15) return 'pop indonesia santai';
    if (hour >= 15 && hour < 19) return 'lagu sore akustik indonesia';
    return 'lagu malam tenang indonesia';
  }

  static List<Track> _dedupeTake(Iterable<Track> source, int limit) {
    final seen = <String>{};
    final out = <Track>[];
    for (final t in source) {
      if (t.id.isEmpty) continue;
      if (seen.add(t.id)) {
        out.add(t);
        if (out.length >= limit) break;
      }
    }
    return out;
  }

  static String? _pickTopArtist(
    List<ListeningEntry> history,
    DateTime now,
  ) {
    if (history.isEmpty) return null;
    final scores = <String, ({String display, double score})>{};
    final nowUtc = now.toUtc();
    for (final e in history) {
      final raw = e.artist.split(',').first.trim();
      final norm = raw.toLowerCase();
      if (norm.isEmpty || norm == 'artis tidak diketahui' || norm == 'unknown artist') {
        continue;
      }
      final ageDays = nowUtc.difference(e.lastPlayedAt.toUtc()).inHours / 24.0;
      final decay = 1.0 / (1.0 + (ageDays < 0 ? 0.0 : ageDays) / 4.0);
      final delta = e.playCount * (decay + 0.05);
      final prev = scores[norm];
      scores[norm] = (
        display: prev?.display ?? raw,
        score: (prev?.score ?? 0) + delta,
      );
    }
    if (scores.isEmpty) return null;
    final sorted = scores.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return sorted.first.display;
  }

  /// Menyusun 3–4 mix personal untuk user saat ini.
  static Future<List<MadeForYouMix>> buildMixes({
    required List<ListeningEntry> history,
    required Set<String> favoriteIds,
    required List<Track> recentTracks,
    required List<Track> catalogTracks,
    required List<Track> indonesiaTopTracks,
    DateTime? now,
    MadeForYouSearchFn? search,
  }) async {
    final currentTime = now ?? DateTime.now();
    final searchFn = search ?? NaraApiClient.searchTracks;

    final byId = <String, Track>{
      for (final t in catalogTracks) t.id: t,
      for (final t in indonesiaTopTracks) t.id: t,
      for (final t in recentTracks) t.id: t,
    };

    // 1. Tentukan artis teratas dari riwayat dengar (recency-aware),
    //    atau fallback ke artis dari lagu favorit / chart Indonesia.
    String? primaryArtist = _pickTopArtist(history, currentTime);
    if (primaryArtist == null) {
      for (final id in favoriteIds) {
        final favTrack = byId[id];
        if (favTrack != null && favTrack.artist.trim().isNotEmpty) {
          primaryArtist = favTrack.artist.split(',').first.trim();
          break;
        }
      }
    }
    primaryArtist ??= indonesiaTopTracks.isNotEmpty
        ? indonesiaTopTracks.first.artist.split(',').first.trim()
        : 'Tulus';

    // Jalankan pencarian API untuk Mix Artis & Mix Sesuai Jam secara paralel.
    final artistFuture = searchFn(primaryArtist).catchError((_) => <Track>[]);
    final timeFuture = searchFn(_timeMixQuery(currentTime)).catchError(
      (_) => <Track>[],
    );
    final results = await Future.wait<List<Track>>([artistFuture, timeFuture]);
    final artistTracks = results[0];
    final timeSearchTracks = results[1];

    final mixes = <MadeForYouMix>[];

    // Mix 1: Mix Artis Favorit (atau artis teratas chart jika user baru)
    final mix1Tracks = _dedupeTake([
      ...artistTracks,
      ...recentTracks.where(
        (t) => t.artist.toLowerCase().contains(primaryArtist!.toLowerCase()),
      ),
      ...indonesiaTopTracks,
    ], maxTracksPerMix);
    if (mix1Tracks.isNotEmpty) {
      mixes.add(
        MadeForYouMix(
          id: 'mfy-artist',
          title: 'Mix $primaryArtist',
          subtitle:
              '${mix1Tracks.length} lagu  ·  ${SessionCurator.durationLabel(mix1Tracks)}',
          artworkUrl: mix1Tracks.first.artworkUrl,
          tracks: mix1Tracks,
        ),
      );
    }

    // Mix 2: Putar Lagi (dari riwayat & favorit user)
    final playedPool = <Track>[
      ...recentTracks,
      for (final id in favoriteIds)
        if (byId[id] != null) byId[id]!,
    ];
    final hasPersonalPool = playedPool.isNotEmpty;
    final replayTracks = _dedupeTake(
      hasPersonalPool
          ? [...playedPool, ...catalogTracks]
          : [...indonesiaTopTracks.skip(3), ...catalogTracks],
      maxTracksPerMix,
    );
    if (replayTracks.isNotEmpty) {
      mixes.add(
        MadeForYouMix(
          id: 'mfy-replay',
          title: hasPersonalPool ? 'Putar Lagi' : 'Pilihan Populer',
          subtitle: hasPersonalPool
              ? 'Lagu yang sering kamu dengar'
              : 'Lagu pilihan hari ini',
          artworkUrl: replayTracks.first.artworkUrl,
          tracks: replayTracks,
        ),
      );
    }

    // Mix 3: Temuan Baru (lagu yang belum pernah diputar user)
    final playedIds = <String>{
      for (final e in history) e.trackId,
      for (final t in recentTracks) t.id,
    };
    final discoveryPool = <Track>[
      for (final t in indonesiaTopTracks)
        if (!playedIds.contains(t.id)) t,
      for (final t in catalogTracks)
        if (!playedIds.contains(t.id)) t,
    ];
    final discoveryTracks = _dedupeTake(
      discoveryPool.isNotEmpty ? discoveryPool : indonesiaTopTracks,
      maxTracksPerMix,
    );
    if (discoveryTracks.isNotEmpty) {
      mixes.add(
        MadeForYouMix(
          id: 'mfy-discovery',
          title: 'Temuan Baru',
          subtitle: 'Rekomendasi segar untukmu',
          artworkUrl: discoveryTracks.first.artworkUrl,
          tracks: discoveryTracks,
        ),
      );
    }

    // Mix 4: Mix Sesuai Jam (Teman Pagi / Santai Siang / Mix Sore / Teman Malam)
    final timeTracks = _dedupeTake([
      ...timeSearchTracks,
      ...catalogTracks.reversed,
      ...indonesiaTopTracks.reversed,
    ], maxTracksPerMix);
    if (timeTracks.isNotEmpty) {
      mixes.add(
        MadeForYouMix(
          id: 'mfy-time',
          title: timeMixTitle(currentTime),
          subtitle:
              '${timeTracks.length} lagu  ·  ${SessionCurator.durationLabel(timeTracks)}',
          artworkUrl: timeTracks.first.artworkUrl,
          tracks: timeTracks,
        ),
      );
    }

    return mixes;
  }
}

class MadeForYouNotifier extends Notifier<MadeForYouState> {
  static const Duration ttl = Duration(minutes: 30);

  Future<void>? _inflight;

  @override
  MadeForYouState build() => const MadeForYouState();

  Future<void> ensure({bool force = false}) {
    if (!force && state.isFresh) return Future.value();
    return _inflight ??= _load().whenComplete(() {
      _inflight = null;
    });
  }

  Future<void> _load() async {
    state = state.copyWith(loading: true);
    try {
      final history = ref.read(listeningHistoryProvider);
      final favoriteIds = ref.read(favoritesProvider);
      final recentTracks = ref.read(recentlyPlayedProvider);
      final catalogTracks = ref.read(tracksProvider);
      final indonesiaTop = ref.read(indonesiaTopTracksProvider);

      final mixes = await MadeForYouCurator.buildMixes(
        history: history,
        favoriteIds: favoriteIds,
        recentTracks: recentTracks,
        catalogTracks: catalogTracks,
        indonesiaTopTracks: indonesiaTop,
      );
      if (mixes.isNotEmpty) {
        state = MadeForYouState(
          mixes: mixes,
          loadedAt: DateTime.now(),
          loading: false,
        );
        return;
      }
    } catch (_) {
      // Pertahankan cache lama jika ada.
    }
    state = state.copyWith(loading: false);
  }
}

final madeForYouProvider =
    NotifierProvider<MadeForYouNotifier, MadeForYouState>(
      MadeForYouNotifier.new,
    );
