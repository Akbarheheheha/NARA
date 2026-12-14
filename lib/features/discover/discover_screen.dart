import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../data/api/nara_api_client.dart';
import '../../data/mock/mock_data.dart';
import '../../data/models/models.dart';
import '../../shared/widgets/artwork_tile.dart';
import '../../shared/widgets/offline_state_view.dart';
import '../../shared/widgets/section_header.dart';
import '../../shared/widgets/state_views.dart';
import '../../shared/widgets/track_list_sheet.dart';
import '../../shared/widgets/track_row.dart';
import '../player/now_playing_screen.dart';
import 'widgets/recognize_song_sheet.dart';

/// Discover: search first, then editorial sections.
/// Genres are a typographic list, not a grid of cards.
class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';
  Timer? _debounce;
  List<Track> _remoteResults = const [];
  List<Artist> _remoteArtists = const [];
  List<Album> _remoteAlbums = const [];
  bool _isSearchingRemote = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(newReleasesProvider.notifier).load();
      ref.read(chartArtistsProvider.notifier).load();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    setState(() {
      _query = value;
      if (value.trim().isEmpty) {
        _remoteResults = const [];
        _remoteArtists = const [];
        _remoteAlbums = const [];
        _isSearchingRemote = false;
      }
    });

    _debounce?.cancel();
    final q = value.trim();
    if (q.length < 2) return;

    setState(() => _isSearchingRemote = true);
    _debounce = Timer(const Duration(milliseconds: 380), () async {
      // Lagu, artis, dan album dicari bersamaan agar tidak saling menunggu.
      final tracksFuture = NaraApiClient.searchTracks(q);
      final artistsFuture = NaraApiClient.searchArtists(q);
      final albumsFuture = NaraApiClient.searchAlbums(q);
      final fetched = await tracksFuture;
      final artists = await artistsFuture;
      final albums = await albumsFuture;
      if (!mounted || _query.trim() != q) return;
      setState(() {
        _remoteResults = fetched;
        _remoteArtists = artists;
        _remoteAlbums = albums;
        _isSearchingRemote = false;
      });
    });
  }

  /// Tombol "Coba kembali": periksa koneksi, lalu muat ulang data asli.
  Future<void> _retryOnline() async {
    final offline = await ref.read(offlineProvider.notifier).recheck();
    if (offline || !mounted) return;
    await Future.wait<void>([
      ref.read(newReleasesProvider.notifier).load(force: true),
      ref.read(chartArtistsProvider.notifier).load(force: true),
    ]);
  }

  void _setQuery(String value) {
    _controller.text = value;
    _controller.selection = TextSelection.collapsed(offset: value.length);
    _onQueryChanged(value);
  }

  Future<void> _openArtist(Artist artist) {
    FocusManager.instance.primaryFocus?.unfocus();
    return openArtistTrackListSheet(
      context,
      artist,
      allTracks: ref.read(tracksProvider),
    );
  }

  List<Track> _results(List<Track> tracks) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final genreByArtist = {
      for (final a in ref.read(artistsProvider)) a.name: a.genre.toLowerCase(),
    };
    final localMatches = tracks.where((t) {
      return t.title.toLowerCase().contains(q) ||
          t.artist.toLowerCase().contains(q) ||
          t.album.toLowerCase().contains(q) ||
          genreByArtist[t.artist] == q;
    }).toList();

    if (_remoteResults.isEmpty) return localMatches;
    final seenIds = {for (final t in localMatches) t.id};
    return [
      ...localMatches,
      for (final r in _remoteResults)
        if (!seenIds.contains(r.id)) r,
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(themeModeProvider);
    final tracks = ref.watch(tracksProvider);
    final albums = ref.watch(albumsProvider);
    final artists = ref.watch(artistsProvider);
    final favs = ref.watch(favoritesProvider);
    final player = ref.read(playerProvider.notifier);
    final current = ref.watch(playerProvider).current;
    final searching = _query.trim().isNotEmpty;
    final results = _results(tracks);
    final history = ref.watch(searchHistoryProvider);
    final isOffline = ref.watch(offlineProvider);
    final showOffline = isOffline && albums.isEmpty && artists.isEmpty;

    if (showOffline && !searching) {
      // Offline: satu halaman penuh, bukan satu section.
      return SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageMargin,
                AppSpacing.md,
                AppSpacing.pageMargin,
                0,
              ),
              child: Text('Jelajah', style: AppTypography.displayMedium),
            ),
            Expanded(child: OfflineStateView(onRetry: _retryOnline)),
          ],
        ),
      );
    }

    return SafeArea(
      bottom: false,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(
          // Bottom bar height (nav + mini player) so the last row stays reachable.
          bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.md,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pageMargin,
              AppSpacing.md,
              AppSpacing.pageMargin,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Jelajah', style: AppTypography.displayMedium),
                if (isOffline) ...[
                  const SizedBox(height: AppSpacing.sm),
                  OfflineNoticeBar(onRetry: _retryOnline),
                ],
                const SizedBox(height: AppSpacing.lg),
                Semantics(
                  textField: true,
                  label: 'Cari musik',
                  child: TextField(
                    controller: _controller,
                    onChanged: _onQueryChanged,
                    onSubmitted: (v) {
                      ref.read(searchHistoryProvider.notifier).add(v);
                      FocusManager.instance.primaryFocus?.unfocus();
                    },
                    onTapOutside: (_) =>
                        FocusManager.instance.primaryFocus?.unfocus(),
                    style: AppTypography.bodyLarge,
                    cursorColor: AppColors.ivory,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Lagu, artis, album, atau genre',
                      prefixIcon: Icon(
                        Icons.search,
                        size: 20,
                        color: AppColors.muted,
                      ),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (searching)
                            IconButton(
                              tooltip: 'Hapus pencarian',
                              onPressed: () => _setQuery(''),
                              icon: Icon(
                                Icons.close,
                                size: 18,
                                color: AppColors.secondary,
                              ),
                            ),
                          IconButton(
                            tooltip: 'Kenali lagu dari suara',
                            onPressed: () {
                              FocusManager.instance.primaryFocus?.unfocus();
                              showRecognizeSongSheet(
                                context,
                                onFallbackSearch: _setQuery,
                              );
                            },
                            icon: Icon(
                              Icons.graphic_eq_rounded,
                              size: 20,
                              color: AppColors.ivory,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (searching) ...[
            if (_remoteArtists.isNotEmpty)
              _ArtistResultsShelf(
                artists: _remoteArtists.take(5).toList(),
                onTap: _openArtist,
              ),
            if (_remoteAlbums.isNotEmpty)
              _AlbumResultsShelf(
                albums: _remoteAlbums.take(6).toList(),
                onTap: (a) {
                  FocusManager.instance.primaryFocus?.unfocus();
                  openAlbumTrackListSheet(
                    context,
                    a,
                    allTracks: ref.read(tracksProvider),
                  );
                },
              ),
            SectionHeader(
              eyebrow: _isSearchingRemote ? 'Mencari di server...' : null,
              title: '${results.length} lagu ditemukan',
            ),
            if (results.isEmpty && _isSearchingRemote)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: LoadingBlocks(rows: 4),
              )
            else if (results.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: EmptyStateView(
                  title: 'Tidak ada hasil',
                  message: 'Coba kata kunci lain, atau pilih genre di bawah.',
                  actionLabel: 'Hapus pencarian',
                  onAction: () => _setQuery(''),
                ),
              )
            else
              for (var i = 0; i < results.length; i++)
                TrackRow(
                  track: results[i].copyWith(
                    isFavorite: favs.contains(results[i].id),
                  ),
                  isActive: current?.id == results[i].id,
                  showDivider: i != results.length - 1,
                  onTap: () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    ref.read(searchHistoryProvider.notifier).add(_query);
                    player.playCustomQueue(results, i);
                    showNowPlayingSheet(context);
                  },
                  onFavorite: () => ref
                      .read(favoritesProvider.notifier)
                      .toggle(results[i].id, track: results[i]),
                ),
          ] else ...[
            if (history.isNotEmpty)
              _SearchHistorySection(
                history: history,
                onSelect: (q) {
                  ref.read(searchHistoryProvider.notifier).add(q);
                  _setQuery(q);
                },
                onRemove: ref.read(searchHistoryProvider.notifier).remove,
                onClear: ref.read(searchHistoryProvider.notifier).clear,
              ),
            const SectionHeader(title: 'Genre'),
            for (var i = 0; i < MockData.genres.length; i++)
              _GenreRow(
                genre: MockData.genres[i],
                index: i + 1,
                onTap: () => _setQuery(MockData.genres[i].name),
              ),
            if (albums.isNotEmpty) ...[
            const SectionHeader(title: 'Rilis Terbaru'),
            SizedBox(
              height: 140 + 64,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: AppSpacing.pageInsets,
                itemCount: albums.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppSpacing.md),
                itemBuilder: (_, i) {
                  final a = albums[i];
                  final albumSub =
                      a.year > 0 ? '${a.artist}  ·  ${a.year}' : a.artist;
                  return Semantics(
                    button: true,
                    label: '${a.title}, ${a.artist}',
                    child: GestureDetector(
                      onTap: () => openAlbumTrackListSheet(
                        context,
                        a,
                        allTracks: tracks,
                      ),
                      child: SizedBox(
                        width: 140,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ArtworkTile(
                              label: a.title,
                              url: a.artworkUrl,
                              size: 140,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              a.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.headingMedium
                                  .copyWith(fontSize: 14),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              albumSub,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyMedium
                                  .copyWith(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            ],
            if (artists.isNotEmpty) ...[
            const SectionHeader(title: 'Artis Pilihan'),
            SizedBox(
              height: 96 + 52,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: AppSpacing.pageInsets,
                itemCount: artists.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppSpacing.md),
                itemBuilder: (_, i) {
                  final a = artists[i];
                  return Semantics(
                    button: true,
                    label: '${a.name}, ${a.genre}',
                    child: GestureDetector(
                      onTap: () => _setQuery(a.name),
                      child: SizedBox(
                        width: 96,
                        child: Column(
                          children: [
                            ArtworkTile(
                              label: a.name,
                              url: a.imageUrl,
                              size: 96,
                              radius: AppRadius.pill,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              a.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: AppTypography.headingMedium
                                  .copyWith(fontSize: 13),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              a.genre.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.meta,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Artis yang cocok dengan kata kunci, ditampilkan di atas hasil lagu.
class _ArtistResultsShelf extends StatelessWidget {
  const _ArtistResultsShelf({required this.artists, required this.onTap});

  final List<Artist> artists;
  final ValueChanged<Artist> onTap;

  @override
  Widget build(BuildContext context) {
    const double size = 80;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Artis'),
        SizedBox(
          height: size + 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: AppSpacing.pageInsets,
            itemCount: artists.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
            itemBuilder: (_, i) {
              final a = artists[i];
              return Semantics(
                button: true,
                label: 'Artis ${a.name}',
                child: GestureDetector(
                  onTap: () => onTap(a),
                  child: SizedBox(
                    width: size,
                    child: Column(
                      children: [
                        ArtworkTile(
                          label: a.name,
                          url: a.imageUrl,
                          size: size,
                          radius: AppRadius.pill,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          a.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: AppTypography.headingMedium
                              .copyWith(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Album yang cocok dengan kata kunci, ditampilkan di atas hasil lagu.
class _AlbumResultsShelf extends StatelessWidget {
  const _AlbumResultsShelf({required this.albums, required this.onTap});

  final List<Album> albums;
  final ValueChanged<Album> onTap;

  @override
  Widget build(BuildContext context) {
    const double size = 112;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Album'),
        SizedBox(
          height: size + 54,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: AppSpacing.pageInsets,
            itemCount: albums.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
            itemBuilder: (_, i) {
              final a = albums[i];
              return Semantics(
                button: true,
                label: 'Album ${a.title}, ${a.artist}',
                child: GestureDetector(
                  onTap: () => onTap(a),
                  child: SizedBox(
                    width: size,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ArtworkTile(
                          label: a.title,
                          url: a.artworkUrl,
                          size: size,
                          radius: 8,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          a.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.headingMedium
                              .copyWith(fontSize: 13),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          a.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodyMedium.copyWith(fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Riwayat pencarian: 5 item per halaman dengan tombol sebelumnya/berikutnya.
class _SearchHistorySection extends StatelessWidget {
  const _SearchHistorySection({
    required this.history,
    required this.onSelect,
    required this.onRemove,
    required this.onClear,
  });

  static const int maxItems = 5;

  final List<String> history;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final shown = history.take(maxItems).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Riwayat',
          actionLabel: 'Hapus Semua',
          onAction: onClear,
        ),
        for (final q in shown)
          Semantics(
            button: true,
            label: 'Cari lagi $q',
            child: InkWell(
              onTap: () => onSelect(q),
              child: Padding(
                padding: const EdgeInsets.only(
                  left: AppSpacing.pageMargin,
                  right: AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    Icon(Icons.history, size: 18, color: AppColors.muted),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Text(
                        q,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Hapus dari riwayat',
                      onPressed: () => onRemove(q),
                      icon: Icon(
                        Icons.close,
                        size: 16,
                        color: AppColors.secondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _GenreRow extends StatelessWidget {
  const _GenreRow({
    required this.genre,
    required this.index,
    required this.onTap,
  });

  final Genre genre;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Genre ${genre.name}',
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.pageMargin,
            vertical: AppSpacing.md,
          ),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.hairline)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 36,
                child: Text(
                  index.toString().padLeft(2, '0'),
                  style: AppTypography.meta,
                ),
              ),
              Expanded(
                child: Text(
                  genre.name,
                  style: AppTypography.displayMedium.copyWith(fontSize: 26),
                ),
              ),
              Icon(
                Icons.arrow_forward,
                size: 16,
                color: AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

