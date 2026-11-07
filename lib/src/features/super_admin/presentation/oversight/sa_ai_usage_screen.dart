import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../shell/sa_actions.dart';
import '../shell/sa_ui.dart';
import '../shell/sa_user_screen.dart';
import 'sa_data_views.dart';

/// Who uses the AI features and how much (functions/index.js
/// superAdminAiUsage — the counters are closed to clients), by person and by
/// gym, with the per-person switch to stop it.
class SaAiUsageScreen extends ConsumerStatefulWidget {
  const SaAiUsageScreen({super.key});

  @override
  ConsumerState<SaAiUsageScreen> createState() => _SaAiUsageScreenState();
}

class _SaAiUsageScreenState extends ConsumerState<SaAiUsageScreen> {
  late Future<Map<String, dynamic>> _f = _load();
  String _view = 'people';

  Future<Map<String, dynamic>> _load() async {
    final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('superAdminAiUsage')
        .call<Map<String, dynamic>>();
    return Map<String, dynamic>.from(r.data);
  }

  static String _kind(String k) => switch (k) {
        'generate' => L.t('Generate/scan', 'توليد/مسح'),
        'chat' => L.t('Chat', 'شات'),
        'trainingText' => L.t('Training explainer', 'شرح التدريب'),
        'menuImport' => L.t('Kitchen menu', 'قائمة مطبخ'),
        _ => k,
      };

  @override
  Widget build(BuildContext context) {
    final gyms = ref.watch(saGymsProvider).asData?.value ?? const [];
    final gymName = {for (final g in gyms) '${g['id']}': '${g['name']}'};
    return FutureBuilder<Map<String, dynamic>>(
      future: _f,
      builder: (context, snap) {
        final rows = ((snap.data?['rows'] as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final month = '${snap.data?['month'] ?? ''}';
        int n(Object? v) => (v as num?)?.toInt() ?? 0;
        final monthTotal = rows.fold<int>(0, (a, r) => a + n(r['monthCalls']));
        final allTotal = rows.fold<int>(0, (a, r) => a + n(r['totalCalls']));
        final active = rows.where((r) => n(r['monthCalls']) > 0).length;
        final kinds = <String, int>{};
        for (final r in rows) {
          (r['byKind'] as Map? ?? const {}).forEach((k, v) {
            kinds['$k'] = (kinds['$k'] ?? 0) + n(v);
          });
        }
        final perGym = <String, int>{};
        for (final r in rows) {
          final g = '${r['gymId'] ?? ''}';
          perGym[g] = (perGym[g] ?? 0) + n(r['monthCalls']);
        }
        final gymRows = perGym.entries.where((e) => e.value > 0).toList()
          ..sort((a, b) => b.value.compareTo(a.value));

        return SaPage(
          title: L.t('AI usage', 'استهلاك الذكاء الاصطناعي'),
          subtitle: month.isEmpty ? null : L.t('Month $month', 'شهر $month'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded, color: Colors.white),
              onPressed: () => setState(() => _f = _load()),
            ),
          ],
          heroChild: Row(children: [
            SaHeroStat('$monthTotal', 'طلب هالشهر'),
            SizedBox(width: 2.w),
            SaHeroStat('$active', 'مستخدم هالشهر'),
            SizedBox(width: 2.w),
            SaHeroStat('$allTotal', 'من البداية'),
          ]),
          body: snap.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator(color: Ax.orange))
              : snap.hasError
                  ? Center(
                      child: Padding(
                      padding: EdgeInsets.all(6.w),
                      child: Text(
                          L.t("Didn't work: ${snap.error}\n(Check that superAdminAiUsage is deployed)", 'ما زبط: ${snap.error}\n(تأكد إن superAdminAiUsage منشورة)'),
                          textAlign: TextAlign.center),
                    ))
                  : ListView(
                      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
                      children: [
                        if (kinds.isNotEmpty)
                          Wrap(spacing: 2.w, runSpacing: 0.8.h, children: [
                            for (final e in kinds.entries)
                              SaPill('${_kind(e.key)}: ${e.value}',
                                  color: Ax.blueText),
                          ]),
                        SizedBox(height: 1.h),
                        SaChips(
                          value: _view,
                          onChanged: (v) => setState(() => _view = v),
                          options: {'people': L.t('People', 'الأشخاص'), 'gyms': L.t('Clubs', 'الأندية')},
                        ),
                        SizedBox(height: 1.h),
                        if (_view == 'gyms')
                          SaCard(children: [
                            for (final e in gymRows)
                              SaTile(
                                icon: Icons.apartment_rounded,
                                title: gymName[e.key] ??
                                    (e.key.isEmpty ? L.t('No club', 'بدون نادي') : e.key),
                                trailing: Text('${e.value}',
                                    style: TextStyle(
                                        fontSize: 15.sp,
                                        fontWeight: FontWeight.w900)),
                              ),
                          ])
                        else
                          SaCard(children: [
                            for (final r in rows.take(300))
                              SaTile(
                                icon: r['aiDisabled'] == true
                                    ? Icons.block_rounded
                                    : Icons.smart_toy_rounded,
                                color: r['aiDisabled'] == true
                                    ? Ax.danger
                                    : Ax.blueText,
                                title: '${r['name'] ?? r['uid']}',
                                subtitle: [
                                  saRoleLabel(r['role'] as String?),
                                  gymName['${r['gymId']}'] ?? '',
                                  L.t("This month ${n(r['monthCalls'])} · All ${n(r['totalCalls'])}", 'هالشهر ${n(r['monthCalls'])} · الكل ${n(r['totalCalls'])}'),
                                  if (r['lastCallMs'] is num)
                                    L.t("Last request ${saAgo(DateTime.fromMillisecondsSinceEpoch(n(r['lastCallMs'])))}", 'آخر طلب ${saAgo(DateTime.fromMillisecondsSinceEpoch(n(r['lastCallMs'])))}'),
                                ].where((s) => s.isNotEmpty).join(' · '),
                                trailing: SaSwitch(
                                  value: r['aiDisabled'] != true,
                                  onChanged: (on) async {
                                    final ok = await saRun(
                                        context,
                                        () => SaActions.setFlag(
                                            '${r['uid']}', 'aiDisabled', !on));
                                    if (ok && mounted) {
                                      setState(() => r['aiDisabled'] = !on);
                                    }
                                  },
                                ),
                                onTap: () => saPush(
                                    context, SaUserScreen(uid: '${r['uid']}')),
                              ),
                          ]),
                      ],
                    ),
        );
      },
    );
  }
}
