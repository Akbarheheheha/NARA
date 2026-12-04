import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/widgets/artwork_tile.dart';
import '../../shared/widgets/section_header.dart';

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
