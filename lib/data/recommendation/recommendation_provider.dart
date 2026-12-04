import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/state/app_state.dart';
import '../models/models.dart';
import 'recommendation_engine.dart';

/// Engine rekomendasi "Pilihan NARA" yang membaca state yang sudah ada
/// (Listening History, Baru Diputar, lagu yang sedang diputar) secara
/// read-only.
final recommendationEngineProvider = Provider<RecommendationEngine>((ref) {
  return RecommendationEngine(
    readHistory: () => ref.read(listeningHistoryProvider),
    readRecentlyPlayed: () => ref.read(recentlyPlayedProvider),
    readCurrentTrack: () => ref.read(playerProvider).current,
    readFavorites: () => ref.read(favoritesProvider),
    readSkippedKeys: () => ref.read(skippedTrackKeysProvider),
    readSeedArtists: () => ref.read(onboardingArtistsProvider),
  );
});

/// State untuk Hero "Pilihan NARA" di Beranda.
class HeroRecommendationState {
  const HeroRecommendationState({
    this.track,
    this.reason,
    this.queue = const [],
    this.isLoading = false,
    this.hasLoaded = false,
  });

  final Track? track;
  final String? reason;
  final List<Track> queue;
  final bool isLoading;
  final bool hasLoaded;
}

/// Menyimpan dan men-cache 1 lagu rekomendasi dari [RecommendationEngine]
/// agar tidak melakukan request berulang setiap rebuild atau kembali ke Beranda.
class HeroRecommendationNotifier extends Notifier<HeroRecommendationState> {
  @override
  HeroRecommendationState build() => const HeroRecommendationState();

  Future<void> ensure({bool force = false}) async {
    if (state.isLoading) return;
    if (state.hasLoaded && !force) return;

    state = HeroRecommendationState(
      track: state.track,
      reason: state.reason,
      queue: state.queue,
      isLoading: true,
      hasLoaded: state.hasLoaded,
    );

    try {
      final engine = ref.read(recommendationEngineProvider);
      final pkg = await engine.getRecommendationPackage(
        excludeTrack: force ? state.track : null,
      );
      if (!ref.mounted) return;
      state = HeroRecommendationState(
        track: pkg.track,
        reason: pkg.reason,
        queue: pkg.queue,
        isLoading: false,
        hasLoaded: true,
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = HeroRecommendationState(
        track: state.track,
        reason: state.reason,
        queue: state.queue,
        isLoading: false,
        hasLoaded: true,
      );
    }
  }
}

final heroRecommendationProvider =
    NotifierProvider<HeroRecommendationNotifier, HeroRecommendationState>(
        HeroRecommendationNotifier.new);
