import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../data/super_admin_repository.dart';
import 'sa_ui.dart';

/// Rebuilds every player's trophies from their own history with the current
/// rules (superAdminRecomputeTrophies). Preview first — it writes nothing —
/// then apply.
class SaTrophyRecomputeSheet extends StatefulWidget {
  const SaTrophyRecomputeSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        builder: (_) => const SaTrophyRecomputeSheet(),
      );

  @override
  State<SaTrophyRecomputeSheet> createState() => _SaTrophyRecomputeSheetState();
}

class _SaTrophyRecomputeSheetState extends State<SaTrophyRecomputeSheet> {
  bool _busy = false;
  Map<String, dynamic>? _result;

  Future<void> _run({required bool dryRun}) async {
    if (!dryRun) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(L.t('Apply the new calculation?', 'تطبيق الحساب الجديد؟')),
          content: Text(
            L.t("Every player's trophies will be rewritten from their logged workouts under the new rules. There's no undo.", 'كؤوس كل اللاعبين رح تنكتب من جديد حسب تمارينهم المسجّلة '
            'وبالقواعد الجديدة. ما في رجوع عنها.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L.t('Cancel', 'إلغاء')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(L.t('Apply', 'طبّق')),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    setState(() => _busy = true);
    try {
      final res = await saRead(context, superAdminRepositoryProvider).callFunction(
            'superAdminRecomputeTrophies',
            {'dryRun': dryRun},
            const Duration(minutes: 9),
          );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _result = res;
      });
      if (!dryRun) AppSnackbar.success(context, L.t('Done — trophies recalculated', 'تم — الكؤوس انحسبت من جديد'));
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppSnackbar.error(context, e.message ?? L.t('Something went wrong', 'صار خطأ'));
    } catch (caught) {
      logIgnoredError(caught, 'super_admin.sa_trophy_recompute_sheet');
      if (!mounted) return;
      setState(() => _busy = false);
      AppSnackbar.error(context, L.t('Something went wrong', 'صار خطأ'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final top = (r?['top'] as List?)?.cast<Map<dynamic, dynamic>>() ?? const <Map<dynamic, dynamic>>[];

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 2.h),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: 80.h),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(L.t('Recalculate trophies', 'إعادة حساب الكؤوس'), style: Ax.title),
                SizedBox(height: 0.8.h),
                Text(
                  L.t("Recalculates every player's trophies from their logged workouts and nutrition days under the new rules: one workout a day (15 minutes and 6 rounds) = 10, +5 if finished, a real personal record +5 (max 2), 3 workouts a week +10, and a nutrition day +5. The preview changes nothing.", 'بيعيد حساب كؤوس كل لاعب من تمارينه وأيام تغذيته المسجّلة '
                  'بالقواعد الجديدة: تمرين واحد باليوم (١٥ دقيقة و٦ جولات) = ١٠ '
                  '+٥ إذا خلّصه، رقم قياسي حقيقي +٥ (أقصى ٢)، ٣ تمارين '
                  'بالأسبوع +١٠، ويوم تغذية +٥. المعاينة ما بتغيّر شي.'),
                  style: Ax.caption.copyWith(height: 1.6),
                ),
                SizedBox(height: 2.h),
                if (r != null) ...[
                  Container(
                    padding: EdgeInsets.all(4.w),
                    decoration: BoxDecoration(
                      color: Ax.fill,
                      borderRadius: BorderRadius.circular(4.w),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r['dryRun'] == true ? L.t('Preview (nothing written)', 'معاينة (ما انكتب شي)') : L.t('Applied', 'تم التطبيق'),
                          style: Ax.heading.copyWith(
                            color: r['dryRun'] == true ? Ax.orangeText : Ax.goodText,
                          ),
                        ),
                        SizedBox(height: 1.h),
                        _kv(L.t('Players', 'اللاعبين'), '${r['players']}'),
                        _kv(L.t('Balance will change', 'رح يتغيّر رصيدهم'), '${r['changed']}'),
                        _kv(L.t('Total trophies before', 'مجموع الكؤوس قبل'), '${r['beforeTotal']}'),
                        _kv(L.t('Total trophies after', 'مجموع الكؤوس بعد'), '${r['afterTotal']}'),
                        if (top.isNotEmpty) ...[
                          SizedBox(height: 1.2.h),
                          Text(L.t('Biggest changes', 'أكبر التغييرات'), style: Ax.caption),
                          SizedBox(height: 0.6.h),
                          for (final c in top)
                            _kv(
                              '${c['name']}',
                              '${c['before']} ← ${c['after']}',
                            ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(height: 2.h),
                ],
                if (_busy)
                  const Center(child: CircularProgressIndicator(color: Ax.orange))
                else ...[
                  OutlinedButton(
                    onPressed: () => _run(dryRun: true),
                    child: Text(L.t('Preview', 'معاينة')),
                  ),
                  SizedBox(height: 1.h),
                  FilledButton(
                    onPressed:
                        r != null && r['dryRun'] == true ? () => _run(dryRun: false) : null,
                    style: FilledButton.styleFrom(backgroundColor: Ax.orange),
                    child: Text(
                      r != null && r['dryRun'] == true
                          ? L.t('Apply to everyone', 'طبّق على الكل')
                          : L.t('Run a preview first', 'اعمل معاينة أول'),
                      style: const TextStyle(color: Ax.onOrange),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: EdgeInsets.symmetric(vertical: 0.3.h),
        child: Row(
          children: [
            Expanded(
              child: Text(
                k,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Ax.body,
              ),
            ),
            SizedBox(width: 2.w),
            Text(v, style: Ax.body.copyWith(fontWeight: FontWeight.w800)),
          ],
        ),
      );
}
