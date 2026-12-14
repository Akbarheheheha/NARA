import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/app_state.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/audio/nara_equalizer.dart';
import '../../../data/models/models.dart';
import 'action_sheets.dart' show showNewPlaylistDialog;
import 'circular_spectrum.dart';
import 'half_circle_artwork.dart';
import 'lyrics_panel.dart';
import 'rotary_action_ring.dart';

const Duration _kDuration = Duration(milliseconds: 520);

/// Cover area of the Full Player: artwork + rotary ring + lyrics, with an
/// internal Menu View that takes over the cover area.
///
/// One progress value drives everything: 0.0 = Music View, 1.0 = Menu View.
/// Opening/closing animates it; a right swipe on the menu drives it directly.
/// Only transform + opacity are animated. Playback is never touched.
class CoverMenuStage extends ConsumerStatefulWidget {
  const CoverMenuStage({
    super.key,
    required this.track,
    required this.artRadius,
    required this.height,
    required this.isFavorite,
    required this.timerActive,
    required this.onAction,
    this.isDownloaded = false,
    this.isDownloading = false,
    this.downloadProgress,
  });

  final Track track;
  final double artRadius;
  final double height;
  final bool isFavorite;
  final bool timerActive;
  final bool isDownloaded;
  final bool isDownloading;
  final double? downloadProgress;

  /// Existing action handler; used for actions that are not menus.
  final ValueChanged<RingAction> onAction;

  @override
  ConsumerState<CoverMenuStage> createState() => _CoverMenuStageState();
}

class _CoverMenuStageState extends ConsumerState<CoverMenuStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: _kDuration,
  );

  // Which menu is shown. Kept after closing so content stays during the
  // closing animation.
  RingAction _menu = RingAction.equalizer;

  double get _menuWidth => RotaryActionRing.widthFor(widget.artRadius);

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _t.value = target;
      return;
    }
    final remaining = (target - _t.value).abs().clamp(0.35, 1.0);
    _t.animateTo(
      target,
      duration: _kDuration * remaining,
      curve: Curves.easeOutCubic,
    );
  }

  void _open(RingAction action) {
    setState(() => _menu = action);
    _animateTo(1);
  }

  void _close() => _animateTo(0);

  bool _isMenu(RingAction a) =>
      a == RingAction.equalizer ||
      a == RingAction.timer ||
      a == RingAction.speed ||
      a == RingAction.playlist ||
      a == RingAction.album ||
      a == RingAction.artist;

  void _onRingAction(RingAction action) {
    if (_isMenu(action)) {
      _open(action);
      return;
    }
    widget.onAction(action);
  }

  void _onDragStart(DragStartDetails d) => _t.stop();

  void _onDragUpdate(DragUpdateDetails d) {
    final w = _menuWidth;
    if (w <= 0) return;
    _t.value = (_t.value - d.delta.dx / w).clamp(0.0, 1.0);
  }

  void _onDragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (v > 600) {
      _close();
    } else if (v < -600) {
      _animateTo(1);
    } else if (_t.value < 0.6) {
      _close();
    } else {
      _animateTo(1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final artR = widget.artRadius;
    final mh = widget.height;
    final ringW = RotaryActionRing.widthFor(artR);
    final ringH = RotaryActionRing.heightFor(artR);

    // Same positions as before; they only move while the menu is opening.
    final coverGroup = Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -artR,
          top: mh / 2 - artR,
          child: HalfCircleArtwork(
            trackKey: track.id,
            label: track.title,
            url: track.artworkUrl,
            radius: artR,
            isSpinning: ref.watch(
              playerProvider.select((s) => s.isAudioFlowing),
            ),
          ),
        ),
        // Decorative circular spectrum (visual preview, not audio-reactive).
        // Same centre as the artwork; lives in the cover group so it slides
        // out together with the cover and ring.
        Positioned(
          left: -CircularSpectrum.outerRadiusFor(artR),
          top: mh / 2 - CircularSpectrum.outerRadiusFor(artR),
          child: CircularSpectrum(artRadius: artR),
        ),
        // Second, outer line beyond the category ring (icons sit at
        // artRadius + 30, between the two lines). Different phase so the two
        // lines do not move in sync. Also in the cover group.
        Positioned(
          left: -CircularSpectrum.outerRadiusFor(artR, gap: 58),
          top: mh / 2 - CircularSpectrum.outerRadiusFor(artR, gap: 58),
          child: CircularSpectrum(artRadius: artR, gap: 58, phaseShift: 0.45),
        ),
        Positioned(
          left: 0,
          top: (mh - ringH) / 2,
          width: ringW,
          height: ringH,
          child: RotaryActionRing(
            artRadius: artR,
            isFavorite: widget.isFavorite,
            timerActive: widget.timerActive,
            isDownloaded: widget.isDownloaded,
            isDownloading: widget.isDownloading,
            downloadProgress: widget.downloadProgress,
            onAction: _onRingAction,
          ),
        ),
      ],
    );

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        // Cover + ring slide out to the left as one group.
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _t,
            child: coverGroup,
            builder: (context, child) {
              final p = _t.value;
              return IgnorePointer(
                ignoring: p > 0,
                child: Opacity(
                  opacity: 1 - p,
                  child: Transform.translate(
                    offset: Offset(-ringW * p, 0),
                    child: Transform.scale(
                      scale: 1 - 0.10 * p,
                      alignment: Alignment.centerLeft,
                      child: child,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        // Lyrics: same panel, only its visibility animates.
        Positioned(
          left: ringW + 6,
          right: AppSpacing.md,
          top: 0,
          bottom: 0,
          child: AnimatedBuilder(
            animation: _t,
            child: LyricsPanel(track: track),
            builder: (context, child) {
              final p = _t.value;
              return IgnorePointer(
                ignoring: p > 0.5,
                child: Opacity(
                  opacity: 1 - p,
                  child: Transform.translate(
                    offset: Offset(16 * p, 0),
                    child: child,
                  ),
                ),
              );
            },
          ),
        ),
        // Menu View: takes over the area the cover occupied.
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: ringW,
          child: AnimatedBuilder(
            animation: _t,
            builder: (context, _) {
              final p = _t.value;
              if (p <= 0) return const SizedBox.shrink();
              return Opacity(
                opacity: p,
                child: Transform.translate(
                  offset: Offset(-24 * (1 - p), 0),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: _onDragStart,
                    onHorizontalDragUpdate: _onDragUpdate,
                    onHorizontalDragEnd: _onDragEnd,
                    child: _MenuView(
                      action: _menu,
                      track: track,
                      onBack: _close,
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

class _MenuItem extends StatelessWidget {
  const _MenuItem({
    required this.label,
    required this.onTap,
    this.subtitle,
    this.selected = false,
  });

  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.headingMedium.copyWith(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? AppColors.ivory : AppColors.secondary,
              ),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.meta,
              ),
          ],
        ),
      ),
    );
  }
}

/// Menu content for the pressed ring category. Plain typography on the
/// existing canvas, no cards. Uses existing providers only.
class _MenuView extends ConsumerWidget {
  const _MenuView({
    required this.action,
    required this.track,
    required this.onBack,
  });

  final RingAction action;
  final Track track;
  final VoidCallback onBack;

  String get _title => switch (action) {
        RingAction.equalizer => 'Equalizer',
        RingAction.timer => 'Sleep timer',
        RingAction.speed => 'Kecepatan',
        RingAction.playlist => 'Tambah ke playlist',
        RingAction.album => 'Album',
        RingAction.artist => 'Artis',
        _ => '',
      };

  static String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  static int _closest(Duration left) {
    for (final m in const [15, 30, 45, 60]) {
      if (left <= Duration(minutes: m)) return m;
    }
    return 60;
  }

  List<Widget> _items(BuildContext context, WidgetRef ref) {
    switch (action) {
      case RingAction.equalizer:
        final eq = ref.read(audioHandlerProvider).equalizer;
        if (!eq.supported) {
          return [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Text('Hanya tersedia di Android', style: AppTypography.meta),
            ),
          ];
        }
        return [
          ValueListenableBuilder<EqPreset>(
            valueListenable: eq.preset,
            builder: (context, current, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final p in EqPreset.values)
                  _MenuItem(
                    label: p.label,
                    selected: p == current,
                    onTap: () => eq.select(p),
                  ),
              ],
            ),
          ),
        ];

      case RingAction.timer:
        final timer = ref.watch(sleepTimerProvider);
        final notifier = ref.read(sleepTimerProvider.notifier);
        final left = timer.remaining;
        Widget minutes(int m) {
          final on = left != null && _closest(left) == m;
          return _MenuItem(
            label: '$m menit',
            subtitle: on ? 'Sisa ${_fmt(left)}' : null,
            selected: on,
            onTap: () => notifier.startMinutes(m),
          );
        }
        return [
          minutes(15),
          minutes(30),
          minutes(45),
          minutes(60),
          _MenuItem(
            label: 'Akhir lagu',
            selected: timer.endOfTrack,
            onTap: notifier.startEndOfTrack,
          ),
          if (timer.active)
            _MenuItem(label: 'Matikan timer', onTap: notifier.cancel),
        ];

      case RingAction.speed:
        final handler = ref.read(audioHandlerProvider);
        return [
          StreamBuilder<double>(
            stream: handler.player.speedStream,
            initialData: handler.player.speed,
            builder: (context, snap) {
              final current = snap.data ?? 1.0;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final s in const [0.75, 1.0, 1.25, 1.5])
                    _MenuItem(
                      label: s == 1.0 ? 'Normal' : '${s}x',
                      selected: (current - s).abs() < 0.01,
                      onTap: () => handler.setSpeed(s),
                    ),
                ],
              );
            },
          ),
        ];

      case RingAction.playlist:
        final playlists = ref.watch(userPlaylistsProvider);
        final notifier = ref.read(userPlaylistsProvider.notifier);
        void toast(String msg) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(msg)));
        }

        final createItem = _MenuItem(
          label: '+ Buat Playlist',
          onTap: () async {
            final name = await showNewPlaylistDialog(context);
            if (name == null || name.trim().isEmpty) return;
            notifier.create(name, track: track);
            toast('Ditambahkan ke "${name.trim()}"');
          },
        );
        if (playlists.isEmpty) {
          return [
            createItem,
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Text('Belum ada playlist', style: AppTypography.meta),
            ),
          ];
        }
        return [
          createItem,
          for (final p in playlists)
            _MenuItem(
              label: p.title,
              subtitle: '${p.trackIds.length} lagu',
              selected: p.trackIds.contains(track.id),
              onTap: () {
                final added = notifier.addTrack(p.id, track.id, track: track);
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        added
                            ? 'Ditambahkan ke "${p.title}"'
                            : 'Sudah ada di "${p.title}"',
                      ),
                    ),
                  );
              },
            ),
        ];

      case RingAction.album:
      case RingAction.artist:
        final all = ref.watch(tracksProvider);
        final list = action == RingAction.album
            ? all.where((t) => t.album == track.album).toList()
            : all.where((t) => t.artist == track.artist).toList();
        final shown = list.isEmpty ? [track] : list;
        final notifier = ref.read(playerProvider.notifier);
        return [
          for (final t in shown)
            _MenuItem(
              label: t.title,
              subtitle: t.artist,
              selected: t.id == track.id,
              onTap: () => notifier.play(t),
            ),
        ];

      default:
        return const [];
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.md,
        right: AppSpacing.sm,
        top: AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onBack,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.ivory),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.headingMedium.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: _items(context, ref),
            ),
          ),
        ],
      ),
    );
  }
}
