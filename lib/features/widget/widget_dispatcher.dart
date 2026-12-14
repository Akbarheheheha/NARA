import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../data/curation/made_for_you_curator.dart';
import '../../shared/widgets/track_list_sheet.dart';
import '../discover/widgets/recognize_song_sheet.dart';
import '../player/now_playing_screen.dart';
import 'widget_bridge.dart';

/// Menjalankan aksi dari widget NARA Quick Actions memakai fungsi app yang
/// sudah ada. Dipanggil dari ShellScaffold, sehingga splash dan onboarding
/// pasti sudah selesai saat aksi dieksekusi.
abstract final class WidgetActionDispatcher {
  static bool _busy = false;

  /// ShellScaffold branch index: 0 Beranda, 1 Jelajah, 2 Koleksi, 3 Profil.
  static Future<void> drainPending({
    required BuildContext context,
    required WidgetRef ref,
    required StatefulNavigationShell shell,
  }) async {
    if (_busy) return;
    _busy = true;
    try {
      final action = await WidgetBridge.takePendingAction();
      if (action == null || !context.mounted) return;
      await _run(context, ref, shell, action);
    } finally {
      _busy = false;
    }
  }

  static void _toast(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    StatefulNavigationShell shell,
    NaraWidgetAction action,
  ) async {
    final player = ref.read(playerProvider.notifier);

    switch (action) {
      case NaraWidgetAction.recognize:
        shell.goBranch(1);
        await WidgetsBinding.instance.endOfFrame;
        if (!context.mounted) return;
        await showRecognizeSongSheet(context);

      case NaraWidgetAction.shuffleFav:
        final favs = [...ref.read(favoriteTracksProvider)]..shuffle();
        if (favs.isEmpty) {
          _toast(context, 'Belum ada favorit. Ketuk ikon hati pada lagu.');
          return;
        }
        await player.playCustomQueue(favs, 0);
        if (context.mounted) showNowPlayingSheet(context);

      case NaraWidgetAction.resume:
        final state = ref.read(playerProvider);
        if (state.current != null) {
          if (!state.isPlaying) await player.toggle();
          if (context.mounted) showNowPlayingSheet(context);
          return;
        }
        final recent = ref.read(recentlyPlayedProvider);
        if (recent.isEmpty) {
          _toast(context, 'Belum ada riwayat putar.');
          return;
        }
        await player.play(recent.first);
        if (context.mounted) showNowPlayingSheet(context);

      case NaraWidgetAction.library:
        shell.goBranch(2);

      case NaraWidgetAction.mix:
        _toast(context, 'Menyiapkan NARA Mix...');
        final notifier = ref.read(madeForYouProvider.notifier);
        await notifier.ensure();
        if (!context.mounted) return;
        final mixes = ref.read(madeForYouProvider).mixes;
        final mix = mixes.where((m) => m.tracks.isNotEmpty).firstOrNull;
        if (mix == null) {
          _toast(
            context,
            'NARA Mix belum tersedia. Periksa koneksi lalu coba lagi.',
          );
          return;
        }
        await player.playCustomQueue(mix.tracks, 0);
        if (context.mounted) showNowPlayingSheet(context);

      case NaraWidgetAction.recent:
        final recent = ref.read(recentlyPlayedProvider);
        if (recent.isEmpty) {
          _toast(context, 'Belum ada riwayat putar.');
          return;
        }
        await showTrackListSheet(
          context,
          eyebrow: 'Riwayat',
          title: 'Baru Diputar',
          subtitle: '${recent.length} lagu',
          tracks: recent,
          artworkUrl: recent.first.artworkUrl,
        );
    }
  }
}
