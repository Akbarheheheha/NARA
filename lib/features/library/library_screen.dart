import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../data/api/nara_api_client.dart';
import '../../data/models/models.dart';
import '../../shared/widgets/artwork_tile.dart';
import '../../shared/widgets/state_views.dart';
import '../../shared/widgets/track_list_sheet.dart';
import '../../shared/widgets/track_row.dart';
import '../player/now_playing_screen.dart';

enum LibraryTab {
  local('Lokal'),
  playlists('Daftar Putar'),
  albums('Album'),
  artists('Artis'),
  downloads('Unduhan'),
  favorites('Favorit');

  const LibraryTab(this.label);
  final String label;
}

/// Library: streaming and local music live in one collection.
/// A text tab bar filters it; track rows show their source.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  LibraryTab _tab = LibraryTab.local;
  bool _isScanning = false;

  @override
  void initState() {
    super.initState();
    // Auto-scan device music on first entry (like BeeMusic)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runAutoScan(silent: true);
      if (mounted) ref.read(chartArtistsProvider.notifier).load();
    });
  }

  Future<void> _runAutoScan({bool silent = false}) async {
    if (_isScanning || !mounted) return;
    setState(() => _isScanning = true);
    final addedCount =
        await ref.read(importedTracksProvider.notifier).scanDeviceMusic();
    if (!mounted) return;
    setState(() => _isScanning = false);

    if (!silent) {
      final totalLocal = ref.read(importedTracksProvider).length;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              addedCount > 0
                  ? 'Ditemukan $addedCount lagu baru ($totalLocal lagu lokal di perangkat).'
                  : 'Pemindaian selesai ($totalLocal lagu lokal ditemukan).',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
    }
  }

  List<Track> _filtered(List<Track> tracks, List<Track> favoriteTracks) {
    switch (_tab) {
      case LibraryTab.local:
        // Semua Musik = hanya file lokal asli (hasil pindai + import manual),
        // langsung dari importedTracksProvider: tanpa streaming, tanpa mock.
        final favs = ref.watch(favoritesProvider);
        return [
          for (final t in ref.watch(importedTracksProvider))
            t.copyWith(isFavorite: favs.contains(t.id)),
        ];
      case LibraryTab.downloads:
        return ref.watch(downloadedTracksProvider);
      case LibraryTab.favorites:
        return favoriteTracks;
      default:
        return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(themeModeProvider);
    final tracks = ref.watch(tracksProvider);
    final favoriteTracks = ref.watch(favoriteTracksProvider);
    final current = ref.watch(playerProvider).current;
    final player = ref.read(playerProvider.notifier);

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
              AppSpacing.md,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text('Koleksi', style: AppTypography.displayMedium),
                ),
                OutlinedButton.icon(
                  onPressed: _isScanning ? null : () => _runAutoScan(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.ivory,
                    side: BorderSide(color: AppColors.muted),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: 8,
                    ),
                  ),
                  icon: Icon(
                    _isScanning ? Icons.sync : Icons.radar,
                    size: 16,
                  ),
                  label: Text(
                    _isScanning ? 'MEMINDAI...' : 'PINDAI MUSIK',
                    style:
                        AppTypography.metaStrong.copyWith(color: AppColors.ivory),
                  ),
                ),
              ],
            ),
          ),
          _TabBar(
            selected: _tab,
            onSelect: (t) => setState(() => _tab = t),
          ),
          const Divider(),
          Expanded(child: _body(tracks, favoriteTracks, current, player)),
        ],
      ),
    );
  }

  Widget _body(
    List<Track> tracks,
    List<Track> favoriteTracks,
    Track? current,
    PlayerNotifier player,
  ) {
    switch (_tab) {
      case LibraryTab.playlists:
        return _playlists(tracks, player);
      case LibraryTab.albums:
        return _albums(tracks, player);
      case LibraryTab.artists:
        return _artists(tracks);
      default:
        return _trackList(_filtered(tracks, favoriteTracks), current, player);
    }
  }

  Widget _trackList(
    List<Track> list,
    Track? current,
    PlayerNotifier player,
  ) {
    if (list.isEmpty) {
      return EmptyStateView(
        title: switch (_tab) {
          LibraryTab.local => 'Belum ada musik lokal',
          LibraryTab.downloads => 'Belum ada unduhan',
          LibraryTab.favorites => 'Belum ada favorit',
          _ => 'Belum ada musik',
        },
        message: switch (_tab) {
          LibraryTab.local =>
            'Musik di perangkatmu akan muncul di sini setelah dipindai.',
          LibraryTab.downloads =>
            'Lagu yang kamu unduh tersedia untuk didengar tanpa internet.',
          LibraryTab.favorites => 'Ketuk ikon hati pada lagu untuk menyimpannya.',
          _ => 'Ketuk PINDAI MUSIK atau pilih file untuk menambahkan lagu.',
        },
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(
        // Bottom bar height (nav + mini player) so the last row stays reachable.
        bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.md,
      ),
      itemCount: list.length,
      itemBuilder: (_, i) => TrackRow(
        track: list[i],
        isActive: current?.id == list[i].id,
        showDivider: i != list.length - 1,
        onTap: () {
          player.playCustomQueue(list, i);
          showNowPlayingSheet(context);
        },
        onLongPress: _tab == LibraryTab.downloads
            ? () => _showDownloadOptions(list[i])
            : null,
        onFavorite: () => ref
            .read(favoritesProvider.notifier)
            .toggle(list[i].id, track: list[i]),
      ),
    );
  }

  Future<void> _showDownloadOptions(Track track) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppColors.elevated,
      shape: const RoundedRectangleBorder(),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.pageMargin,
                  vertical: AppSpacing.xs,
                ),
                child: Text(
                  '${track.title}  ·  ${track.artist}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.meta,
                ),
              ),
              ListTile(
                leading: Icon(Icons.delete_outline_rounded, color: AppColors.ivory),
                title: Text('Hapus unduhan', style: AppTypography.bodyLarge),
                subtitle: Text(
                  'Hapus file offline lagu ini dari perangkat',
                  style: AppTypography.bodyMedium,
                ),
                onTap: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(downloadsProvider.notifier).remove(track.id);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('Unduhan "${track.title}" dihapus.')),
      );
    }
  }

  Widget _playlists(List<Track> tracks, PlayerNotifier player) {
    final playlists = ref.watch(userPlaylistsProvider);
    final recent = ref.watch(recentlyPlayedProvider);
    if (playlists.isEmpty) {
      return const EmptyStateView(
        title: 'Belum ada playlist',
        message:
            'Buat playlist dari menu Playlist di pemutar, lalu akan muncul di sini.',
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(
        // Bottom bar height (nav + mini player) so the last row stays reachable.
        bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.md,
      ),
      itemCount: playlists.length,
      itemBuilder: (_, i) {
        final p = playlists[i];
        final pTracks = resolvePlaylistTracks(p, tracks, recent);
        final subtitle = p.subtitle.contains('lagu')
            ? p.subtitle
            : '${pTracks.length} lagu  ·  ${p.subtitle}';
        return _SimpleRow(
          label: p.title,
          title: p.title,
          subtitle: subtitle,
          url: p.artworkUrl,
          showDivider: i != playlists.length - 1,
          onTap: () => showTrackListSheet(
            context,
            eyebrow: 'Playlist',
            title: p.title,
            subtitle: subtitle,
            tracks: pTracks,
            artworkUrl: p.artworkUrl,
            playlistId: p.id,
          ),
        );
      },
    );
  }

  Widget _albums(List<Track> tracks, PlayerNotifier player) {
    final albums = ref.watch(savedAlbumsProvider);
    if (albums.isEmpty) {
      return const EmptyStateView(
        title: 'Belum ada album tersimpan',
        message:
            'Buka album dari Beranda atau Jelajah, lalu ketuk SIMPAN agar muncul di sini.',
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(
        // Bottom bar height (nav + mini player) so the last row stays reachable.
        bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.md,
      ),
      itemCount: albums.length,
      itemBuilder: (_, i) {
        final a = albums[i];
        final match = tracks.where((t) => t.album == a.title).toList();
        return _SimpleRow(
          label: a.title,
          title: a.title,
          subtitle: '${a.artist}  ·  ${a.year}',
          url: a.artworkUrl,
          showDivider: i != albums.length - 1,
          onTap: () => showTrackListSheet(
            context,
            eyebrow: 'Album',
            title: a.title,
            subtitle: '${a.artist}  ·  ${a.year}',
            tracks: match,
            artworkUrl: a.artworkUrl,
            saveAlbum: a,
            loadTracks: match.isEmpty
                ? () => NaraApiClient.fetchAlbumTracks(a, localFallback: tracks)
                : null,
          ),
        );
      },
    );
  }

  Widget _artists(List<Track> tracks) {
    final artists = ref.watch(followedArtistsProvider);
    if (artists.isEmpty) {
      return const EmptyStateView(
        title: 'Belum ada artis yang diikuti',
        message:
            'Buka artis dari Jelajah atau Beranda, lalu ketuk IKUTI agar muncul di sini.',
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(
        // Bottom bar height (nav + mini player) so the last row stays reachable.
        bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.md,
      ),
      itemCount: artists.length,
      itemBuilder: (_, i) {
        final a = artists[i];
        return _SimpleRow(
          label: a.name,
          title: a.name,
          subtitle: a.genre,
          url: a.imageUrl,
          round: true,
          showDivider: i != artists.length - 1,
          onTap: () => openArtistTrackListSheet(
            context,
            a,
            allTracks: tracks,
          ),
        );
      },
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.selected, required this.onSelect});

  final LibraryTab selected;
  final ValueChanged<LibraryTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: AppSpacing.pageInsets,
        itemCount: LibraryTab.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.lg),
        itemBuilder: (_, i) {
          final tab = LibraryTab.values[i];
          final isSelected = tab == selected;
          return Semantics(
            button: true,
            selected: isSelected,
            label: tab.label,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelect(tab),
              child: Center(
                child: AnimatedDefaultTextStyle(
                  duration: AppMotion.micro,
                  style: AppTypography.headingMedium.copyWith(
                    fontSize: 15,
                    color: isSelected ? AppColors.ivory : AppColors.muted,
                  ),
                  child: Text(tab.label),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SimpleRow extends StatelessWidget {
  const _SimpleRow({
    required this.label,
    required this.title,
    required this.subtitle,
    required this.showDivider,
    required this.onTap,
    this.url,
    this.round = false,
  });

  final String label;
  final String title;
  final String subtitle;
  final String? url;
  final bool round;
  final bool showDivider;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: '$title, $subtitle',
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.pageMargin,
            vertical: AppSpacing.md - 4,
          ),
          decoration: BoxDecoration(
            border: showDivider
                ? Border(bottom: BorderSide(color: AppColors.hairline))
                : null,
          ),
          child: Row(
            children: [
              ArtworkTile(
                label: label,
                url: url,
                size: 48,
                radius: round ? AppRadius.pill : AppRadius.artwork,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.headingMedium.copyWith(fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
