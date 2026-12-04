import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/app_state.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/audio/audio_controller.dart';
import '../../../shared/widgets/track_row.dart';

/// Progress tipis + shuffle, previous, play/pause, next, queue.
/// Semua terhubung ke [playerProvider] (AudioController yang sama).
class PlaybackControls extends ConsumerStatefulWidget {
  const PlaybackControls({super.key, required this.onOpenQueue});

  final VoidCallback onOpenQueue;

  @override
  ConsumerState<PlaybackControls> createState() => _PlaybackControlsState();
}

class _PlaybackControlsState extends ConsumerState<PlaybackControls> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(playerProvider);
    final notifier = ref.read(playerProvider.notifier);

    final totalMs = s.duration.inMilliseconds;
    final max = totalMs > 0 ? totalMs.toDouble() : 1.0;
    final value = (_dragValue ?? s.position.inMilliseconds.toDouble())
        .clamp(0.0, max)
        .toDouble();
    final shownPos = _dragValue != null
        ? Duration(milliseconds: _dragValue!.round())
        : s.position;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2,
            activeTrackColor: AppColors.ivory,
            inactiveTrackColor: AppColors.hairline,
            thumbColor: AppColors.ivory,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
            overlayShape: SliderComponentShape.noOverlay,
          ),
          child: Slider(
            value: value,
            min: 0,
            max: max,
            onChanged: totalMs > 0
                ? (v) => setState(() => _dragValue = v)
                : null,
            onChangeEnd: (v) {
              notifier.seek(Duration(milliseconds: v.round()));
              setState(() => _dragValue = null);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(TrackRow.formatDuration(shownPos), style: AppTypography.meta),
              Text(
                TrackRow.formatDuration(s.duration),
                style: AppTypography.meta,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _IconBtn(
              icon: Icons.shuffle_rounded,
              tooltip: 'Acak',
              size: 22,
              color: s.shuffle ? AppColors.ivory : AppColors.muted,
              onTap: notifier.toggleShuffle,
            ),
            _IconBtn(
              icon: Icons.skip_previous_rounded,
              tooltip: 'Sebelumnya',
              size: 34,
              color: AppColors.ivory,
              onTap: notifier.previous,
            ),
            _PlayButton(isPlaying: s.isPlaying, onTap: notifier.toggle),
            _IconBtn(
              icon: Icons.skip_next_rounded,
              tooltip: 'Berikutnya',
              size: 34,
              color: AppColors.ivory,
              onTap: notifier.next,
            ),
            _IconBtn(
              icon: s.repeat == NaraRepeat.one
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              tooltip: switch (s.repeat) {
                NaraRepeat.off => 'Ulangi: Mati',
                NaraRepeat.all => 'Ulangi: Semua',
                NaraRepeat.one => 'Ulangi: Satu lagu',
              },
              size: 22,
              color: s.repeat == NaraRepeat.off ? AppColors.muted : AppColors.ivory,
              onTap: notifier.cycleRepeat,
            ),
            _IconBtn(
              icon: Icons.queue_music_rounded,
              tooltip: 'Antrean putar',
              size: 22,
              color: AppColors.ivory,
              onTap: widget.onOpenQueue,
            ),
          ],
        ),
      ],
    );
  }
}

class _IconBtn extends StatelessWidget {
  const _IconBtn({
    required this.icon,
    required this.tooltip,
    required this.size,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final double size;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      constraints: const BoxConstraints(minWidth: 42, minHeight: 48),
      icon: AnimatedSwitcher(
        duration: AppMotion.micro,
        child: Icon(icon, key: ValueKey<Color>(color), size: size, color: color),
      ),
    );
  }
}

class _PlayButton extends StatefulWidget {
  const _PlayButton({required this.isPlaying, required this.onTap});

  final bool isPlaying;
  final VoidCallback onTap;

  @override
  State<_PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<_PlayButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.isPlaying ? 'Jeda' : 'Putar',
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1,
          duration: AppMotion.micro,
          curve: AppMotion.standard,
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.isDark ? AppColors.ivory : const Color(0xFF202020),
            ),
            child: AnimatedSwitcher(
              duration: AppMotion.micro,
              child: Icon(
                widget.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                key: ValueKey<bool>(widget.isPlaying),
                size: 34,
                color: AppColors.isDark
                    ? AppColors.obsidian
                    : const Color(0xFFF7F6F2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
