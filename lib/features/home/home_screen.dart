import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_router.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../data/curation/made_for_you_curator.dart';
import '../../data/curation/session_curator.dart';
import '../../data/models/models.dart';
import '../../data/recommendation/recommendation_provider.dart';
import '../../shared/widgets/artwork_tile.dart';
import '../../shared/widgets/offline_state_view.dart';
import '../../shared/widgets/section_header.dart';
import '../../shared/widgets/state_views.dart';
import '../../shared/widgets/track_list_sheet.dart';
import '../player/now_playing_screen.dart';
import 'nara_pull_refresh.dart';

String greetingFor(DateTime now) {
  final h = now.hour;
  if (h < 11) return 'Selamat pagi';
  if (h < 15) return 'Selamat siang';
  if (h < 18) return 'Selamat sore';
  return 'Selamat malam';
}

typedef _Session = ({String id, String title, String subtitle});

/// Beranda NARA: bersih, minimal, berfokus pada artwork.
/// Latar ivory hangat, tipografi sederhana, tanpa badge, nomor, atau label dekoratif.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with SingleTickerProviderStateMixin {
  String _activeSessionId = 'galau';
  bool _popularIndonesia = true;

  // 550ms total Home Reveal (within 450-600ms target), 70ms stagger (within 60-90ms target).
  static const double _revealTotalMs = 550;
  late final AnimationController _revealController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );

  late final Animation<double> _headerFade;
  late final Animation<Offset> _headerSlide;
  late final Animation<double> _greetingFade;
  late final Animation<double> _featuredFade;
  late final Animation<double> _featuredScale;
  late final Animation<double> _recentFade;
  late final Animation<Offset> _recentSlide;
  late final Animation<double> _sessionFade;
  late final Animation<Offset> _sessionSlide;
  late final Animation<double> _moreFade;
  late final Animation<Offset> _moreSlide;

  bool _revealStarted = false;

  Interval _span(double startMs, double endMs) => Interval(
    (startMs / _revealTotalMs).clamp(0.0, 1.0),
    (endMs / _revealTotalMs).clamp(0.0, 1.0),
    curve: Curves.easeOutCubic,
  );

  static const List<_Session> _sessions = [
    (id: 'galau', title: 'Galau', subtitle: 'Patah hati dan rindu'),
    (id: 'santai', title: 'Santai', subtitle: 'Pelan dan tidak terburu-buru'),
    (id: 'semangat', title: 'Semangat', subtitle: 'Ceria dan penuh energi'),
    (id: 'malam', title: 'Malam', subtitle: 'Pelan, hangat, dan akrab'),
  ];

  @override
  void initState() {
    super.initState();

    // 1. Header: 0ms - 250ms, fade in + slide down ~8px
    final headerCurve = CurvedAnimation(
      parent: _revealController,
      curve: _span(0, 250),
    );
    _headerFade = headerCurve;
    _headerSlide = Tween<Offset>(
      begin: const Offset(0, -0.22),
      end: Offset.zero,
    ).animate(headerCurve);

    // 2. Greeting: 70ms - 320ms, fade in with slight delay
    _greetingFade = CurvedAnimation(
      parent: _revealController,
      curve: _span(70, 320),
    );

    // 3. Featured Artwork: 140ms - 410ms, fade in + scale 0.98 -> 1.0
    final featuredCurve = CurvedAnimation(
      parent: _revealController,
      curve: _span(140, 410),
    );
    _featuredFade = featuredCurve;
    _featuredScale = Tween<double>(
      begin: 0.98,
      end: 1.0,
    ).animate(featuredCurve);

    // 4. Recently Played: 210ms - 475ms, fade in + slide up ~12px
    final recentCurve = CurvedAnimation(
      parent: _revealController,
      curve: _span(210, 475),
    );
    _recentFade = recentCurve;
    _recentSlide = Tween<Offset>(
      begin: const Offset(0, 0.05),
      end: Offset.zero,
    ).animate(recentCurve);

    // 5. Listening Session: 280ms - 520ms (70ms stagger)
    final sessionCurve = CurvedAnimation(
      parent: _revealController,
      curve: _span(280, 520),
    );
    _sessionFade = sessionCurve;
    _sessionSlide = Tween<Offset>(
      begin: const Offset(0, 0.045),
      end: Offset.zero,
    ).animate(sessionCurve);

    // 6. Remaining sections (Made For You & New Releases): 350ms - 550ms (70ms stagger)
    final moreCurve = CurvedAnimation(
      parent: _revealController,
      curve: _span(350, 550),
    );
    _moreFade = moreCurve;
    _moreSlide = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(moreCurve);

    if (SplashSession.homeRevealCompleted) {
      _revealController.value = 1.0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_revealStarted) return;
    _revealStarted = true;

    // Start loading primary Terpopuler charts immediately without waiting 550ms
    // for the reveal animation, queuing charts ahead of background sessions.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(indonesiaChartProvider.notifier).load();
      ref.read(backendTracksProvider.notifier).loadCatalog();
      ref.read(newReleasesProvider.notifier).load();
      ref.read(importedTracksProvider.notifier).scanDeviceMusic();
      _loadSessions();
    });

    if (SplashSession.homeRevealCompleted ||
        MediaQuery.disableAnimationsOf(context)) {
      _revealController.value = 1.0;
      SplashSession.homeRevealCompleted = true;
    } else {
      SplashSession.homeRevealCompleted = true;
      _revealController.forward();
    }
  }

  /// Memanaskan cache Sesi Dengar, Dibuat Untukmu, dan rekomendasi Hero.
  /// Tidak ada request jika cache masih segar.
  void _loadSessions() {
    ref.read(heroRecommendationProvider.notifier).ensure();
    ref.read(madeForYouProvider.notifier).ensure();
    final notifier = ref.read(sessionCuratorProvider.notifier);
    for (final s in _sessions) {
      notifier.ensure(s.id);
    }
  }

  /// Dipanggil custom pull-to-refresh setelah jari dilepas melewati threshold.
  /// Memakai mekanisme yang sudah ada: katalog backend, rekomendasi Hero, dan
  /// cache Sesi Dengar (`force: true`).
  Future<void> _refresh() async {
    final curator = ref.read(sessionCuratorProvider.notifier);
    await Future.wait<void>([
      ref.read(backendTracksProvider.notifier).loadCatalog(force: true),
      ref.read(indonesiaChartProvider.notifier).load(force: true),
      ref.read(newReleasesProvider.notifier).load(force: true),
      ref.read(chartArtistsProvider.notifier).load(force: true),
      ref.read(heroRecommendationProvider.notifier).ensure(force: true),
      ref.read(madeForYouProvider.notifier).ensure(force: true),
      for (final s in _sessions) curator.ensure(s.id, force: true),
    ]);
  }

  /// Tombol "Coba kembali": periksa koneksi dulu; jika sudah online, muat
  /// ulang data asli dari API. Jika masih offline, Offline State dipertahankan.
  Future<void> _retryOnline() async {
    final offline = await ref.read(offlineProvider.notifier).recheck();
    if (offline || !mounted) return;
    await _refresh();
  }

  @override
  void dispose() {
    _revealController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(themeModeProvider);
    final tracks = ref.watch(tracksProvider);
    final albums = ref.watch(albumsProvider);
    final indonesiaTop = ref.watch(indonesiaTopTracksProvider);
    final globalTop = ref.watch(globalTopTracksProvider);
    final popularTracks = _popularIndonesia ? indonesiaTop : globalTop;
    final backendTracks = ref.watch(backendTracksProvider);
    final isCatalogLoading = ref.watch(backendCatalogLoadingProvider);
    final isIndoLoading = ref.watch(indonesiaChartLoadingProvider);
    final isPopularLoading = _popularIndonesia ? isIndoLoading : isCatalogLoading;
    final showSkeleton =
        (isCatalogLoading && backendTracks.isEmpty) &&
        (isIndoLoading && indonesiaTop.isEmpty);
    final player = ref.read(playerProvider.notifier);
    final currentTrack = ref.watch(playerProvider).current;
    final favs = ref.watch(favoritesProvider);
    final recentHistory = ref.watch(recentlyPlayedProvider);
    final isOffline = ref.watch(offlineProvider);
    final showOffline = isOffline &&
        indonesiaTop.isEmpty &&
        globalTop.isEmpty &&
        albums.isEmpty;

    List<Track> tracksForPlaylist(Playlist p, int playlistIdx) {
      if (tracks.isEmpty) return const [];
      final byIdMap = {for (final t in tracks) t.id: t};
      final direct = [
        for (final id in p.trackIds)
          if (byIdMap[id] != null) byIdMap[id]!,
      ];
      return direct;
    }

    void openPlaylist(Playlist p, int playlistIdx) {
      final list = tracksForPlaylist(p, playlistIdx);
      showTrackListSheet(
        context,
        eyebrow: 'Daftar Putar',
        title: p.title,
        subtitle: p.subtitle,
        tracks: list,
        artworkUrl: list.isNotEmpty ? list.first.artworkUrl : p.artworkUrl,
      );
    }

    Future<List<Track>> resolveSessionTracks(_Session s) async {
      final notifier = ref.read(sessionCuratorProvider.notifier);
      var result = ref.read(sessionCuratorProvider)[s.id];
      if (result == null || result.tracks.isEmpty) {
        await notifier.ensure(s.id);
        result = ref.read(sessionCuratorProvider)[s.id];
      }
      return result?.tracks ?? const <Track>[];
    }

    Future<void> quickPlaySession(_Session s) async {
      setState(() => _activeSessionId = s.id);
      final list = await resolveSessionTracks(s);
      if (!mounted || list.isEmpty) return;
      player.playCustomQueue(list, 0);
      showNowPlayingSheet(this.context);
    }

    Future<void> openListeningSession(_Session s) async {
      setState(() => _activeSessionId = s.id);
      final sessionTracks = await resolveSessionTracks(s);
      if (!mounted) return;
      showTrackListSheet(
        this.context,
        eyebrow: 'Sesi Dengar',
        title: s.title,
        subtitle:
            '${s.subtitle}  ·  ${sessionTracks.isEmpty ? 'Belum ada lagu yang cocok' : SessionCurator.durationLabel(sessionTracks)}',
        tracks: sessionTracks,
        artworkUrl: sessionTracks.isEmpty
            ? null
            : sessionTracks.first.artworkUrl,
      );
    }

    final heroState = ref.watch(heroRecommendationProvider);
    final madeForYouState = ref.watch(madeForYouProvider);
    final byTrackId = {for (final t in tracks) t.id: t};
    final history = [
      for (final h in recentHistory)
        (byTrackId[h.id] ?? h).copyWith(isFavorite: favs.contains(h.id)),
    ];
    // Hanya tampilkan lagu yang benar-benar pernah diputar pengguna.
    final recent = history.take(6).toList();
    final madeForYouById = {
      for (final m in madeForYouState.mixes) m.id: m,
    };
    final madeForYou = [
      for (final m in madeForYouState.mixes) m.toPlaylist(),
    ];

    if (showOffline) {
      // Offline: satu halaman penuh, bukan satu section. Header tetap ada.
      return SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HomeHeader(
              greeting: greetingFor(DateTime.now()),
              onProfileTap: () => context.go('/profile'),
              headerFade: _headerFade,
              headerSlide: _headerSlide,
              greetingFade: _greetingFade,
            ),
            Expanded(child: OfflineStateView(onRetry: _retryOnline)),
          ],
        ),
      );
    }

    return SafeArea(
      bottom: false,
      child: NaraPullRefresh(
        onRefresh: _refresh,
        child: ListView(
          padding: EdgeInsets.only(
            // Bottom bar height (nav + mini player) so the last section stays reachable.
            bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.md,
          ),
          children: [
            _HomeHeader(
              greeting: greetingFor(DateTime.now()),
              onProfileTap: () => context.go('/profile'),
              headerFade: _headerFade,
              headerSlide: _headerSlide,
              greetingFade: _greetingFade,
            ),
            if (isOffline) OfflineNoticeBar(onRetry: _retryOnline),

            if (showSkeleton)
              const _HomeSkeleton()
            else ...[
              FadeTransition(
                opacity: _featuredFade,
                child: ScaleTransition(
                  scale: _featuredScale,
                  child: _FeaturedHero(
                    state: heroState,
                    onRefresh: heroState.isLoading
                        ? null
                        : () => ref
                              .read(heroRecommendationProvider.notifier)
                              .ensure(force: true),
                    onPlay: heroState.track == null
                        ? null
                        : () {
                            if (heroState.queue.isNotEmpty) {
                              player.playCustomQueue(heroState.queue, 0);
                            } else {
                              player.play(heroState.track!);
                            }
                            showNowPlayingSheet(context);
                          },
                  ),
                ),
              ),

              FadeTransition(
                opacity: _recentFade,
                child: SlideTransition(
                  position: _recentSlide,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeader(
                        title: 'Baru Diputar',
                        actionLabel: 'Lihat Semua',
                        onAction: () => context.go('/library'),
                      ),
                      if (recent.isEmpty)
                        Padding(
                          padding: AppSpacing.pageInsets,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.lg,
                            ),
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(color: AppColors.hairline),
                                bottom: BorderSide(color: AppColors.hairline),
                              ),
                            ),
                            child: Text(
                              'Belum ada lagu yang diputar.',
                              style: AppTypography.bodyMedium,
                            ),
                          ),
                        )
                      else
                        _RecentlyPlayedShelf(
                          tracks: recent,
                          activeTrackId: currentTrack?.id,
                          onPlay: (t) {
                            final idx = recent.indexOf(t);
                            player.playCustomQueue(
                              recent,
                              idx < 0 ? 0 : idx,
                            );
                            showNowPlayingSheet(context);
                          },
                        ),
                    ],
                  ),
                ),
              ),

              FadeTransition(
                opacity: _sessionFade,
                child: SlideTransition(
                  position: _sessionSlide,
                  child: _PopularChartSection(
                    isIndonesia: _popularIndonesia,
                    tracks: popularTracks,
                    isLoading: isPopularLoading && popularTracks.isEmpty,
                    activeTrackId: currentTrack?.id,
                    onSelectRegion: (isIndo) =>
                        setState(() => _popularIndonesia = isIndo),
                    onPlayAt: (i) {
                      player.playCustomQueue(popularTracks, i);
                      showNowPlayingSheet(context);
                    },
                    onOpenAll: () {
                      final label = _popularIndonesia ? 'Indonesia' : 'Global';
                      showTrackListSheet(
                        context,
                        eyebrow: 'Tangga Lagu  ·  $label',
                        title: 'Terpopuler',
                        subtitle: '${popularTracks.length} lagu paling banyak didengar',
                        tracks: popularTracks,
                        artworkUrl: popularTracks.isEmpty
                            ? null
                            : popularTracks.first.artworkUrl,
                      );
                    },
                  ),
                ),
              ),

              FadeTransition(
                opacity: _sessionFade,
                child: SlideTransition(
                  position: _sessionSlide,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader(title: 'Dibuat Untukmu'),
                      _MadeForYouShelf(
                        playlists: madeForYou,
                        onOpen: (p) {
                          final mix = madeForYouById[p.id];
                          if (mix != null) {
                            showTrackListSheet(
                              context,
                              eyebrow: 'Dibuat Untukmu',
                              title: mix.title,
                              subtitle: mix.subtitle,
                              tracks: mix.tracks,
                              artworkUrl: mix.artworkUrl,
                            );
                            return;
                          }
                          openPlaylist(p, 0);
                        },
                      ),
                    ],
                  ),
                ),
              ),

              FadeTransition(
                opacity: _moreFade,
                child: SlideTransition(
                  position: _moreSlide,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader(title: 'Sesi Dengar'),
                      Padding(
                        padding: AppSpacing.pageInsets,
                        child: Column(
                          children: [
                            for (var i = 0; i < _sessions.length; i++)
                              _ListeningSessionRow(
                                session: _sessions[i],
                                isActive: _activeSessionId == _sessions[i].id,
                                onTap: () => openListeningSession(_sessions[i]),
                                onQuickPlay: () =>
                                    quickPlaySession(_sessions[i]),
                              ),
                          ],
                        ),
                      ),
                      if (albums.isNotEmpty)
                      SectionHeader(
                        title: 'Rilis Terbaru',
                        actionLabel: 'Selengkapnya',
                        onAction: () => context.go('/discover'),
                      ),
                      _NewReleasesGrid(
                        albums: albums,
                        allTracks: tracks,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Header: logo NARA, avatar profil, dan sapaan.
class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.greeting,
    required this.onProfileTap,
    required this.headerFade,
    required this.headerSlide,
    required this.greetingFade,
  });

  final String greeting;
  final VoidCallback onProfileTap;
  final Animation<double> headerFade;
  final Animation<Offset> headerSlide;
  final Animation<double> greetingFade;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pageMargin,
        AppSpacing.md,
        AppSpacing.pageMargin,
        AppSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FadeTransition(
            opacity: headerFade,
            child: SlideTransition(
              position: headerSlide,
              child: Row(
                children: [
                  Text(
                    'NARA',
                    style: AppTypography.brand.copyWith(
                      fontSize: 16,
                      letterSpacing: 5.5,
                    ),
                  ),
                  const Spacer(),
                  Semantics(
                    button: true,
                    label: 'Buka profil Akbar',
                    child: GestureDetector(
                      onTap: onProfileTap,
                      child: const ArtworkTile(
                        label: 'Akbar',
                        url: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=200&q=80',
                        size: 36,
                        radius: AppRadius.pill,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          FadeTransition(
            opacity: greetingFade,
            child: Text(
              greeting,
              style: AppTypography.displayMedium.copyWith(
                fontSize: 30,
                letterSpacing: -0.9,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Hero: simpel & bersih — artwork besar di atas, lalu PILIHAN NARA,
/// judul + artis di kiri, dan tombol putar bulat di kanan.
class _FeaturedHero extends StatelessWidget {
  const _FeaturedHero({
    required this.state,
    this.onPlay,
    this.onRefresh,
  });

  final HeroRecommendationState state;
  final VoidCallback? onPlay;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final track = state.track;
    final isLoading = state.isLoading && track == null;
    final placeholderColor =
        AppColors.isDark ? const Color(0xFF1F1F1F) : const Color(0xFFE8E6E0);

    return Padding(
      padding: AppSpacing.pageInsets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: onPlay != null,
            label: track != null ? 'Putar ${track.title}' : 'Pilihan NARA',
            child: GestureDetector(
              onTap: onPlay,
              child: isLoading
                  ? AspectRatio(
                      aspectRatio: 1,
                      child: Container(
                        decoration: BoxDecoration(
                          color: placeholderColor,
                          borderRadius:
                              BorderRadius.circular(AppRadius.artwork),
                        ),
                      ),
                    )
                  : ArtworkTile(
                      label: track?.title ?? 'Pilihan NARA',
                      url: track?.artworkUrl,
                    ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text('PILIHAN NARA', style: AppTypography.meta),
          const SizedBox(height: AppSpacing.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: isLoading
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 180,
                            height: 20,
                            decoration: BoxDecoration(
                              color: placeholderColor,
                              borderRadius:
                                  BorderRadius.circular(AppRadius.artwork),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            width: 110,
                            height: 14,
                            decoration: BoxDecoration(
                              color: placeholderColor,
                              borderRadius:
                                  BorderRadius.circular(AppRadius.artwork),
                            ),
                          ),
                        ],
                      )
                    : GestureDetector(
                        onTap: onPlay,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track?.title ?? 'Belum ada rekomendasi',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.headingLarge,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              track?.artist ??
                                  'Putar lagu untuk mempersonalisasi Pilihan NARA',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyMedium,
                            ),
                          ],
                        ),
                      ),
              ),
              const SizedBox(width: AppSpacing.sm),
              if (onRefresh != null)
                IconButton(
                  onPressed: onRefresh,
                  tooltip: 'Ganti pilihan',
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 22,
                    color: AppColors.secondary,
                  ),
                ),
              if (onPlay != null)
                IconButton.filled(
                  onPressed: onPlay,
                  tooltip: 'Putar',
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.ivory,
                    foregroundColor: AppColors.obsidian,
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 28),
                )
              else
                const SizedBox(width: 48, height: 48),
            ],
          ),
        ],
      ),
    );
  }
}

/// Baru Diputar: rak horizontal, hanya artwork, judul, dan artis.
class _RecentlyPlayedShelf extends StatelessWidget {
  const _RecentlyPlayedShelf({
    required this.tracks,
    required this.activeTrackId,
    required this.onPlay,
  });

  final List<Track> tracks;
  final String? activeTrackId;
  final ValueChanged<Track> onPlay;

  @override
  Widget build(BuildContext context) {
    const double tileSize = 132;
    return SizedBox(
      height: tileSize + 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: AppSpacing.pageInsets,
        itemCount: tracks.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
        itemBuilder: (_, i) {
          final t = tracks[i];
          final isPlaying = t.id == activeTrackId;
          return Semantics(
            button: true,
            label: '${t.title}, ${t.artist}',
            child: GestureDetector(
              onTap: () => onPlay(t),
              child: SizedBox(
                width: tileSize,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ArtworkTile(
                      label: t.title,
                      url: t.artworkUrl,
                      size: tileSize,
                      radius: 8,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.headingMedium.copyWith(
                        fontSize: 13.5,
                        fontWeight: isPlaying
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      t.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Sesi Dengar: nama, deskripsi singkat, dan tombol putar kecil di kanan.
class _ListeningSessionRow extends StatelessWidget {
  const _ListeningSessionRow({
    required this.session,
    required this.isActive,
    required this.onTap,
    required this.onQuickPlay,
  });

  final _Session session;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onQuickPlay;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isActive,
      label: 'Sesi Dengar ${session.title}',
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.title,
                      style: AppTypography.headingMedium.copyWith(
                        fontSize: 16,
                        fontWeight: isActive
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Semantics(
                button: true,
                label: 'Putar sesi ${session.title}',
                child: InkWell(
                  onTap: onQuickPlay,
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.subtleSurface,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      size: 20,
                      color: AppColors.ivory,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dibuat Untukmu: artwork foto bersih, tanpa overlay. Judul, satu baris
/// deskripsi, dan jumlah lagu ada di bawah gambar.
class _MadeForYouShelf extends StatelessWidget {
  const _MadeForYouShelf({required this.playlists, required this.onOpen});

  final List<Playlist> playlists;
  final ValueChanged<Playlist> onOpen;

  @override
  Widget build(BuildContext context) {
    if (playlists.isEmpty) return const SizedBox.shrink();
    const double tileSize = 156;
    return SizedBox(
      height: tileSize + 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: AppSpacing.pageInsets,
        itemCount: playlists.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
        itemBuilder: (_, i) {
          final p = playlists[i];
          final subtitleHasCount = p.subtitle.contains('lagu');
          return Semantics(
            button: true,
            label: 'Daftar putar ${p.title}',
            child: GestureDetector(
              onTap: () => onOpen(p),
              child: SizedBox(
                width: tileSize,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ArtworkTile(
                      label: p.title,
                      url: p.artworkUrl,
                      size: tileSize,
                      radius: 8,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      p.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.headingMedium.copyWith(
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      p.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium.copyWith(fontSize: 12.5),
                    ),
                    if (!subtitleHasCount) ...[
                      const SizedBox(height: 2),
                      Text(
                        '${p.trackIds.length} lagu',
                        style: AppTypography.bodyMedium.copyWith(fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Rilis Terbaru: 2 album sorotan di atas + daftar katalog album di bawahnya.
class _NewReleasesGrid extends StatelessWidget {
  const _NewReleasesGrid({required this.albums, required this.allTracks});

  final List<Album> albums;
  final List<Track> allTracks;

  void _openAlbum(BuildContext context, Album a) {
    openAlbumTrackListSheet(context, a, allTracks: allTracks);
  }

  @override
  Widget build(BuildContext context) {
    if (albums.isEmpty) return const SizedBox.shrink();
    final showcase = albums.take(2).toList();
    final catalog = albums.skip(2).take(4).toList();

    return Padding(
      padding: AppSpacing.pageInsets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < showcase.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Album ${showcase[i].title}, ${showcase[i].artist}',
                    child: GestureDetector(
                      onTap: () => _openAlbum(context, showcase[i]),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AspectRatio(
                            aspectRatio: 1,
                            child: ArtworkTile(
                              label: showcase[i].title,
                              url: showcase[i].artworkUrl,
                              radius: 8,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            showcase[i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.headingMedium.copyWith(
                              fontSize: 14.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            showcase[i].artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodyMedium.copyWith(
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (catalog.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Divider(height: 1, color: AppColors.hairline),
            for (var i = 0; i < catalog.length; i++)
              InkWell(
                onTap: () => _openAlbum(context, catalog[i]),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: AppColors.hairline),
                    ),
                  ),
                  child: Row(
                    children: [
                      ArtworkTile(
                        label: catalog[i].title,
                        url: catalog[i].artworkUrl,
                        size: 56,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              catalog[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.headingMedium.copyWith(
                                fontSize: 14.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              catalog[i].artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyMedium.copyWith(
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (catalog[i].year > 0) ...[
                        Text('${catalog[i].year}', style: AppTypography.meta),
                        const SizedBox(width: AppSpacing.sm),
                      ],
                      Icon(
                        Icons.arrow_outward_rounded,
                        size: 16,
                        color: AppColors.muted,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Editorial skeleton loading placeholder shown while fetching live catalog
/// from the backend so dummy data never flashes on startup.
class _HomeSkeleton extends StatefulWidget {
  const _HomeSkeleton();

  @override
  State<_HomeSkeleton> createState() => _HomeSkeletonState();
}

class _HomeSkeletonState extends State<_HomeSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Widget _box(
    double width,
    double height, {
    double radius = AppRadius.artwork,
  }) {
    final baseColor = AppColors.isDark
        ? const Color(0xFF1F1F1F)
        : const Color(0xFFE8E6E0);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: baseColor,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(
        begin: 0.45,
        end: 1.0,
      ).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: AppSpacing.pageInsets,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: _box(double.infinity, double.infinity),
                ),
                const SizedBox(height: AppSpacing.md),
                _box(96, 10),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _box(190, 20),
                          const SizedBox(height: 6),
                          _box(130, 12),
                        ],
                      ),
                    ),
                    _box(48, 48, radius: AppRadius.pill),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pageMargin,
              AppSpacing.xl,
              AppSpacing.pageMargin,
              AppSpacing.md,
            ),
            child: _box(140, 20),
          ),
          SizedBox(
            height: 184,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: AppSpacing.pageInsets,
              itemCount: 4,
              separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
              itemBuilder: (_, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _box(132, 132),
                  const SizedBox(height: 10),
                  _box(104, 13),
                  const SizedBox(height: 4),
                  _box(72, 11),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pageMargin,
              AppSpacing.lg,
              AppSpacing.pageMargin,
              AppSpacing.md,
            ),
            child: _box(120, 20),
          ),
          Padding(
            padding: AppSpacing.pageInsets,
            child: Column(
              children: [
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _box(150, 16),
                              const SizedBox(height: 6),
                              _box(190, 11),
                            ],
                          ),
                        ),
                        _box(42, 11),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Terpopuler: tangga lagu ala JOOX dengan filter Indonesia | Global dan peringkat 01–05.
class _PopularChartSection extends StatelessWidget {
  const _PopularChartSection({
    required this.isIndonesia,
    required this.tracks,
    required this.isLoading,
    required this.activeTrackId,
    required this.onSelectRegion,
    required this.onPlayAt,
    required this.onOpenAll,
  });

  final bool isIndonesia;
  final List<Track> tracks;
  final bool isLoading;
  final String? activeTrackId;
  final ValueChanged<bool> onSelectRegion;
  final ValueChanged<int> onPlayAt;
  final VoidCallback onOpenAll;

  @override
  Widget build(BuildContext context) {
    final topFive = tracks.take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Terpopuler',
          actionLabel: 'Lihat Semua',
          onAction: onOpenAll,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.pageMargin,
            0,
            AppSpacing.pageMargin,
            AppSpacing.md,
          ),
          child: Row(
            children: [
              _RegionPill(
                label: 'Indonesia',
                selected: isIndonesia,
                onTap: () => onSelectRegion(true),
              ),
              const SizedBox(width: AppSpacing.sm),
              _RegionPill(
                label: 'Global',
                selected: !isIndonesia,
                onTap: () => onSelectRegion(false),
              ),
            ],
          ),
        ),
        if (isLoading)
          const LoadingBlocks(rows: 5)
        else
          Padding(
            padding: AppSpacing.pageInsets,
            child: Column(
              children: [
                for (var i = 0; i < topFive.length; i++)
                  _PopularRankRow(
                    rank: i + 1,
                    track: topFive[i],
                    isActive: activeTrackId == topFive[i].id,
                    showDivider: i != topFive.length - 1,
                    onTap: () => onPlayAt(i),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _RegionPill extends StatelessWidget {
  const _RegionPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppMotion.micro,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.ivory : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(
            color: selected ? AppColors.ivory : AppColors.hairline,
          ),
        ),
        child: Text(
          label,
          style: AppTypography.metaStrong.copyWith(
            color: selected ? AppColors.obsidian : AppColors.secondary,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }
}

class _PopularRankRow extends StatelessWidget {
  const _PopularRankRow({
    required this.rank,
    required this.track,
    required this.isActive,
    required this.showDivider,
    required this.onTap,
  });

  final int rank;
  final Track track;
  final bool isActive;
  final bool showDivider;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: showDivider
              ? Border(bottom: BorderSide(color: AppColors.hairline))
              : null,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(
                rank.toString().padLeft(2, '0'),
                style: AppTypography.metaStrong.copyWith(
                  color: isActive ? AppColors.ivory : AppColors.muted,
                ),
              ),
            ),
            ArtworkTile(
              label: track.title,
              url: track.artworkUrl,
              size: 46,
              radius: 6,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.headingMedium.copyWith(
                      fontSize: 14.5,
                      color: AppColors.ivory,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodyMedium.copyWith(fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Icon(
              isActive ? Icons.equalizer_rounded : Icons.play_arrow_rounded,
              size: 20,
              color: isActive ? AppColors.ivory : AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}
