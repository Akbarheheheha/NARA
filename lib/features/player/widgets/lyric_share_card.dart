import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/api/nara_api_client.dart';
import '../../../data/models/models.dart';
import '../../../shared/widgets/artwork_tile.dart';

/// Sheet pratinjau kartu lirik: pilih 1-4 baris, lalu bagikan sebagai gambar.
/// Warna kartu mengikuti tema aktif lewat AppColors.
Future<void> showLyricShareSheet(
  BuildContext context, {
  required Track track,
  required List<LyricLine> lines,
  required int startIndex,
}) {
  if (lines.isEmpty) return Future<void>.value();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.elevated,
    shape: const RoundedRectangleBorder(),
    builder: (_) => _LyricShareSheet(
      track: track,
      lines: lines,
      startIndex: startIndex,
    ),
  );
}

class _LyricShareSheet extends StatefulWidget {
  const _LyricShareSheet({
    required this.track,
    required this.lines,
    required this.startIndex,
  });

  final Track track;
  final List<LyricLine> lines;
  final int startIndex;

  @override
  State<_LyricShareSheet> createState() => _LyricShareSheetState();
}

class _LyricShareSheetState extends State<_LyricShareSheet> {
  final GlobalKey _boundaryKey = GlobalKey();
  late int _start =
      widget.startIndex.clamp(0, widget.lines.length - 1).toInt();
  int _count = 2;
  bool _sharing = false;

  /// Baris terpilih; baris kosong (jeda instrumental) dilewati.
  List<String> get _texts => [
        for (final l in widget.lines.skip(_start).take(_count))
          if (l.text.trim().isNotEmpty) l.text.trim(),
      ];

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final boundary = _boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('Kartu belum siap');
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Gagal membuat gambar');
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/nara_lyric_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: '${widget.track.title} - ${widget.track.artist}',
        ),
      );
    } catch (_) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Kartu lirik gagal dibuat.')),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cardW = math.min(320.0, MediaQuery.sizeOf(context).width - 48);
    final texts = _texts;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Kartu lirik', style: AppTypography.headingLarge),
            const SizedBox(height: 16),
            RepaintBoundary(
              key: _boundaryKey,
              child: _LyricCard(
                track: widget.track,
                texts: texts,
                width: cardW,
              ),
            ),
            const SizedBox(height: 16),
            Text('Jumlah baris', style: AppTypography.meta),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var n = 1; n <= 4; n++)
                  _CountChip(
                    label: '$n',
                    active: n == _count,
                    onTap: () => setState(() => _count = n),
                  ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Baris sebelumnya',
                  onPressed:
                      _start > 0 ? () => setState(() => _start--) : null,
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                ),
                Text('Geser baris', style: AppTypography.meta),
                IconButton(
                  tooltip: 'Baris berikutnya',
                  onPressed: _start < widget.lines.length - 1
                      ? () => setState(() => _start++)
                      : null,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: texts.isEmpty || _sharing ? null : _share,
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: Text(_sharing ? 'Menyiapkanâ€¦' : 'Bagikan'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.ivory,
                  foregroundColor: AppColors.obsidian,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kartu 4:5 yang ditangkap jadi gambar. Semua warna dari AppColors,
/// jadi otomatis ikut mode terang atau gelap.
class _LyricCard extends StatelessWidget {
  const _LyricCard({
    required this.track,
    required this.texts,
    required this.width,
  });

  final Track track;
  final List<String> texts;
  final double width;

  @override
  Widget build(BuildContext context) {
    const pad = 28.0;
    return Container(
      width: width,
      height: width * 1.25,
      padding: const EdgeInsets.all(pad),
      decoration: BoxDecoration(
        color: AppColors.obsidian,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ArtworkTile(
                label: track.title,
                url: track.artworkUrl,
                size: 48,
                radius: 4,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyLarge.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.ivory,
                      ),
                    ),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: width - pad * 2,
                  child: Text(
                    texts.join('\n'),
                    style: AppTypography.displayMedium.copyWith(
                      fontSize: 24,
                      height: 1.35,
                      color: AppColors.ivory,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Text(
            'NARA',
            style: AppTypography.meta.copyWith(
              fontSize: 11,
              letterSpacing: 4,
              fontWeight: FontWeight.w700,
              color: AppColors.secondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? AppColors.ivory : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AppColors.hairline),
          ),
          child: Text(
            label,
            style: AppTypography.meta.copyWith(
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? AppColors.obsidian : AppColors.secondary,
            ),
          ),
        ),
      ),
    );
  }
}
