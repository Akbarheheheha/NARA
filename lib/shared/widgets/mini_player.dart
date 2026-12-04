import 'dart:async';

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../data/models/models.dart';
import 'artwork_tile.dart';

/// Connects the [MiniPlayer] to the single AudioController (through
/// [playerProvider]) and owns its presence on screen.
///
/// * Visible only while a track is active in the AudioController.
/// * Swipe-to-dismiss stops the audio for real ([PlayerNotifier.stop]) at the
///   moment the swipe is committed. The card stays alive on a snapshot of the
///   last track until its exit animation ends, so the animation never races
///   with the state change (the controller clears `current` immediately).
/// * If a new track starts while the old card is still leaving, a fresh card
///   replaces it.
/// * If playback is stopped by any other path, `current` becomes null and the
///   card fades out.
class MiniPlayerDock extends ConsumerStatefulWidget {
  const MiniPlayerDock({super.key, this.onOpen});

  /// Called when the card is tapped (opens Now Playing).
  final VoidCallback? onOpen;

  @override
  ConsumerState<MiniPlayerDock> createState() => _MiniPlayerDockState();
}

class _MiniPlayerDockState extends ConsumerState<MiniPlayerDock> {
  Track? _lastTrack;
  bool _lastPlaying = false;
  double _lastProgress = 0;
  bool _exiting = false;
  int _generation = 0;

  void _handleDismiss() {
    if (_exiting) return;
    // Keep the card mounted first, then stop the audio right away.
    setState(() => _exiting = true);
    unawaited(ref.read(playerProvider.notifier).stop());
  }

  void _handleExited() {
    if (!mounted || !_exiting) return;
    setState(() {
      _exiting = false;
      _lastTrack = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Colors are dynamic getters; rebuild when the theme mode changes.
    ref.watch(themeModeProvider);

    // A new track started while the old card was still leaving.
    ref.listen<Track?>(playerProvider.select((s) => s.current), (_, next) {
      if (next != null && _exiting) {
        setState(() {
          _exiting = false;
          _generation++;
        });
      }
    });

    final current = ref.watch(playerProvider.select((s) => s.current));
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final isSpinning = ref.watch(playerProvider.select((s) => s.isAudioFlowing));
    final progress = ref.watch(playerProvider.select((s) {
      final total = s.duration.inMilliseconds;
      if (total <= 0) return 0.0;
      return (s.position.inMilliseconds / total).clamp(0.0, 1.0);
    }));

    if (current != null) {
      _lastTrack = current;
      _lastPlaying = isPlaying;
      _lastProgress = progress;
    }
    final track = current ?? (_exiting ? _lastTrack : null);
    final playing = current != null ? isPlaying : _lastPlaying;
    final barProgress = current != null ? progress : _lastProgress;

    return AnimatedSize(
      duration: AppMotion.screen,
      curve: AppMotion.standard,
      alignment: Alignment.bottomCenter,
      // The card's soft shadow must not be clipped.
      clipBehavior: Clip.none,
      child: AnimatedSwitcher(
        duration: AppMotion.micro,
        transitionBuilder: (child, animation) =>
            FadeTransition(opacity: animation, child: child),
        child: track == null
            ? const SizedBox(
                key: ValueKey('mini-none'),
                width: double.infinity,
              )
            : MiniPlayer(
                key: ValueKey('mini-$_generation'),
                track: track,
                isPlaying: playing,
                isSpinning: current != null ? isSpinning : false,
                progress: barProgress,
                onToggle: () => ref.read(playerProvider.notifier).toggle(),
                onTap: widget.onOpen,
                onDismiss: _handleDismiss,
                onDismissed: _handleExited,
              ),
      ),
    );
  }
}

/// Floating minimal mini-player: artwork, title, artist and play/pause on a
/// clean raised surface. Swipe left or right to dismiss.
class MiniPlayer extends StatefulWidget {
  const MiniPlayer({
    super.key,
    required this.track,
    required this.isPlaying,
    required this.onToggle,
    this.isSpinning = false,
    this.progress = 0,
    this.onTap,
    this.onDismiss,
    this.onDismissed,
  });

  final Track track;
  final bool isPlaying;
  final bool isSpinning;
  final double progress;
  final VoidCallback onToggle;
  final VoidCallback? onTap;

  /// Called once, the moment a swipe is committed (before the exit animation).
  final VoidCallback? onDismiss;

  /// Called once, after the exit animation has finished.
  final VoidCallback? onDismissed;

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer>
    with SingleTickerProviderStateMixin {
  static const double _height = 72;
  static const double _radius = 22;

  /// Same side margin as the floating navigation pill.
  static const double _marginH = 20;
  static const double _marginBottom = 8;

  static const Duration _exitDuration = Duration(milliseconds: 240);

  /// Fraction of the screen width past which a release dismisses.
  static const double _distanceFraction = 0.3;

  /// Release velocity (px/s) that dismisses regardless of distance.
  static const double _flingVelocity = 700;

  static const SpringDescription _spring =
      SpringDescription(mass: 1, stiffness: 400, damping: 28);

  /// Horizontal offset of the card in logical pixels.
  late final AnimationController _offset =
      AnimationController.unbounded(vsync: this);

  bool _dismissing = false;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    if (_dismissing) return;
    _offset.stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_dismissing) return;
    _offset.value += details.delta.dx;
  }

  void _onDragEnd(DragEndDetails details) {
    if (_dismissing) return;
    final velocity = details.primaryVelocity ?? 0;
    final dx = _offset.value;
    final width = MediaQuery.sizeOf(context).width;

    final fast = velocity.abs() > _flingVelocity;
    final reversing = fast && dx != 0 && velocity.sign != dx.sign;
    final farEnough = dx.abs() > width * _distanceFraction;

    if (!reversing && (farEnough || fast)) {
      _dismiss(direction: dx != 0 ? dx.sign : velocity.sign);
    } else {
      _snapBack(velocity);
    }
  }

  void _onDragCancel() {
    if (_dismissing) return;
    _snapBack(0);
  }

  void _snapBack(double velocity) {
    if (_offset.value == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _offset.value = 0;
      return;
    }
    // Spring carries the release velocity for a natural settle.
    _offset.animateWith(
      SpringSimulation(_spring, _offset.value, 0, velocity),
    );
  }

  Future<void> _dismiss({required double direction}) async {
    if (_dismissing) return;
    setState(() => _dismissing = true);
    unawaited(HapticFeedback.lightImpact());

    // Stop the audio immediately. The parent keeps this card mounted until
    // [onDismissed], so the animation below always plays to the end.
    widget.onDismiss?.call();

    final width = MediaQuery.sizeOf(context).width;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    await _offset.animateTo(
      direction * width,
      duration: reduceMotion ? Duration.zero : _exitDuration,
      curve: Curves.easeOutCubic,
    );
    if (!mounted) return;
    widget.onDismissed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final isDark = AppColors.isDark;
    final screenWidth = MediaQuery.sizeOf(context).width;

    final card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.40 : 0.07),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: AppColors.elevated,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_radius),
          side: BorderSide(color: AppColors.hairline),
        ),
        child: InkWell(
          onTap: widget.onTap,
          child: SizedBox(
            height: _height,
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
                  child: Row(
                    children: [
                      SpinningArtwork(
                        spinning: widget.isSpinning,
                        child: ArtworkTile(
                          label: track.title,
                          url: track.artworkUrl,
                          size: 48,
                          radius: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.headingMedium
                                  .copyWith(fontSize: 14.5),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyMedium
                                  .copyWith(fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton.filled(
                        onPressed: widget.onToggle,
                        tooltip: widget.isPlaying ? 'Jeda' : 'Putar',
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.ivory,
                          foregroundColor: AppColors.obsidian,
                          fixedSize: const Size.square(40),
                        ),
                        icon: AnimatedSwitcher(
                          duration: AppMotion.micro,
                          transitionBuilder: (child, anim) =>
                              FadeTransition(opacity: anim, child: child),
                          child: Icon(
                            widget.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            key: ValueKey(widget.isPlaying),
                            size: 24,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SizedBox(
                    height: 2.5,
                    child: LinearProgressIndicator(
                      value: widget.progress.clamp(0.0, 1.0),
                      backgroundColor: AppColors.hairline,
                      valueColor: AlwaysStoppedAnimation<Color>(AppColors.ivory),
                      minHeight: 2.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(_marginH, 0, _marginH, _marginBottom),
      child: AnimatedBuilder(
        animation: _offset,
        child: IgnorePointer(
          ignoring: _dismissing,
          child: Semantics(
            button: widget.onTap != null,
            label: 'Sedang diputar: ${track.title}, ${track.artist}',
            onDismiss: _dismissing ? null : () => _dismiss(direction: 1),
            child: GestureDetector(
              onHorizontalDragStart: _onDragStart,
              onHorizontalDragUpdate: _onDragUpdate,
              onHorizontalDragEnd: _onDragEnd,
              onHorizontalDragCancel: _onDragCancel,
              child: card,
            ),
          ),
        ),
        builder: (context, child) {
          final dx = _offset.value;
          // Stays almost opaque while dragging, fades out as it leaves.
          final t = (dx.abs() / (screenWidth * 0.9)).clamp(0.0, 1.0);
          return Opacity(
            opacity: 1 - Curves.easeIn.transform(t),
            child: Transform.translate(offset: Offset(dx, 0), child: child),
          );
        },
      ),
    );
  }
}
