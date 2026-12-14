import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/widgets/artwork_tile.dart';
import '../../shared/widgets/section_header.dart';
import '../widget/widget_settings_sheet.dart';
import 'recap_sheet.dart';

/// Ruang tambahan di bawah konten Profil agar tidak tertutup bottom nav
/// mengambang (68px + padding) dan mini player dock.
const double _kFooterClearance = 120;

/// Profile & Settings. Plain rows, label left, value right (mono).
/// Audio Quality and Appearance (Light Luxury Editorial vs Dark Mode) are functional.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  static const List<String> _qualities = [
    'Otomatis',
    'Rendah',
    'Normal',
    'Tinggi',
    'Lossless',
  ];

  String _quality = 'Otomatis';

  void _comingSoon(String name) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$name tersedia di pembaruan berikutnya.'),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _pickAppearance() async {
    final currentMode = ref.read(themeModeProvider);
    final picked = await showModalBottomSheet<ThemeMode>(
      context: context,
      backgroundColor: AppColors.elevated,
      shape: const RoundedRectangleBorder(),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageMargin,
                AppSpacing.lg,
                AppSpacing.pageMargin,
                AppSpacing.sm,
              ),
              child: Text('Tampilan', style: AppTypography.headingLarge),
            ),
            for (final entry in const [
              (ThemeMode.dark, 'Gelap'),
              (ThemeMode.light, 'Terang'),
            ])
              InkWell(
                onTap: () => Navigator.of(ctx).pop(entry.$1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.pageMargin,
                    vertical: AppSpacing.md,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          entry.$2,
                          style: AppTypography.bodyLarge.copyWith(
                            color: entry.$1 == currentMode
                                ? AppColors.ivory
                                : AppColors.secondary,
                          ),
                        ),
                      ),
                      if (entry.$1 == currentMode)
                        Icon(Icons.check, size: 18, color: AppColors.ivory),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      ref.read(themeModeProvider.notifier).setMode(picked);
    }
  }

  Future<void> _pickBackground() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.elevated,
      shape: const RoundedRectangleBorder(),
      builder: (ctx) => Consumer(
        builder: (ctx, modalRef, _) {
          final bgState = modalRef.watch(appBackgroundProvider);
          final hasBg = bgState.hasCustomBackground;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageMargin,
                AppSpacing.lg,
                AppSpacing.pageMargin,
                AppSpacing.lg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Latar belakang', style: AppTypography.headingLarge),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Pilih foto dari galeri untuk dijadikan latar belakang NARA.',
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.muted,
                    ),
                  ),
                  if (hasBg) ...[
                    const SizedBox(height: AppSpacing.md),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        height: 110,
                        width: double.infinity,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.file(
                              File(bgState.imagePath!),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                            ColoredBox(
                              color: AppColors.obsidian.withValues(
                                alpha: bgState.overlayOpacity,
                              ),
                            ),
                            Center(
                              child: Text(
                                'Pratinjau teks NARA',
                                style: AppTypography.headingMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Overlay keterbacaan',
                          style: AppTypography.bodyMedium,
                        ),
                        Text(
                          '${(bgState.overlayOpacity * 100).round()}%',
                          style: AppTypography.meta,
                        ),
                      ],
                    ),
                    Slider(
                      value: bgState.overlayOpacity.clamp(0.40, 0.85),
                      min: 0.40,
                      max: 0.85,
                      activeColor: AppColors.ivory,
                      inactiveColor: AppColors.hairline,
                      onChanged: (v) => modalRef
                          .read(appBackgroundProvider.notifier)
                          .setOverlayOpacity(v),
                    ),
                  ] else
                    const SizedBox(height: AppSpacing.lg),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final ok = await modalRef
                            .read(appBackgroundProvider.notifier)
                            .pickFromGallery();
                        if (ok && mounted) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Latar belakang & mode tampilan disesuaikan.',
                                ),
                                duration: Duration(seconds: 2),
                              ),
                            );
                        }
                      },
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: Text(
                        hasBg ? 'Ganti foto dari galeri' : 'Pilih foto dari galeri',
                      ),
                    ),
                  ),
                  if (hasBg) ...[
                    const SizedBox(height: AppSpacing.sm),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await modalRef
                              .read(appBackgroundProvider.notifier)
                              .reset();
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        icon: const Icon(Icons.restore_rounded, size: 18),
                        label: const Text('Kembalikan ke latar bawaan'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _pickQuality() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.elevated,
      shape: const RoundedRectangleBorder(),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageMargin,
                AppSpacing.lg,
                AppSpacing.pageMargin,
                AppSpacing.sm,
              ),
              child: Text('Kualitas audio', style: AppTypography.headingLarge),
            ),
            for (final q in _qualities)
              InkWell(
                onTap: () => Navigator.of(ctx).pop(q),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.pageMargin,
                    vertical: AppSpacing.md,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          q,
                          style: AppTypography.bodyLarge.copyWith(
                            color: q == _quality
                                ? AppColors.ivory
                                : AppColors.secondary,
                          ),
                        ),
                      ),
                      if (q == _quality)
                        Icon(Icons.check, size: 18, color: AppColors.ivory),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _quality = picked);
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final bgState = ref.watch(appBackgroundProvider);
    final isDark = themeMode == ThemeMode.dark;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.only(
          // Ruang untuk bottom nav mengambang + mini player dock, agar teks footer versi
          bottom: MediaQuery.paddingOf(context).bottom +
              AppSpacing.md +
              _kFooterClearance,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pageMargin,
              AppSpacing.md,
              AppSpacing.pageMargin,
              0,
            ),
            child: Row(
              children: [
                const ArtworkTile(
                  label: 'Akbar',
                  size: 72,
                  radius: AppRadius.pill,
                ),
                const SizedBox(width: AppSpacing.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Akbar', style: AppTypography.displayMedium),
                      const SizedBox(height: AppSpacing.xs),
                      Text('PENGGUNA LOKAL', style: AppTypography.meta),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SectionHeader(title: 'Statistik'),
          _SettingRow(
            title: 'Rekap NARA',
            value: '',
            onTap: () => showRecapSheet(context),
          ),
          const SectionHeader(title: 'Pemutaran'),
          _SettingRow(
            title: 'Kualitas audio',
            value: _quality,
            onTap: _pickQuality,
          ),
          _SettingRow(
            title: 'Equalizer',
            value: 'Mati',
            onTap: () => _comingSoon('Equalizer'),
          ),
          const SectionHeader(title: 'Preferensi'),
          _SettingRow(
            title: 'Bahasa',
            value: 'Indonesia',
            onTap: () => _comingSoon('Pilihan bahasa'),
          ),
          _SettingRow(
            title: 'Tampilan',
            value: isDark ? 'Gelap' : 'Terang',
            onTap: _pickAppearance,
          ),
          _SettingRow(
            title: 'Latar belakang',
            value: bgState.hasCustomBackground ? 'Foto kustom' : 'Bawaan',
            onTap: _pickBackground,
          ),
          _SettingRow(
            title: 'Widget Layar Utama',
            value: '',
            onTap: () => showWidgetSettingsSheet(context),
          ),
          const SectionHeader(title: 'Penyimpanan'),
          _SettingRow(
            title: 'Pengaturan unduhan',
            value: 'Wi-Fi saja',
            onTap: () => _comingSoon('Pengaturan unduhan'),
          ),
          _SettingRow(
            title: 'Kelola penyimpanan',
            value: '',
            onTap: () => _comingSoon('Kelola penyimpanan'),
          ),
          const SectionHeader(title: 'Akun'),
          _SettingRow(
            title: 'Pengaturan akun',
            value: '',
            showDivider: false,
            onTap: () => _comingSoon('Pengaturan akun'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pageMargin,
              AppSpacing.xl,
              AppSpacing.pageMargin,
              0,
            ),
            child: Text('NARA  ·  v1.0.0', style: AppTypography.meta),
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.title,
    required this.value,
    required this.onTap,
    this.showDivider = true,
  });

  final String title;
  final String value;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: value.isEmpty ? title : '$title, $value',
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.pageMargin,
            vertical: AppSpacing.md,
          ),
          decoration: BoxDecoration(
            border: showDivider
                ? Border(bottom: BorderSide(color: AppColors.hairline))
                : null,
          ),
          child: Row(
            children: [
              Expanded(child: Text(title, style: AppTypography.bodyLarge)),
              if (value.isNotEmpty)
                Text(value.toUpperCase(), style: AppTypography.metaStrong),
              const SizedBox(width: AppSpacing.sm),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
