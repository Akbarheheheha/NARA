import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import 'widget_bridge.dart';

/// Ukuran widget yang didukung, dipakai untuk membatasi jumlah aksi.
/// 2x1 = 2 aksi, 2x2 = 4 aksi, 4x2 = 6 aksi (ditentukan launcher dari ukuran).
const int _kMaxActions = 6;

/// Pengaturan widget NARA Quick Actions: pilih aksi dan urutan per widget.
Future<void> showWidgetSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.elevated,
    shape: const RoundedRectangleBorder(),
    builder: (_) => const _WidgetSettingsSheet(),
  );
}

class _WidgetSettingsSheet extends ConsumerStatefulWidget {
  const _WidgetSettingsSheet();

  @override
  ConsumerState<_WidgetSettingsSheet> createState() =>
      _WidgetSettingsSheetState();
}

class _WidgetSettingsSheetState extends ConsumerState<_WidgetSettingsSheet> {
  List<InstalledWidget>? _widgets;
  int? _selectedId;
  List<NaraWidgetAction> _draft = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await WidgetBridge.listWidgets();
    if (!mounted) return;
    setState(() {
      _widgets = list;
      if (list.isNotEmpty) _select(list.first);
    });
  }

  void _select(InstalledWidget w) {
    _selectedId = w.id;
    _draft = List.of(w.actions);
  }

  Future<void> _commit() async {
    final id = _selectedId;
    if (id == null) return;
    await WidgetBridge.setActions(id, _draft);
    final idx = _widgets?.indexWhere((w) => w.id == id) ?? -1;
    if (idx >= 0 && mounted) {
      setState(() {
        _widgets = [
          for (final w in _widgets!)
            if (w.id == id)
              InstalledWidget(id: id, actions: List.of(_draft))
            else
              w,
        ];
      });
    }
  }

  void _toggle(NaraWidgetAction a) {
    final next = List.of(_draft);
    if (next.contains(a)) {
      if (next.length == 1) {
        _snack('Minimal satu aksi harus aktif.');
        return;
      }
      next.remove(a);
    } else {
      if (next.length >= _kMaxActions) {
        _snack('Maksimal $_kMaxActions aksi per widget.');
        return;
      }
      next.add(a);
    }
    setState(() => _draft = next);
    _commit();
  }

  void _reorder(int oldIndex, int newIndex) {
    final next = List.of(_draft);
    if (newIndex > oldIndex) newIndex -= 1;
    next.insert(newIndex, next.removeAt(oldIndex));
    setState(() => _draft = next);
    _commit();
  }

  void _snack(String msg) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(themeModeProvider);
    final widgets = _widgets;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottom + AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pageMargin,
              AppSpacing.lg,
              AppSpacing.pageMargin,
              AppSpacing.xs,
            ),
            child: Text('Widget NARA', style: AppTypography.headingLarge),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.pageMargin,
            ),
            child: Text(
              'Pilih aksi dan urutannya. Jumlah aksi yang tampil mengikuti '
              'ukuran widget: 2Ã—1 dua aksi, 2Ã—2 empat aksi, 4Ã—2 enam aksi.',
              style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (widgets == null)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.xl),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (widgets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.pageMargin,
                vertical: AppSpacing.lg,
              ),
              child: Text(
                'Belum ada widget terpasang. Tekan lama layar utama, pilih '
                'Widget, lalu tambahkan NARA Quick Actions. Setelah itu '
                'buka lagi pengaturan ini.',
                style: AppTypography.bodyLarge.copyWith(
                  color: AppColors.secondary,
                ),
              ),
            )
          else ...[
            if (widgets.length > 1) _widgetPicker(widgets),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageMargin,
                AppSpacing.sm,
                AppSpacing.pageMargin,
                AppSpacing.xs,
              ),
              child: Text('URUTAN AKSI', style: AppTypography.meta),
            ),
            Flexible(
              child: ReorderableListView(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                physics: const ClampingScrollPhysics(),
                onReorder: _reorder,
                children: [
                  for (var i = 0; i < _draft.length; i++)
                    _row(
                      key: ValueKey(_draft[i].id),
                      action: _draft[i],
                      active: true,
                      index: i,
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageMargin,
                AppSpacing.md,
                AppSpacing.pageMargin,
                AppSpacing.xs,
              ),
              child: Text('TERSEDIA', style: AppTypography.meta),
            ),
            for (final a in NaraWidgetAction.values)
              if (!_draft.contains(a))
                _row(key: ValueKey('off-${a.id}'), action: a, active: false),
          ],
        ],
      ),
    );
  }

  Widget _widgetPicker(List<InstalledWidget> widgets) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: AppSpacing.pageInsets,
        itemCount: widgets.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.lg),
        itemBuilder: (_, i) {
          final w = widgets[i];
          final selected = w.id == _selectedId;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _select(w)),
            child: Center(
              child: Text(
                'Widget ${i + 1}',
                style: AppTypography.headingMedium.copyWith(
                  fontSize: 15,
                  color: selected ? AppColors.ivory : AppColors.muted,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _row({
    required Key key,
    required NaraWidgetAction action,
    required bool active,
    int? index,
  }) {
    return InkWell(
      key: key,
      onTap: () => _toggle(action),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.pageMargin,
          vertical: AppSpacing.md - 4,
        ),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.hairline)),
        ),
        child: Row(
          children: [
            Icon(
              active
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 20,
              color: active ? AppColors.ivory : AppColors.muted,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                action.label,
                style: AppTypography.bodyLarge.copyWith(
                  color: active ? AppColors.ivory : AppColors.secondary,
                ),
              ),
            ),
            if (active && index != null)
              ReorderableDragStartListener(
                index: index,
                child: Icon(
                  Icons.drag_handle_rounded,
                  size: 20,
                  color: AppColors.muted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
