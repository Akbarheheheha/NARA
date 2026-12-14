import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/app_state.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/api/nara_api_client.dart';
import '../../../data/models/models.dart';
import '../../../shared/widgets/artwork_tile.dart';
import '../../player/now_playing_screen.dart';

enum _RecognizePhase {
  listening,
  matching,
  matched,
  notFound,
  error,
}

/// Bottom sheet for recording 8 seconds of ambient music and identifying it
/// via the NARA backend `audfprint` endpoint.
Future<void> showRecognizeSongSheet(
  BuildContext context, {
  ValueChanged<String>? onFallbackSearch,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _RecognizeSongSheet(onFallbackSearch: onFallbackSearch),
  );
}

class _RecognizeSongSheet extends ConsumerStatefulWidget {
  const _RecognizeSongSheet({this.onFallbackSearch});

  final ValueChanged<String>? onFallbackSearch;

  @override
  ConsumerState<_RecognizeSongSheet> createState() =>
      _RecognizeSongSheetState();
}

class _RecognizeSongSheetState extends ConsumerState<_RecognizeSongSheet>
    with SingleTickerProviderStateMixin {
  static const MethodChannel _recorder = MethodChannel(
    'com.vibeplay.apk_musik/audio_recorder',
  );
  static const int _recordDurationSeconds = 8;

  late final AnimationController _pulseController;
  Timer? _countdownTimer;
  _RecognizePhase _phase = _RecognizePhase.listening;
  int _secondsLeft = _recordDurationSeconds;
  RecognizeResult? _result;
  String? _statusMessage;
  bool _stoppedManually = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
    _startListening();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _pulseController.dispose();
    if (_phase == _RecognizePhase.listening) {
      _recorder.invokeMethod<void>('cancelRecording').catchError((_) {});
    }
    super.dispose();
  }

  Future<void> _startListening() async {
    _countdownTimer?.cancel();
    _stoppedManually = false;
    setState(() {
      _phase = _RecognizePhase.listening;
      _secondsLeft = _recordDurationSeconds;
      _result = null;
      _statusMessage = null;
    });

    // Pause active playback so the microphone listens cleanly to ambient audio.
    final playerState = ref.read(playerProvider);
    if (playerState.isPlaying) {
      await ref.read(playerProvider.notifier).toggle();
    }

    bool started = false;
    try {
      started = await _recorder.invokeMethod<bool>('startRecording') ?? false;
    } catch (_) {
      started = false;
    }

    if (!mounted) return;
    if (!started) {
      setState(() {
        _phase = _RecognizePhase.error;
        _statusMessage =
            'Izin mikrofon ditolak atau perangkat audio tidak tersedia.';
      });
      return;
    }

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        _finishRecordingAndRecognize();
      } else {
        setState(() => _secondsLeft -= 1);
      }
    });
  }

  Future<void> _finishRecordingAndRecognize() async {
    if (_stoppedManually || _phase != _RecognizePhase.listening) return;
    _stoppedManually = true;
    _countdownTimer?.cancel();

    setState(() {
      _phase = _RecognizePhase.matching;
      _statusMessage = 'Mencocokkan sidik jari audio...';
    });

    String? wavPath;
    try {
      wavPath = await _recorder.invokeMethod<String>('stopRecording');
    } catch (_) {
      wavPath = null;
    }

    if (!mounted) return;
    if (wavPath == null || wavPath.isEmpty) {
      setState(() {
        _phase = _RecognizePhase.error;
        _statusMessage = 'Gagal menyimpan rekaman audio dari mikrofon.';
      });
      return;
    }

    final file = File(wavPath);
    final res = await NaraApiClient.recognizeAudio(file);
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}

    if (!mounted) return;
    if (res == null) {
      setState(() {
        _phase = _RecognizePhase.error;
        _statusMessage =
            'Tidak dapat terhubung ke server NARA. Pastikan backend berjalan.';
      });
      return;
    }

    if (res.matched) {
      setState(() {
        _phase = _RecognizePhase.matched;
        _result = res;
      });
    } else {
      setState(() {
        _phase = _RecognizePhase.notFound;
        _result = res;
        _statusMessage =
            res.message ?? 'Lagu belum dikenali dari rekaman suara.';
      });
    }
  }

  void _playMatchedTrack(Track track) {
    Navigator.of(context).pop();
    ref.read(playerProvider.notifier).playCustomQueue([track], 0);
    showNowPlayingSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.pageMargin,
        AppSpacing.lg,
        AppSpacing.pageMargin,
        AppSpacing.xl + bottomInset,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.hairline,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Kenali Lagu', style: AppTypography.headingLarge),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _subtitleForPhase(),
            textAlign: TextAlign.center,
            style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
          ),
          const SizedBox(height: AppSpacing.xl),
          _buildPhaseBody(),
        ],
      ),
    );
  }

  String _subtitleForPhase() {
    switch (_phase) {
      case _RecognizePhase.listening:
        return 'Dekatkan HP ke speaker yang sedang memutar musik ($_secondsLeft dtk)';
      case _RecognizePhase.matching:
        return 'Menganalisis potongan suara di server NARA...';
      case _RecognizePhase.matched:
        return 'Lagu berhasil dikenali';
      case _RecognizePhase.notFound:
        return 'Belum ditemukan kecocokan';
      case _RecognizePhase.error:
        return 'Terjadi kendala saat mengenali lagu';
    }
  }

  Widget _buildPhaseBody() {
    switch (_phase) {
      case _RecognizePhase.listening:
        final elapsed = _recordDurationSeconds - _secondsLeft;
        return Column(
          children: [
            AnimatedBuilder(
              animation: _pulseController,
              builder: (_, child) {
                final scale = 1.0 + (_pulseController.value * 0.14);
                return Transform.scale(scale: scale, child: child);
              },
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.ivory.withValues(alpha: 0.12),
                  border: Border.all(
                    color: AppColors.ivory.withValues(alpha: 0.45),
                    width: 1.5,
                  ),
                ),
                child: Icon(
                  Icons.graphic_eq_rounded,
                  size: 42,
                  color: AppColors.ivory,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: () {
                    _recorder
                        .invokeMethod<void>('cancelRecording')
                        .catchError((_) {});
                    Navigator.of(context).pop();
                  },
                  child: const Text('Batal'),
                ),
                const SizedBox(width: AppSpacing.md),
                FilledButton(
                  onPressed: elapsed >= 3 ? _finishRecordingAndRecognize : null,
                  child: Text(
                    elapsed >= 3
                        ? 'Kenali Sekarang'
                        : 'Mendengarkan...',
                  ),
                ),
              ],
            ),
          ],
        );

      case _RecognizePhase.matching:
        return Column(
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: AppColors.ivory,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              _statusMessage ?? 'Memproses...',
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.secondary,
              ),
            ),
          ],
        );

      case _RecognizePhase.matched:
        final res = _result!;
        final track = res.track;
        final displayTitle = track?.title ?? res.title ?? 'Judul Tidak Diketahui';
        final displayArtist =
            track?.artist ?? res.artist ?? 'Artis Tidak Diketahui';
        return Column(
          children: [
            Row(
              children: [
                ArtworkTile(
                  label: displayTitle,
                  url: track?.artworkUrl,
                  size: 72,
                  radius: 12,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.headingMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        displayArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyMedium.copyWith(
                          color: AppColors.secondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Skor cocok: ${res.score} • ${res.elapsedSec.toStringAsFixed(2)} dtk',
                        style: AppTypography.meta.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _startListening,
                    child: const Text('Dengar Lagi'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      if (track != null) {
                        _playMatchedTrack(track);
                      } else {
                        final q = '$displayTitle $displayArtist'.trim();
                        Navigator.of(context).pop();
                        widget.onFallbackSearch?.call(q);
                      }
                    },
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(
                      track != null ? 'Putar di NARA' : 'Cari di NARA',
                    ),
                  ),
                ),
              ],
            ),
          ],
        );

      case _RecognizePhase.notFound:
      case _RecognizePhase.error:
        return Column(
          children: [
            Icon(
              _phase == _RecognizePhase.notFound
                  ? Icons.music_off_rounded
                  : Icons.error_outline_rounded,
              size: 44,
              color: AppColors.muted,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              _statusMessage ?? 'Tidak berhasil mengenali lagu.',
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.secondary,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Tutup'),
                ),
                const SizedBox(width: AppSpacing.md),
                FilledButton.icon(
                  onPressed: _startListening,
                  icon: const Icon(Icons.mic_rounded, size: 18),
                  label: const Text('Coba Lagi'),
                ),
              ],
            ),
          ],
        );
    }
  }
}
