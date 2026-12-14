import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';

/// Jumlah lagu/artis yang ditampilkan: 3 di podium, sisanya di daftar.
const int _kTopCount = 10;

/// Sheet Rekap NARA: statistik dengar bulan ini atau sepanjang waktu.
Future<void> showRecapSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.elevated,
    shape: const RoundedRectangleBorder(),
    builder: (_) => const _RecapSheet(),
  );
}

class _RecapSheet extends ConsumerStatefulWidget {
  const _RecapSheet();

  @override
  ConsumerState<_RecapSheet> createState() => _RecapSheetState();
}

class _RecapSheetState extends ConsumerState<_RecapSheet> {
  bool _allTime = false;

  static const _months = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(listeningClockProvider)();
    final monthly = ref.watch(monthlyRecapProvider);
    final history = ref.watch(listeningHistoryProvider);

    final int total;
    final List<_Row> tracks;
    final List<_Row> artists;

    if (_allTime) {
      final sorted = history.toList()
        ..sort((a, b) => b.playCount.compareTo(a.playCount));
      total = history.fold<int>(0, (s, e) => s + e.playCount);
      tracks = [
        for (final e in sorted.take(_kTopCount))
          _Row(e.title, e.artist, e.playCount),
      ];
      final byArtist = <String, int>{};
      for (final e in history) {
        final a = e.artist.trim();
        if (a.isEmpty) continue;
        byArtist[a] = (byArtist[a] ?? 0) + e.playCount;
      }
      final list = byArtist.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      artists = [
        for (final e in list.take(_kTopCount)) _Row(e.key, '', e.value),
      ];
    } else {
      final recap = monthly[MonthlyRecapNotifier.monthKey(now)];
      total = recap?.total ?? 0;
      tracks = [
        for (final t in recap?.topTracks(_kTopCount) ?? const <RecapTrack>[])
          _Row(t.title, t.artist, t.count),
      ];
      artists = [
        for (final e
            in recap?.topArtists(_kTopCount) ?? const <MapEntry<String, int>>[])
          _Row(e.key, '', e.value),
      ];
    }

    final periodLabel =
        _allTime ? 'Sepanjang waktu' : '${_months[now.month - 1]} ${now.year}';

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pageMargin,
          AppSpacing.lg,
          AppSpacing.pageMargin,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Rekap NARA', style: AppTypography.headingLarge),
            const SizedBox(height: AppSpacing.xs),
            Text(periodLabel, style: AppTypography.bodyMedium),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                _PeriodChip(
                  label: 'Bulan ini',
                  active: !_allTime,
                  onTap: () => setState(() => _allTime = false),
                ),
                const SizedBox(width: AppSpacing.sm),
                _PeriodChip(
                  label: 'Sepanjang waktu',
                  active: _allTime,
                  onTap: () => setState(() => _allTime = true),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (total == 0) ...[
              Text(
                _allTime
                    ? 'Belum ada lagu yang tercatat.'
                    : 'Belum ada data bulan ini.',
                style: AppTypography.bodyLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Rekap bulanan mulai mencatat sejak fitur ini ada, dan sebuah '
                'lagu dihitung setelah didengar cukup lama.',
                style: AppTypography.bodyMedium,
              ),
            ] else ...[
              Text('$total', style: AppTypography.displayMedium),
              Text('PUTARAN', style: AppTypography.meta),
              const SizedBox(height: AppSpacing.xl),
              _RecapSection(
                label: 'LAGU TERATAS',
                rows: tracks,
                animKey: '$_allTime-tracks',
              ),
              const SizedBox(height: AppSpacing.xl),
              _RecapSection(
                label: 'ARTIS TERATAS',
                rows: artists,
                animKey: '$_allTime-artists',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Row {
  const _Row(this.title, this.subtitle, this.count);
  final String title;
  final String subtitle;
  final int count;
}

/// Satu bagian rekap: podium untuk 3 teratas, daftar untuk sisanya.
class _RecapSection extends StatelessWidget {
  const _RecapSection({
    required this.label,
    required this.rows,
    required this.animKey,
  });

  final String label;
  final List<_Row> rows;
  final String animKey;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTypography.meta),
        const SizedBox(height: AppSpacing.md),
        if (rows.isNotEmpty)
          _Podium(
            key: ValueKey<String>(animKey),
            rows: rows.take(3).toList(),
          ),
        if (rows.length > 3) ...[
          const SizedBox(height: AppSpacing.md),
          for (var i = 3; i < rows.length; i++)
            _RankRow(rank: i + 1, row: rows[i]),
        ],
      ],
    );
  }
}

/// Podium: juara 1 di tengah dan paling tinggi, juara 2 kiri, juara 3 kanan.
/// Balok naik pelan saat pertama tampil.
class _Podium extends StatelessWidget {
  const _Podium({super.key, required this.rows});

  final List<_Row> rows;

  static const _heights = [120.0, 88.0, 64.0];
  static const _slotOrder = [1, 0, 2];

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => SizedBox(
        height: 216,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final slot in _slotOrder)
              Expanded(
                child: slot < rows.length
                    ? _PodiumColumn(
                        rank: slot + 1,
                        row: rows[slot],
                        blockHeight: _heights[slot] * t,
                      )
                    : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }
}

class _PodiumColumn extends StatelessWidget {
  const _PodiumColumn({
    required this.rank,
    required this.row,
    required this.blockHeight,
  });

  final int rank;
  final _Row row;
  final double blockHeight;

  @override
  Widget build(BuildContext context) {
    final first = rank == 1;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            row.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AppTypography.bodyLarge.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (row.subtitle.isNotEmpty)
            Text(
              row.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppTypography.meta.copyWith(fontSize: 11),
            ),
          const SizedBox(height: 2),
          Text('${row.count}x', style: AppTypography.metaStrong),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            height: blockHeight,
            alignment: Alignment.topCenter,
            padding: const EdgeInsets.only(top: 10),
            clipBehavior: Clip.hardEdge,
            decoration: BoxDecoration(
              color: first ? AppColors.ivory : AppColors.subtleSurface,
              border: first ? null : Border.all(color: AppColors.hairline),
            ),
            child: Text(
              '$rank',
              style: AppTypography.displayMedium.copyWith(
                color: first ? AppColors.obsidian : AppColors.secondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({required this.rank, required this.row});

  final int rank;
  final _Row row;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.hairline)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text('$rank', style: AppTypography.metaStrong),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyLarge,
                ),
                if (row.subtitle.isNotEmpty)
                  Text(
                    row.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodyMedium,
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text('${row.count}x', style: AppTypography.metaStrong),
        ],
      ),
    );
  }
}

class _PeriodChip extends StatelessWidget {
  const _PeriodChip({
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
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active ? AppColors.ivory : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Text(
          label,
          style: AppTypography.meta.copyWith(
            fontSize: 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.obsidian : AppColors.secondary,
          ),
        ),
      ),
    );
  }
}
