import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../data/api/nara_api_client.dart';
import '../../data/models/models.dart';
import '../../features/player/now_playing_screen.dart';
import 'artwork_tile.dart';
import 'state_views.dart';
import 'track_row.dart';

/// Opens a bottom sheet showing the tracks inside a Playlist, Album, Artist, Mood, or Collection.
Future<void> showTrackListSheet(
  BuildContext context, {
  required String eyebrow,
  required String title,
  required String subtitle,
  required List<Track> tracks,
  String? artworkUrl,
  String? playlistId,
  Future<List<Track>> Function()? loadTracks,
  Artist? followArtist,
  Album? saveAlbum,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.elevated,
    shape: const RoundedRectangleBorder(),
    builder: (_) => _TrackListSheet(
      eyebrow: eyebrow,
      title: title,
      subtitle: subtitle,
      tracks: tracks,
      artworkUrl: artworkUrl,
      playlistId: playlistId,
      loadTracks: loadTracks,
      followArtist: followArtist,
      saveAlbum: saveAlbum,
    ),
  );
}

/// Opens [showTrackListSheet] for an [Album], using any matching tracks in
/// [allTracks] immediately or fetching playable tracks from the API on demand.
Future<void> openAlbumTrackListSheet(
  BuildContext context,
  Album album, {
  List<Track> allTracks = const [],
}) {
  final target = album.title.trim().toLowerCase();
  final localMatch = [
    for (final t in allTracks)
      if (t.album.trim().toLowerCase() == target) t,
  ];
  final subtitle =
      album.year > 0 ? '${album.artist}  ·  ${album.year}' : album.artist;

  return showTrackListSheet(
    context,
    eyebrow: 'Album',
    title: album.title,
    subtitle: subtitle,
    tracks: localMatch,
    artworkUrl: album.artworkUrl,
    saveAlbum: album,
    loadTracks: localMatch.isEmpty
        ? () => NaraApiClient.fetchAlbumTracks(album, localFallback: allTracks)
        : null,
  );
}

/// Opens [showTrackListSheet] for an [Artist], using any matching tracks in
/// [allTracks] immediately or fetching playable tracks from the API on demand.
Future<void> openArtistTrackListSheet(
  BuildContext context,
  Artist artist, {
  List<Track> allTracks = const [],
}) {
  final target = artist.name.trim().toLowerCase();
  final localMatch = [
    for (final t in allTracks)
      if (t.artist.trim().toLowerCase().contains(target)) t,
  ];

  return showTrackListSheet(
    context,
    eyebrow: 'Artis',
    title: artist.name,
    subtitle: localMatch.isNotEmpty
        ? '${artist.genre}  ·  ${localMatch.length} lagu'
        : artist.genre,
    tracks: localMatch,
    artworkUrl: artist.imageUrl,
    followArtist: artist,
    loadTracks: localMatch.isEmpty
        ? () => NaraApiClient.fetchArtistTracks(artist, localFallback: allTracks)
        : null,
  );
}

class _TrackListSheet extends ConsumerStatefulWidget {
  const _TrackListSheet({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.tracks,
    this.artworkUrl,
    this.playlistId,
    this.loadTracks,
    this.followArtist,
    this.saveAlbum,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final List<Track> tracks;
  final String? artworkUrl;
  final String? playlistId;
  final Future<List<Track>> Function()? loadTracks;

  /// Kalau diisi, header menampilkan tombol Ikuti / Mengikuti untuk artis ini.
  final Artist? followArtist;

  /// Kalau diisi, header menampilkan tombol Simpan / Tersimpan untuk album ini.
  final Album? saveAlbum;

  @override
  ConsumerState<_TrackListSheet> createState() => _TrackListSheetState();
}

class _TrackListSheetState extends ConsumerState<_TrackListSheet>
    with SingleTickerProviderStateMixin {
  static const String _hintKey = 'nara_playlist_swipe_hint_seen';

  bool _showHint = false;
  bool _isLoadingRemote = false;
  List<Track>? _remoteTracks;
  late final AnimationController _nudgeController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  late final Animation<Offset> _nudgeOffset = TweenSequence<Offset>([
    TweenSequenceItem(
      tween: Tween<Offset>(
        begin: Offset.zero,
        end: const Offset(-0.06, 0),
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 45,
    ),
    TweenSequenceItem(
      tween: Tween<Offset>(
        begin: const Offset(-0.06, 0),
        end: Offset.zero,
      ).chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: 55,
    ),
  ]).animate(_nudgeController);

  @override
  void initState() {
    super.initState();
    if (widget.playlistId != null && widget.tracks.isNotEmpty) {
      final prefs = ref.read(sharedPrefsProvider);
      final seen = prefs == null ? true : (prefs.getBool(_hintKey) ?? false);
      if (!seen) {
        _showHint = true;
        prefs.setBool(_hintKey, true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _nudgeController.forward();
        });
      }
    }
    if (widget.loadTracks != null && widget.tracks.isEmpty) {
      _isLoadingRemote = true;
      widget.loadTracks!().then((loaded) {
        if (!mounted) return;
        setState(() {
          _remoteTracks = loaded;
          _isLoadingRemote = false;
        });
      }).catchError((_) {
        if (!mounted) return;
        setState(() {
          _remoteTracks = const [];
          _isLoadingRemote = false;
        });
      });
    }
  }

  @override
  void dispose() {
    _nudgeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(playerProvider).current;
    final player = ref.read(playerProvider.notifier);
    final allTracks = ref.watch(tracksProvider);
    final favs = ref.watch(favoritesProvider);
    final playlistId = widget.playlistId;
    final followArtist = widget.followArtist;
    ref.watch(followedArtistsProvider);
    final isFollowing = followArtist != null &&
        ref.read(followedArtistsProvider.notifier).isFollowing(followArtist);
    final saveAlbum = widget.saveAlbum;
    ref.watch(savedAlbumsProvider);
    final isSaved = saveAlbum != null &&
        ref.read(savedAlbumsProvider.notifier).isSaved(saveAlbum);

    List<Track> sourceTracks = _remoteTracks ?? widget.tracks;
    String effectiveSubtitle = widget.subtitle;

    if (playlistId != null) {
      final playlists = ref.watch(userPlaylistsProvider);
      final recent = ref.watch(recentlyPlayedProvider);
      final idx = playlists.indexWhere((p) => p.id == playlistId);
      if (idx >= 0) {
        final pl = playlists[idx];
        sourceTracks = resolvePlaylistTracks(pl, allTracks, recent);
        effectiveSubtitle = pl.subtitle.contains('lagu')
            ? pl.subtitle
            : '${sourceTracks.length} lagu  ·  ${pl.subtitle}';
      } else {
        sourceTracks = const [];
      }
    }

    // Keep favorite status live
    final resolvedTracks = [
      for (final t in sourceTracks)
        allTracks
            .firstWhere((live) => live.id == t.id, orElse: () => t)
            .copyWith(isFavorite: favs.contains(t.id)),
    ];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.96,
      builder: (ctx, scrollController) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageMargin,
                AppSpacing.lg,
                AppSpacing.pageMargin,
                AppSpacing.md,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ArtworkTile(
                    label: widget.title,
                    url: widget.artworkUrl,
                    size: 64,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.eyebrow.toUpperCase(),
                          style: AppTypography.meta,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.headingLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          effectiveSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  if (saveAlbum != null) ...[
                    OutlinedButton(
                      onPressed: () => ref
                          .read(savedAlbumsProvider.notifier)
                          .toggle(saveAlbum),
                      style: OutlinedButton.styleFrom(
                        foregroundColor:
                            isSaved ? AppColors.obsidian : AppColors.ivory,
                        backgroundColor:
                            isSaved ? AppColors.ivory : Colors.transparent,
                        side: BorderSide(
                          color: isSaved ? AppColors.ivory : AppColors.muted,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.control),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: 8,
                        ),
                      ),
                      child: Text(
                        isSaved ? 'TERSIMPAN' : 'SIMPAN',
                        style: AppTypography.metaStrong.copyWith(
                          color: isSaved ? AppColors.obsidian : AppColors.ivory,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  if (followArtist != null) ...[
                    OutlinedButton(
                      onPressed: () => ref
                          .read(followedArtistsProvider.notifier)
                          .toggle(followArtist),
                      style: OutlinedButton.styleFrom(
                        foregroundColor:
                            isFollowing ? AppColors.obsidian : AppColors.ivory,
                        backgroundColor:
                            isFollowing ? AppColors.ivory : Colors.transparent,
                        side: BorderSide(
                          color: isFollowing ? AppColors.ivory : AppColors.muted,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.control),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: 8,
                        ),
                      ),
                      child: Text(
                        isFollowing ? 'MENGIKUTI' : 'IKUTI',
                        style: AppTypography.metaStrong.copyWith(
                          color:
                              isFollowing ? AppColors.obsidian : AppColors.ivory,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  if (resolvedTracks.isNotEmpty)
                    IconButton.filled(
                      onPressed: () {
                        player.playCustomQueue(
                          resolvedTracks,
                          0,
                          playlistId != null,
                        );
                        showNowPlayingSheet(context);
                      },
                      tooltip: 'Putar semua',
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.ivory,
                        foregroundColor: AppColors.obsidian,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 26),
                    ),
                ],
              ),
            ),
            const Divider(),
            if (_showHint && playlistId != null && resolvedTracks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.pageMargin,
                  AppSpacing.sm,
                  AppSpacing.pageMargin,
                  AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.swipe_left_rounded,
                      size: 14,
                      color: AppColors.secondary,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Geser lagu ke kiri untuk menghapus',
                        style: AppTypography.meta.copyWith(
                          color: AppColors.secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _isLoadingRemote
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
                      child: LoadingBlocks(rows: 4),
                    )
                  : resolvedTracks.isEmpty
                  ? Center(
                      child: Padding(
                        padding: AppSpacing.pageInsets,
                        child: Text(
                          playlistId != null
                              ? 'Belum ada lagu di playlist ini.'
                              : 'Belum ada lagu untuk koleksi ini.',
                          style: AppTypography.bodyMedium,
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: scrollController,
                      itemCount: resolvedTracks.length,
                      itemBuilder: (_, i) {
                        final t = resolvedTracks[i];
                        final row = TrackRow(
                          track: t,
                          isActive: current?.id == t.id,
                          showDivider: i != resolvedTracks.length - 1,
                          onTap: () {
                            player.playCustomQueue(
                              resolvedTracks,
                              i,
                              playlistId != null,
                            );
                            showNowPlayingSheet(context);
                          },
                          onFavorite: () => ref
                              .read(favoritesProvider.notifier)
                              .toggle(t.id, track: t),
                        );
                        if (playlistId == null) return row;

                        final dismissible = Dismissible(
                          key: ValueKey<String>('${playlistId}_${t.id}'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            color: AppColors.isDark
                                ? const Color(0xFF3A1D1D)
                                : const Color(0xFFEBD7D5),
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.pageMargin,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: AppColors.ivory,
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Text(
                                  'Hapus',
                                  style: AppTypography.metaStrong.copyWith(
                                    color: AppColors.ivory,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          onDismissed: (_) {
                            final notifier =
                                ref.read(userPlaylistsProvider.notifier);
                            final removed = notifier.removeTrack(playlistId, t.id);
                            if (!removed) return;
                            final messenger = ScaffoldMessenger.maybeOf(context);
                            messenger
                              ?..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: const Text(
                                    'Lagu dihapus dari playlist',
                                  ),
                                  duration: const Duration(seconds: 3),
                                  action: SnackBarAction(
                                    label: 'Undo',
                                    onPressed: () {
                                      notifier.restoreTrack(
                                        playlistId,
                                        i,
                                        t.id,
                                        track: t,
                                      );
                                    },
                                  ),
                                ),
                              );
                          },
                          child: row,
                        );

                        if (_showHint && i == 0) {
                          return SlideTransition(
                            position: _nudgeOffset,
                            child: dismissible,
                          );
                        }
                        return dismissible;
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
