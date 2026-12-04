import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../data/api/nara_api_client.dart';
import '../../data/mock/mock_data.dart';
import '../../data/models/models.dart';

/// One quiet step: pick at least 3 artists. Skippable at any time.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _minPicks = 3;

  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;

  /// Selected artists, id -> name (kept across searches).
  final Map<String, String> _selected = {};

  List<Artist> _suggested = const [];
  List<Artist>? _searchResults;
  bool _loading = true;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _loadSuggested();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSuggested() async {
    final results = await Future.wait([
      NaraApiClient.fetchChartArtists(country: 'ID'),
      NaraApiClient.fetchChartArtists(country: 'ZZ'),
    ]);
    final seen = <String>{};
    final merged = <Artist>[
      for (final list in results)
        for (final a in list)
          if (seen.add(a.id)) a,
    ];
    if (!mounted) return;
    setState(() {
      _suggested = merged.isNotEmpty ? merged : MockData.artists;
      _loading = false;
    });
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final q = value.trim();
    if (q.isEmpty) {
      setState(() {
        _searchResults = null;
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      final found = await NaraApiClient.searchArtists(q);
      if (!mounted || _searchCtrl.text.trim() != q) return;
      setState(() {
        _searchResults = found;
        _searching = false;
      });
    });
  }

  void _toggle(Artist a) {
    setState(() {
      if (_selected.remove(a.id) == null) _selected[a.id] = a.name;
    });
  }

  void _finish() {
    ref.read(onboardingArtistsProvider.notifier).save(_selected.values);
    ref.read(onboardingDoneProvider.notifier).complete();
    context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    final canContinue = _selected.length >= _minPicks;
    final visible = _searchResults ?? _suggested;
    final remaining = _minPicks - _selected.length;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageMargin,
                AppSpacing.md,
                AppSpacing.sm,
                0,
              ),
              child: Row(
                children: [
                  Text('NARA', style: AppTypography.brand.copyWith(fontSize: 14)),
                  const Spacer(),
                  TextButton(
                    onPressed: _finish,
                    child: Text('LEWATI', style: AppTypography.metaStrong),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageMargin,
                AppSpacing.xl,
                AppSpacing.pageMargin,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Artis yang\nkamu suka?',
                    style: AppTypography.displayLarge.copyWith(fontSize: 38),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Pilih minimal $_minPicks. Ini membantu rekomendasi awal.',
                    style: AppTypography.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _searchCtrl,
                    onChanged: _onQueryChanged,
                    style: AppTypography.bodyLarge.copyWith(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Cari artis',
                      hintStyle: AppTypography.bodyMedium,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        borderSide: BorderSide(color: AppColors.muted),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        borderSide: BorderSide(color: AppColors.muted),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        borderSide: BorderSide(color: AppColors.ivory),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm + 2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Expanded(
              child: _loading || _searching
                  ? const Center(child: CircularProgressIndicator())
                  : visible.isEmpty
                      ? Center(
                          child: Text(
                            'Artis tidak ditemukan.',
                            style: AppTypography.bodyMedium,
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.pageMargin,
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: AppSpacing.md,
                            crossAxisSpacing: AppSpacing.sm,
                            childAspectRatio: 0.78,
                          ),
                          itemCount: visible.length,
                          itemBuilder: (context, i) {
                            final a = visible[i];
                            return _ArtistChoice(
                              artist: a,
                              isSelected: _selected.containsKey(a.id),
                              onTap: () => _toggle(a),
                            );
                          },
                        ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageMargin,
                AppSpacing.md,
                AppSpacing.pageMargin,
                AppSpacing.lg,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: canContinue ? _finish : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.ivory,
                    foregroundColor: AppColors.obsidian,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                    ),
                  ),
                  child: Text(
                    canContinue
                        ? 'Mulai mendengarkan'
                        : 'Pilih $remaining lagi',
                    style: AppTypography.headingMedium.copyWith(
                      fontSize: 15,
                      color: AppColors.obsidian,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistChoice extends StatelessWidget {
  const _ArtistChoice({
    required this.artist,
    required this.isSelected,
    required this.onTap,
  });

  final Artist artist;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final url = artist.imageUrl;
    final hasImage = url != null && url.isNotEmpty;
    return Semantics(
      button: true,
      selected: isSelected,
      label: artist.name,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            AnimatedContainer(
              duration: AppMotion.micro,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? AppColors.ivory : Colors.transparent,
                  width: 2,
                ),
              ),
              child: ClipOval(
                child: SizedBox(
                  width: 76,
                  height: 76,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      hasImage
                          ? Image.network(
                              url,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => _placeholder(),
                            )
                          : _placeholder(),
                      if (isSelected)
                        Container(
                          color: AppColors.obsidian.withValues(alpha: 0.45),
                          child: Icon(Icons.check, color: AppColors.ivory),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              artist.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(
                fontSize: 12,
                color: isSelected ? AppColors.ivory : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder() => Container(
        color: AppColors.muted.withValues(alpha: 0.3),
        alignment: Alignment.center,
        child: Text(
          artist.name.isEmpty ? '?' : artist.name[0].toUpperCase(),
          style: AppTypography.headingMedium,
        ),
      );
}
