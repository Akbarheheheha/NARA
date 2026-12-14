import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/app_state.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/api/nara_api_client.dart';
import '../../../data/models/models.dart';
import 'lyric_share_card.dart';

/// Panel sisi kanan: judul + artis di atas, lirik tersinkron di bawahnya.
class LyricsPanel extends ConsumerStatefulWidget {
  const LyricsPanel({super.key, required this.track});

  final Track track;

  @override
  ConsumerState<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends ConsumerState<LyricsPanel> {
  late Future<LyricsData?> _future;
  bool _preferPlain = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<LyricsData?> _load() {
    final t = widget.track;
    return NaraApiClient.fetchLyrics(
      t.id,
      title: t.title,
      artist: t.artist,
      duration: t.duration,
    );
  }

  @override
  void didUpdateWidget(covariant LyricsPanel old) {
    super.didUpdateWidget(old);
    if (old.track.id != widget.track.id) {
      _preferPlain = false;
      _future = _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.track;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.displayMedium.copyWith(fontSize: 22, height: 1.15),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          t.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.md),
        Expanded(
          child: FutureBuilder<LyricsData?>(
            key: ValueKey<String>(t.id),
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const _Note('Memuat lirik…');
              }
              final data = snap.data;
              if (data == null) return const _Note('Lirik belum tersedia');
              if (data.instrumental) return const _Note('Instrumental');
              if (!data.hasSynced && !data.hasPlain) {
                return const _Note('Lirik tidak ditemukan');
              }

              final plainText = data.hasPlain
                  ? data.plainLyrics!
                  : [for (final l in data.syncedLines) l.text].join('\n');

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (data.hasSynced) ...[
                    _LyricsModeToggle(
                      preferPlain: _preferPlain,
                      onSelectPlain: (plain) {
                        if (_preferPlain != plain) {
                          setState(() => _preferPlain = plain);
                        }
                      },
                    ),
                    const SizedBox(height: AppSpacing.xs),
                  ],
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: AppMotion.screen,
                      child: data.hasSynced && !_preferPlain
                          ? _SyncedLyrics(
                              key: const ValueKey('synced'),
                              lines: data.syncedLines,
                              track: t,
                            )
                          : _PlainLyrics(
                              key: const ValueKey('plain'),
                              text: plainText,
                            ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _LyricsModeToggle extends StatelessWidget {
  const _LyricsModeToggle({
    required this.preferPlain,
    required this.onSelectPlain,
  });

  final bool preferPlain;
  final ValueChanged<bool> onSelectPlain;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.muted.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ModeChip(
            label: 'Sinkron',
            active: !preferPlain,
            onTap: () => onSelectPlain(false),
          ),
          _ModeChip(
            label: 'Teks',
            active: preferPlain,
            onTap: () => onSelectPlain(true),
          ),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppMotion.micro,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
        decoration: BoxDecoration(
          color: active ? AppColors.ivory : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: AppTypography.meta.copyWith(
            fontSize: 11,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.obsidian : AppColors.secondary,
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.lg),
        child: Text(text, style: AppTypography.bodyMedium),
      ),
    );
  }
}

class _PlainLyrics extends StatelessWidget {
  const _PlainLyrics({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      child: Text(
        text,
        style: AppTypography.bodyLarge.copyWith(
          height: 1.7,
          color: AppColors.ivory.withValues(alpha: 0.9),
        ),
      ),
    );
  }
}

class _SyncedLyrics extends ConsumerStatefulWidget {
  const _SyncedLyrics({super.key, required this.lines, required this.track});
  final List<LyricLine> lines;
  final Track track;

  @override
  ConsumerState<_SyncedLyrics> createState() => _SyncedLyricsState();
}

class _SyncedLyricsState extends ConsumerState<_SyncedLyrics> {
  late List<GlobalKey> _keys;
  DateTime _manualUntil = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastActive = -2;

  @override
  void initState() {
    super.initState();
    _keys = List.generate(widget.lines.length, (_) => GlobalKey());
  }

  @override
  void didUpdateWidget(covariant _SyncedLyrics old) {
    super.didUpdateWidget(old);
    if (old.lines != widget.lines) {
      _keys = List.generate(widget.lines.length, (_) => GlobalKey());
      _lastActive = -2;
    }
  }

  int _activeIndex(Duration position) {
    var active = -1;
    for (var i = 0; i < widget.lines.length; i++) {
      if (position >= widget.lines[i].timestamp) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  void _follow(int active) {
    if (active < 0 || active >= _keys.length) return;
    if (DateTime.now().isBefore(_manualUntil)) return;
    final ctx = _keys[active].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.2,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Hanya rebuild saat baris aktif berubah, bukan setiap frame posisi.
    final active = ref.watch(
      playerProvider.select((s) => _activeIndex(s.position)),
    );
    if (active != _lastActive) {
      _lastActive = active;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _follow(active);
      });
    }

    final notifier = ref.read(playerProvider.notifier);

    return NotificationListener<UserScrollNotification>(
      onNotification: (n) {
        if (n.direction != ScrollDirection.idle) {
          _manualUntil = DateTime.now().add(const Duration(seconds: 4));
        }
        return false;
      },
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x00FFFFFF),
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: [0, 0.08, 0.88, 1],
        ).createShader(rect),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < widget.lines.length; i++)
                InkWell(
                  key: _keys[i],
                  onTap: () => notifier.seek(widget.lines[i].timestamp),
                  onLongPress: () => showLyricShareSheet(
                    context,
                    track: widget.track,
                    lines: widget.lines,
                    startIndex: i,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: AnimatedDefaultTextStyle(
                      duration: AppMotion.screen,
                      curve: AppMotion.standard,
                      style: AppTypography.headingLarge.copyWith(
                        fontSize: i == active ? 19 : 16,
                        height: 1.35,
                        fontWeight:
                            i == active ? FontWeight.w700 : FontWeight.w500,
                        color: i == active
                            ? AppColors.ivory
                            : AppColors.muted.withValues(alpha: 0.75),
                      ),
                      child: Text(widget.lines[i].text),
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
