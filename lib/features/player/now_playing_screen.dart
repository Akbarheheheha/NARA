import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import 'package:share_plus/share_plus.dart';
import '../../data/models/models.dart';
import '../../shared/widgets/track_row.dart';
import 'widgets/cover_menu_stage.dart';
import 'widgets/playback_controls.dart';
import '../../shared/widgets/track_list_sheet.dart';
import 'widgets/action_sheets.dart';
import 'widgets/rotary_action_ring.dart';

/// Opens the full-screen Now Playing route with a smooth slide-up transition
/// so `SafeArea` preserves the real Android status bar inset.
Future<void> showNowPlayingSheet(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      transitionDuration: AppMotion.screen,
      reverseTransitionDuration: AppMotion.screen,
      pageBuilder: (_, _, _) => const NowPlayingScreen(),
      transitionsBuilder: (_, animation, _, child) {
        final slide = Tween<Offset>(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(parent: animation, curve: AppMotion.standard),
        );
        return SlideTransition(position: slide, child: child);
      },
    ),
  );
}

/// Full Player: half-circle artwork + rotary equalizer ring (kiri),
/// lirik tersinkron (kanan), kontrol playback minimal (bawah).
class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key});

  void _runAction(
    BuildContext context,
    WidgetRef ref,
    Track track,
    RingAction action,
  ) {
    switch (action) {
      case RingAction.favorite:
        ref.read(favoritesProvider.notifier).toggle(track.id, track: track);
      case RingAction.playlist:
        showPlaylistSheet(context, track);
      case RingAction.download:
        final dl = ref.read(downloadsProvider);
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (dl.isDownloading(track.id)) {
          ref.read(downloadsProvider.notifier).cancel(track.id);
          messenger?.showSnackBar(
            SnackBar(content: Text('Unduhan "${track.title}" dibatalkan.')),
          );
          return;
        }
        if (dl.isDownloaded(track.id)) {
          ref.read(downloadsProvider.notifier).remove(track.id);
          messenger?.showSnackBar(
            SnackBar(content: Text('Unduhan "${track.title}" dihapus.')),
          );
          return;
        }
        messenger?.showSnackBar(
          SnackBar(content: Text('Mengunduh "${track.title}"…')),
        );
        ref.read(downloadsProvider.notifier).download(track).then((ok) {
          if (!context.mounted) return;
          if (!ok && ref.read(downloadsProvider).isDownloading(track.id)) return;
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(
                ok
                    ? '"${track.title}" siap diputar offline.'
                    : 'Unduhan "${track.title}" tidak selesai.',
              ),
            ),
          );
        });
      case RingAction.timer:
        showSleepTimerSheet(context);
      case RingAction.speed:
        break; // Ditangani panel menu di cover_menu_stage.dart.
      case RingAction.equalizer:
        showEqualizerSheet(context);
      case RingAction.album:
        final list = ref
            .read(tracksProvider)
            .where((t) => t.album == track.album)
            .toList();
        showTrackListSheet(
          context,
          eyebrow: 'Album',
          title: track.album,
          subtitle: '${track.artist}  ·  ${list.length} lagu',
          tracks: list.isEmpty ? [track] : list,
          artworkUrl: track.artworkUrl,
        );
      case RingAction.artist:
        final list = ref
            .read(tracksProvider)
            .where((t) => t.artist == track.artist)
            .toList();
        showTrackListSheet(
          context,
          eyebrow: 'Artis',
          title: track.artist,
          subtitle: '${list.length} lagu',
          tracks: list.isEmpty ? [track] : list,
          artworkUrl: track.artworkUrl,
        );
      case RingAction.share:
        SharePlus.instance.share(
          ShareParams(text: '${track.title} - ${track.artist}'),
        );
    }
  }

  void _openQueue(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.elevated,
      shape: const RoundedRectangleBorder(),
      builder: (_) => const _QueueSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(themeModeProvider);
    final playerState = ref.watch(playerProvider);
    final favs = ref.watch(favoritesProvider);
    final track = playerState.current;

    // Playback was stopped (swipe-dismiss, notification, etc.): close the
    // sheet instead of leaving a stale or empty player on screen.
    ref.listen<bool>(playerProvider.select((s) => s.current == null),
        (_, empty) {
      if (!empty) return;
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || !route.isActive) return;
        final nav = Navigator.of(context);
        nav.popUntil((r) => r == route);
        nav.pop();
      });
    });

    if (track == null) {
      return Scaffold(
        backgroundColor: AppColors.obsidian,
        body: const Center(child: Text('Belum ada lagu yang diputar')),
      );
    }

    final isFav = favs.contains(track.id);
    final timerActive = ref.watch(sleepTimerProvider).active;
    final downloads = ref.watch(downloadsProvider);
    final isDownloaded = downloads.isDownloaded(track.id);
    final isDownloading = downloads.isDownloading(track.id);
    final downloadProgress = downloads.progress[track.id];

    final isDark = AppColors.isDark;
    final overlay = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarColor: AppColors.obsidian,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: Scaffold(
      backgroundColor: AppColors.obsidian,
      body: SafeArea(
        child: Column(
          children: [
            // ---------------------------- HEADER ----------------------------
            SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: 'Tutup pemutar',
                      icon: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 28,
                        color: AppColors.ivory,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => _openQueue(context),
                      tooltip: 'Antrean putar',
                      icon: Icon(
                        Icons.queue_music_rounded,
                        size: 24,
                        color: AppColors.ivory,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ------------------- ARTWORK + RING + LIRIK ---------------------
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) {
                  final mw = c.maxWidth;
                  final mh = c.maxHeight;

                  // Ukuran artwork menyesuaikan layar: dibatasi tinggi (ring
                  // harus muat) dan lebar (lirik harus tetap punya ruang).
                  final byHeight = (mh - 58) / 2 - 30;
                  final byWidth = mw - 234;
                  final artR =
                      math.min(byHeight, byWidth).clamp(60.0, 200.0).toDouble();

                  return CoverMenuStage(
                    track: track,
                    artRadius: artR,
                    height: mh,
                    isFavorite: isFav,
                    timerActive: timerActive,
                    isDownloaded: isDownloaded,
                    isDownloading: isDownloading,
                    downloadProgress: downloadProgress,
                    onAction: (a) => _runAction(context, ref, track, a),
                  );
                },
              ),
            ),

            // --------------------------- KONTROL ----------------------------
            if (playerState.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.pageMargin,
                  vertical: AppSpacing.xs,
                ),
                child: Text(
                  playerState.error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTypography.meta.copyWith(color: AppColors.secondary),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: PlaybackControls(onOpenQueue: () => _openQueue(context)),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _QueueSheet extends ConsumerWidget {
  const _QueueSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(themeModeProvider);
    final playerState = ref.watch(playerProvider);
    final notifier = ref.read(playerProvider.notifier);
    final queue = playerState.queue.isNotEmpty
        ? playerState.queue
        : ref.watch(tracksProvider);
    final manual = playerState.manualQueue;
    final current = playerState.current;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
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
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('ANTREAN', style: AppTypography.meta),
                        const SizedBox(height: 2),
                        Text(
                          '${queue.length} lagu dalam daftar putar',
                          style: AppTypography.headingLarge,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: Icon(Icons.close, color: AppColors.secondary),
                  ),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: ListView(
                controller: scrollController,
                children: [
                  if (manual.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.pageMargin,
                        AppSpacing.md,
                        AppSpacing.pageMargin,
                        AppSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'BERIKUTNYA DI ANTREAN (${manual.length})',
                              style: AppTypography.metaStrong,
                            ),
                          ),
                          TextButton(
                            onPressed: notifier.clearManualQueue,
                            child: const Text('Hapus'),
                          ),
                        ],
                      ),
                    ),
                    for (var i = 0; i < manual.length; i++)
                      TrackRow(
                        track: manual[i],
                        showDivider: i != manual.length - 1,
                        onTap: () => notifier.play(manual[i]),
                      ),
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.pageMargin,
                        AppSpacing.md,
                        AppSpacing.pageMargin,
                        AppSpacing.xs,
                      ),
                      child: Text(
                        'BERIKUTNYA',
                        style: AppTypography.metaStrong,
                      ),
                    ),
                  ],
                  for (var i = 0; i < queue.length; i++)
                    TrackRow(
                      track: queue[i],
                      isActive: current?.id == queue[i].id,
                      showDivider: i != queue.length - 1,
                      onTap: () {
                        if (playerState.queue.isNotEmpty) {
                          notifier.skipToQueueItem(i);
                        } else {
                          notifier.play(queue[i]);
                        }
                      },
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
