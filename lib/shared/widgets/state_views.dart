import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';

/// Shared layout for empty / error messages: quiet, left-aligned, one action.
class _StateMessage extends StatelessWidget {
  const _StateMessage({
    required this.eyebrow,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String eyebrow;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.pageMargin),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(eyebrow.toUpperCase(), style: AppTypography.meta),
            const SizedBox(height: AppSpacing.sm),
            Text(title, style: AppTypography.headingLarge),
            const SizedBox(height: AppSpacing.sm),
            Text(message, style: AppTypography.bodyMedium),
            if (actionLabel != null) ...[
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.ivory,
                  side: BorderSide(color: AppColors.muted),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.md - 4,
                  ),
                ),
                child: Text(actionLabel!, style: AppTypography.headingMedium.copyWith(fontSize: 14)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => _StateMessage(
        eyebrow: 'Kosong',
        title: title,
        message: message,
        actionLabel: actionLabel,
        onAction: onAction,
      );
}

class ErrorStateView extends StatelessWidget {
  const ErrorStateView({
    super.key,
    this.title = 'Terjadi masalah',
    this.message = 'Konten tidak bisa dimuat. Periksa koneksi lalu coba lagi.',
    this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => _StateMessage(
        eyebrow: 'Error',
        title: title,
        message: message,
        actionLabel: onRetry == null ? null : 'Coba lagi',
        onAction: onRetry,
      );
}

/// Loading placeholder: flat grey blocks with a slow opacity pulse.
/// No spinner, no gradient shimmer.
class LoadingBlocks extends StatefulWidget {
  const LoadingBlocks({super.key, this.rows = 6});

  final int rows;

  @override
  State<LoadingBlocks> createState() => _LoadingBlocksState();
}

class _LoadingBlocksState extends State<LoadingBlocks>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _block(double w, double h) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.artwork),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Memuat',
      child: FadeTransition(
        opacity: Tween<double>(begin: 0.4, end: 1).animate(_controller),
        child: ListView.builder(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.pageMargin,
            vertical: AppSpacing.md,
          ),
          itemCount: widget.rows,
          itemBuilder: (_, _) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Row(
              children: [
                _block(48, 48),
                const SizedBox(width: AppSpacing.md),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _block(160, 12),
                    const SizedBox(height: AppSpacing.sm),
                    _block(100, 10),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Banner tipis di atas halaman ketika koneksi internet terputus di tengah sesi.
class OfflineNoticeBar extends StatelessWidget {
  const OfflineNoticeBar({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.pageMargin,
        AppSpacing.sm,
        AppSpacing.pageMargin,
        AppSpacing.sm,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.artwork),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          Icon(
            Icons.wifi_off_rounded,
            size: 18,
            color: AppColors.secondary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Tidak ada koneksi internet',
              style: AppTypography.bodyMedium.copyWith(color: AppColors.ivory),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Coba lagi',
                style: AppTypography.metaStrong.copyWith(color: AppColors.ivory),
              ),
            ),
        ],
      ),
    );
  }
}
