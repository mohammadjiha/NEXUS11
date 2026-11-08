import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../data/machines_repository.dart';
import '../models/machine_models.dart';

const _kMuscles = [
  'Chest', 'Back', 'Shoulders', 'Legs', 'Biceps', 'Triceps', 'Traps',
  'Forearms', 'Abs',
];

/// Super admin: the NEXUS machine library — the types every gym picks from,
/// their muscles, the exercise words that find their exercises, and the
/// default how-to and video.
class SaMachineTypesScreen extends ConsumerWidget {
  const SaMachineTypesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final types = [
      ...?ref.watch(machineTypesProvider).asData?.value,
    ]..sort((a, b) => a.ar.compareTo(b.ar));
    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        elevation: 0,
        foregroundColor: Ax.ink,
        title: Text(L.t('Machine library', 'مكتبة الأجهزة'),
            style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Ax.orange,
        onPressed: () => _edit(context, ref, null),
        icon: const AppGlyph(PhosphorIconsDuotone.plus, color: Ax.onOrange),
        label: Text(L.t('New type', 'نوع جديد'),
            style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w900,
                color: Ax.onOrange)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 12.h),
        children: [
          Text(
            L.t('The types clubs pick from when they add their machines. Changes here reach every club.', 'الأنواع اللي بتختار منها الأندية لما تضيف أجهزتها. التعديل هون بيوصل لكل الأندية.'),
            style: TextStyle(fontSize: 13.sp, color: Ax.muted, height: 1.4),
          ),
          SizedBox(height: 1.4.h),
          for (final t in types)
            Card(
              elevation: 0,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(3.w),
                side: const BorderSide(color: Ax.line),
              ),
              child: ListTile(
                title: Text(t.ar,
                    style: TextStyle(
                        fontSize: 14.5.sp, fontWeight: FontWeight.w800)),
                subtitle: Text(
                  '${t.en} · ${t.muscles.join(', ')}',
                  style: TextStyle(fontSize: 12.sp, color: Ax.muted),
                ),
                trailing: const AppGlyph(PhosphorIconsDuotone.pencilSimple),
                onTap: () => _edit(context, ref, t),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, MachineType? t) async {
    final en = TextEditingController(text: t?.en ?? '');
    final ar = TextEditingController(text: t?.ar ?? '');
    final eq = TextEditingController(text: t?.equipment ?? 'machine');
    final hints = TextEditingController(text: t?.hints.join(', ') ?? '');
    final howAr = TextEditingController(text: t?.howToAr ?? '');
    final howEn = TextEditingController(text: t?.howToEn ?? '');
    final video = TextEditingController(text: t?.videoUrl ?? '');
    final muscles = {...?t?.muscles};
    Widget field(TextEditingController c, String label, {int lines = 1}) =>
        Padding(
          padding: EdgeInsets.only(bottom: 1.2.h),
          child: TextField(
            controller: c,
            maxLines: lines,
            decoration: InputDecoration(
              labelText: label,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.w)),
            ),
          ),
        );
    final result = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t == null ? L.t('New machine type', 'نوع جهاز جديد') : t.ar,
                    style: TextStyle(
                        fontSize: 17.sp, fontWeight: FontWeight.w900)),
                SizedBox(height: 1.4.h),
                field(ar, L.t('Arabic name', 'الاسم بالعربي')),
                field(en, L.t('English name', 'الاسم بالإنجليزي')),
                field(eq, L.t('Equipment in the library (machine, cable, smith machine…)', 'المعدّات بالمكتبة (machine, cable, smith machine…)')),
                Wrap(
                  spacing: 2.w,
                  children: [
                    for (final m in _kMuscles)
                      FilterChip(
                        label: Text(m),
                        selected: muscles.contains(m),
                        onSelected: (v) => setS(
                            () => v ? muscles.add(m) : muscles.remove(m)),
                      ),
                  ],
                ),
                SizedBox(height: 1.2.h),
                field(hints,
                    L.t('Its exercise keywords in the library, comma separated (leg press, hack squat)', 'كلمات تمارينه بالمكتبة، مفصولة بفاصلة (leg press, hack squat)')),
                field(howAr, L.t('How to use it (Arabic)', 'طريقة الاستخدام بالعربي'), lines: 3),
                field(howEn, L.t('How to use it (English)', 'طريقة الاستخدام بالإنجليزي'), lines: 3),
                field(video, L.t('Video link', 'رابط فيديو')),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Ax.orange),
                  onPressed: () => Navigator.pop(ctx, 'save'),
                  child: Text(L.t('Save', 'حفظ'),
                      style: const TextStyle(color: Ax.onOrange)),
                ),
                if (t != null)
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, 'hide'),
                    child: Text(L.t('Hide from the library', 'إخفاء من المكتبة'),
                        style: const TextStyle(color: Ax.danger)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    final repo = ref.read(machinesRepositoryProvider);
    try {
      if (result == 'hide' && t != null) {
        await repo.hideType(t.id);
      } else if (result == 'save') {
        final id = t?.id ??
            en.text
                .trim()
                .toLowerCase()
                .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
                .replaceAll(RegExp(r'^_+|_+$'), '');
        if (id.isEmpty || ar.text.trim().isEmpty) {
          if (context.mounted) {
            AppSnackbar.warning(context, L.t('An Arabic and an English name are required', 'لازم اسم عربي وإنجليزي'));
          }
          return;
        }
        await repo.saveType(MachineType(
          id: id,
          en: en.text.trim(),
          ar: ar.text.trim(),
          equipment: eq.text.trim().toLowerCase(),
          muscles: muscles.toList(),
          hints: [
            for (final h in hints.text.split(','))
              if (h.trim().isNotEmpty) h.trim().toLowerCase(),
          ],
          howToAr: howAr.text.trim(),
          howToEn: howEn.text.trim(),
          videoUrl: video.text.trim(),
        ));
        if (context.mounted) AppSnackbar.success(context, L.t('Saved', 'انحفظ'));
      }
    } catch (caught) {
      logIgnoredError(caught, 'machines.sa_machine_types_screen');
      if (context.mounted) AppSnackbar.error(context, L.t('Not saved', 'ما انحفظ'));
    }
  }
}
