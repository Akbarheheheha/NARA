import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/app_state.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/audio/nara_equalizer.dart';
import '../../../data/models/models.dart';

Future<void> _showNaraSheet(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.obsidian,
    shape: const RoundedRectangleBorder(),
    builder: builder,
  );
}

/// Sheet pemilih playlist tujuan untuk [track].
Future<void> showPlaylistSheet(BuildContext context, Track track) =>
    _showNaraSheet(context, (_) => _PlaylistSheet(track: track));

/// Dialog input nama playlist baru. Mengembalikan nama, atau null jika batal.
/// Dipakai juga oleh menu Playlist di Action Ring.
Future<String?> showNewPlaylistDialog(BuildContext context) =>
    showDialog<String>(
      context: context,
      builder: (_) => const _NewPlaylistDialog(),
    );

/// Sheet pengaturan sleep timer.
Future<void> showSleepTimerSheet(BuildContext context) =>
    _showNaraSheet(context, (_) => const _SleepTimerSheet());

/// Sheet pemilih preset equalizer.
Future<void> showEqualizerSheet(BuildContext context) =>
    _showNaraSheet(context, (_) => const _EqualizerSheet());

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.eyebrow,
    required this.title,
    required this.children,
  });

  final String eyebrow;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.75;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageMargin,
                AppSpacing.lg,
                AppSpacing.pageMargin,
                AppSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(eyebrow.toUpperCase(), style: AppTypography.meta),
                  const SizedBox(height: 2),
                  Text(title, style: AppTypography.headingLarge),
                ],
              ),
            ),
            const Divider(),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.onTap,
    this.subtitle,
    this.selected = false,
    this.leading,
  });

  final String label;
  final String? subtitle;
  final bool selected;
  final IconData? leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.pageMargin,
          vertical: 14,
        ),
        child: Row(
          children: [
            if (leading != null) ...[
              Icon(leading, size: 20, color: AppColors.ivory),
              const SizedBox(width: AppSpacing.md),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: AppTypography.headingMedium.copyWith(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: AppTypography.meta),
                  ],
                ],
              ),
            ),
            if (selected)
              Icon(Icons.check_rounded, size: 20, color: AppColors.ivory),
          ],
        ),
      ),
    );
  }
}

// ------------------------------- PLAYLIST --------------------------------

class _PlaylistSheet extends ConsumerWidget {
  const _PlaylistSheet({required this.track});

  final Track track;

  void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(userPlaylistsProvider);
    final notifier = ref.read(userPlaylistsProvider.notifier);
    final messenger = context;

    return _SheetFrame(
      eyebrow: 'Tambah ke',
      title: 'Daftar putar',
      children: [
        _OptionRow(
          label: 'Playlist baru',
          leading: Icons.add_rounded,
          onTap: () async {
            final name = await showDialog<String>(
              context: context,
              builder: (_) => const _NewPlaylistDialog(),
            );
            if (name == null || name.trim().isEmpty) return;
            notifier.create(name, track: track);
            if (context.mounted) {
              Navigator.of(context).pop();
              _toast(messenger, 'Ditambahkan ke "${name.trim()}"');
            }
          },
        ),
        for (final p in playlists)
          _OptionRow(
            label: p.title,
            subtitle: '${p.trackIds.length} lagu',
            selected: p.trackIds.contains(track.id),
            onTap: () {
              final added = notifier.addTrack(p.id, track.id, track: track);
              Navigator.of(context).pop();
              _toast(
                messenger,
                added
                    ? 'Ditambahkan ke "${p.title}"'
                    : 'Sudah ada di "${p.title}"',
              );
            },
          ),
      ],
    );
  }
}

class _NewPlaylistDialog extends StatefulWidget {
  const _NewPlaylistDialog();

  @override
  State<_NewPlaylistDialog> createState() => _NewPlaylistDialogState();
}

class _NewPlaylistDialogState extends State<_NewPlaylistDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.obsidian,
      surfaceTintColor: Colors.transparent,
      title: Text('Playlist baru', style: AppTypography.headingLarge),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Nama playlist'),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Batal', style: TextStyle(color: AppColors.secondary)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: Text('Buat', style: TextStyle(color: AppColors.ivory)),
        ),
      ],
    );
  }
}

// --------------------------------- TIMER ---------------------------------

class _SleepTimerSheet extends ConsumerWidget {
  const _SleepTimerSheet();

  static String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(sleepTimerProvider);
    final notifier = ref.read(sleepTimerProvider.notifier);
    final armedMinutes = timer.remaining;

    Widget minutes(int m) => _OptionRow(
          label: '$m menit',
          subtitle: armedMinutes != null && _closest(armedMinutes) == m
              ? 'Sisa ${_fmt(armedMinutes)}'
              : null,
          selected: armedMinutes != null && _closest(armedMinutes) == m,
          onTap: () {
            notifier.startMinutes(m);
            Navigator.of(context).pop();
          },
        );

    return _SheetFrame(
      eyebrow: 'Sleep timer',
      title: timer.active ? 'Timer aktif' : 'Hentikan pemutaran otomatis',
      children: [
        minutes(15),
        minutes(30),
        minutes(45),
        minutes(60),
        _OptionRow(
          label: 'Akhir lagu',
          selected: timer.endOfTrack,
          onTap: () {
            notifier.startEndOfTrack();
            Navigator.of(context).pop();
          },
        ),
        if (timer.active)
          _OptionRow(
            label: 'Matikan timer',
            leading: Icons.timer_off_outlined,
            onTap: () {
              notifier.cancel();
              Navigator.of(context).pop();
            },
          ),
      ],
    );
  }

  /// Menit pilihan terdekat (15/30/45/60) yang >= sisa waktu.
  static int _closest(Duration left) {
    for (final m in const [15, 30, 45, 60]) {
      if (left <= Duration(minutes: m)) return m;
    }
    return 60;
  }
}

// ------------------------------- EQUALIZER -------------------------------

class _EqualizerSheet extends ConsumerWidget {
  const _EqualizerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eq = ref.read(audioHandlerProvider).equalizer;

    if (!eq.supported) {
      return const _SheetFrame(
        eyebrow: 'Equalizer',
        title: 'Hanya tersedia di Android',
        children: [SizedBox(height: AppSpacing.md)],
      );
    }

    return ValueListenableBuilder<EqPreset>(
      valueListenable: eq.preset,
      builder: (context, current, _) => _SheetFrame(
        eyebrow: 'Equalizer',
        title: 'Pilih preset suara',
        children: [
          for (final p in EqPreset.values)
            _OptionRow(
              label: p.label,
              selected: p == current,
              onTap: () => eq.select(p),
            ),
        ],
      ),
    );
  }
}
