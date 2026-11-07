import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../shell/sa_ui.dart';
import 'sa_data_views.dart';

/// config/app — the platform's switches, from inside the app instead of the
/// Firebase console:
///  • maintenance: everyone but the super admin sees the maintenance screen
///    (app_router.dart, MaintenanceGate), live;
///  • minimum version: a forced update (ForceUpdateGate reads this before
///    Remote Config);
///  • AI on/off for everyone (functions/index.js _assertAiAllowed);
///  • community posting on/off for everyone (firestore.rules
///    communityOpenFor).
class SaAppSettingsScreen extends StatelessWidget {
  const SaAppSettingsScreen({super.key});

  static final _ref =
      FirebaseFirestore.instance.collection('config').doc('app');

  Future<void> _set(BuildContext context, Map<String, dynamic> fields,
      String label) async {
    await saRun(context, () async {
      await _ref.set({
        ...fields,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      unawaited(SaAudit.log(
        action: 'config.update',
        targetType: 'config',
        targetId: 'config/app',
        targetLabel: label,
        details: fields.map((k, v) => MapEntry(k, v is FieldValue ? 'حذف' : v)),
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return SaPage(
      title: L.t('App settings', 'إعدادات التطبيق'),
      subtitle: L.t('All the platform switches — they apply immediately', 'مفاتيح المنصة كلها — بتنطبق فوراً'),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _ref.snapshots(),
        builder: (context, snap) {
          final d = snap.data?.data() ?? const <String, dynamic>{};
          final maintenance = d['maintenance'] == true;
          final ai = d['aiEnabled'] != false;
          final community = d['communityEnabled'] != false;
          final minV = '${d['minSupportedVersion'] ?? ''}'.trim();
          return ListView(
            padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 6.h),
            children: [
              SaSectionTitle(L.t('Maintenance', 'الصيانة')),
              SaCard(children: [
                SaTile(
                  icon: Icons.construction_rounded,
                  color: maintenance ? Ax.danger : Ax.muted,
                  title: L.t('Maintenance mode', 'وضع الصيانة'),
                  subtitle: maintenance
                      ? L.t('On — everyone sees the maintenance screen except you', 'شغّال — الكل شايف شاشة الصيانة إلا إنت')
                      : L.t('Off', 'مطفّى'),
                  trailing: SaSwitch(
                    value: maintenance,
                    onChanged: (v) async {
                      if (v &&
                          !await saConfirm(context, L.t('Turn on maintenance?', 'تشغيل الصيانة؟'),
                              L.t('Every user will see the maintenance screen right away until you turn it off.', 'كل المستخدمين رح يطلعلهم شاشة الصيانة فوراً لحد ما تطفّيه.'),
                              yes: L.t('Turn on', 'شغّله'), danger: true)) {
                        return;
                      }
                      if (!context.mounted) return;
                      await _set(context, {'maintenance': v}, 'وضع الصيانة');
                    },
                  ),
                ),
                SaTile(
                  icon: Icons.message_rounded,
                  title: L.t('Maintenance message', 'رسالة الصيانة'),
                  subtitle: '${d['maintenanceMessage'] ?? ''}'.trim().isEmpty
                      ? L.t('The default message', 'الرسالة الافتراضية')
                      : '${d['maintenanceMessage']}',
                  onTap: () async {
                    final v = await saAskText(context, L.t('Maintenance message', 'رسالة الصيانة'),
                        initial: '${d['maintenanceMessage'] ?? ''}', maxLines: 3);
                    if (v == null || !context.mounted) return;
                    await _set(context, {'maintenanceMessage': v}, 'رسالة الصيانة');
                  },
                ),
              ]),
              SaSectionTitle(L.t('Forced update', 'التحديث الإجباري')),
              SaCard(children: [
                SaTile(
                  icon: Icons.system_update_rounded,
                  color: minV.isEmpty ? Ax.muted : Ax.orangeText,
                  title: L.t('Minimum allowed version', 'أقل نسخة مسموحة'),
                  subtitle: minV.isEmpty
                      ? L.t("Not set here (uses Remote Config if it's set there)", 'مش محدّدة هون (بيستعمل Remote Config إذا محدّد هناك)')
                      : L.t('$minV — older versions must update (applies when the app opens)', '$minV — الأقدم منها لازم تتحدّث (بتنطبق عند فتح التطبيق)'),
                  onTap: () async {
                    final v = await saAskText(context, L.t('Minimum version (e.g. 1.4.0) — empty = none', 'أقل نسخة (مثلاً 1.4.0) — فاضي = بلا'),
                        initial: minV);
                    if (v == null || !context.mounted) return;
                    if (v.isNotEmpty &&
                        !RegExp(r'^\d{1,4}(\.\d{1,4}){0,3}$').hasMatch(v)) {
                      await saRun(context,
                          () async => throw StateError(L.t('The version must be numbers and dots, like 1.4.0', 'النسخة لازم تكون أرقام ونقاط، مثل 1.4.0')));
                      return;
                    }
                    if (!context.mounted) return;
                    await _set(
                        context,
                        {'minSupportedVersion': v.isEmpty ? FieldValue.delete() : v},
                        'أقل نسخة');
                  },
                ),
                SaTile(
                  icon: Icons.android_rounded,
                  title: L.t('Store link (Android)', 'رابط المتجر (أندرويد)'),
                  subtitle: '${d['updateUrlAndroid'] ?? ''}'.isEmpty
                      ? L.t('Needed for the forced update to work', 'لازم يكون موجود ليشتغل الإجبار')
                      : '${d['updateUrlAndroid']}',
                  onTap: () async {
                    final v = await saAskText(context, L.t('Google Play link', 'رابط Google Play'),
                        initial: '${d['updateUrlAndroid'] ?? ''}',
                        keyboard: TextInputType.url);
                    if (v == null || !context.mounted) return;
                    await _set(context, {'updateUrlAndroid': v}, 'رابط أندرويد');
                  },
                ),
                SaTile(
                  icon: Icons.phone_iphone_rounded,
                  title: L.t('Store link (iPhone)', 'رابط المتجر (آيفون)'),
                  subtitle: '${d['updateUrlIos'] ?? ''}'.isEmpty
                      ? L.t('Needed for the forced update to work', 'لازم يكون موجود ليشتغل الإجبار')
                      : '${d['updateUrlIos']}',
                  onTap: () async {
                    final v = await saAskText(context, L.t('App Store link', 'رابط App Store'),
                        initial: '${d['updateUrlIos'] ?? ''}',
                        keyboard: TextInputType.url);
                    if (v == null || !context.mounted) return;
                    await _set(context, {'updateUrlIos': v}, 'رابط آيفون');
                  },
                ),
              ]),
              SaSectionTitle(L.t('Platform switches', 'مفاتيح المنصة')),
              SaCard(children: [
                SaTile(
                  icon: Icons.smart_toy_rounded,
                  color: ai ? Ax.goodText : Ax.danger,
                  title: L.t('AI features', 'ميزات الذكاء الاصطناعي'),
                  subtitle: ai ? L.t('On for everyone', 'شغّالة للكل') : L.t('Off for everyone', 'موقوفة للكل'),
                  trailing: SaSwitch(
                    value: ai,
                    onChanged: (v) => _set(context, {'aiEnabled': v}, 'الذكاء الاصطناعي'),
                  ),
                ),
                SaTile(
                  icon: Icons.dynamic_feed_rounded,
                  color: community ? Ax.goodText : Ax.danger,
                  title: L.t('Community posting', 'النشر بالمجتمع'),
                  subtitle: community
                      ? L.t('Everyone can post and comment', 'الكل بيقدر ينشر ويعلّق')
                      : L.t('Off — old posts stay visible', 'موقوف — المنشورات القديمة بتضل ظاهرة'),
                  trailing: SaSwitch(
                    value: community,
                    onChanged: (v) =>
                        _set(context, {'communityEnabled': v}, 'النشر بالمجتمع'),
                  ),
                ),
              ]),
              SizedBox(height: 1.5.h),
              Text(
                L.t("Last change: ${saWhen(saDate(d['updatedAt']))}", 'آخر تعديل: ${saWhen(saDate(d['updatedAt']))}'),
                style: TextStyle(fontSize: 13.sp, color: Ax.muted),
              ),
            ],
          );
        },
      ),
    );
  }
}
