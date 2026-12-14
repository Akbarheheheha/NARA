import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';

/// Tampilan satu halaman penuh saat perangkat tidak punya koneksi internet dan
/// data online tidak bisa dimuat. Minimalis: logo NARA, judul, deskripsi, tombol.
/// Warna mengikuti tema aplikasi (terang/gelap).
///
/// [onRetry] harus memeriksa ulang koneksi dan memuat ulang data asli. Widget
/// ini menampilkan loading singkat selama [onRetry] berjalan.
class OfflineStateView extends StatefulWidget {
  const OfflineStateView({super.key, required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  State<OfflineStateView> createState() => _OfflineStateViewState();
}

class _OfflineStateViewState extends State<OfflineStateView> {
  bool _busy = false;

  Future<void> _retry() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Minimal 500ms agar loading terlihat, bukan berkedip.
      await Future.wait<void>([
        widget.onRetry(),
        Future<void>.delayed(const Duration(milliseconds: 500)),
      ]);
    } catch (_) {
      // Tetap di Offline State; pemanggil yang memutuskan tampilan berikutnya.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: ColoredBox(
        color: AppColors.obsidian,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.pageMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/images/nara_logo.png',
                  width: 140,
                  height: 140,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Tidak ada koneksi internet',
                  textAlign: TextAlign.center,
                  style: AppTypography.headingLarge,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Harap aktifkan data atau sambungkan ke Wi-Fi',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyMedium
                      .copyWith(color: AppColors.secondary),
                ),
                const SizedBox(height: AppSpacing.lg),
                OutlinedButton(
                  onPressed: _busy ? null : _retry,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.ivory,
                    disabledForegroundColor: AppColors.ivory,
                    side: BorderSide(color: AppColors.ivory),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    minimumSize: const Size(160, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.sm + 2,
                    ),
                  ),
                  child: _busy
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.ivory,
                          ),
                        )
                      : Text(
                          'Coba kembali',
                          style: AppTypography.headingMedium.copyWith(
                            fontSize: 14,
                            color: AppColors.ivory,
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
