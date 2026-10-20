import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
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
      title: 'إعدادات التطبيق',
      subtitle: 'مفاتيح المنصة كلها — بتنطبق فوراً',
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
              const SaSectionTitle('الصيانة'),
              SaCard(children: [
                SaTile(
                  icon: Icons.construction_rounded,
                  color: maintenance ? Ax.danger : Ax.muted,
                  title: 'وضع الصيانة',
                  subtitle: maintenance
                      ? 'شغّال — الكل شايف شاشة الصيانة إلا إنت'
                      : 'مطفّى',
                  trailing: SaSwitch(
                    value: maintenance,
                    onChanged: (v) async {
                      if (v &&
                          !await saConfirm(context, 'تشغيل الصيانة؟',
                              'كل المستخدمين رح يطلعلهم شاشة الصيانة فوراً لحد ما تطفّيه.',
                              yes: 'شغّله', danger: true)) {
                        return;
                      }
                      if (!context.mounted) return;
                      await _set(context, {'maintenance': v}, 'وضع الصيانة');
                    },
                  ),
                ),
                SaTile(
                  icon: Icons.message_rounded,
                  title: 'رسالة الصيانة',
                  subtitle: '${d['maintenanceMessage'] ?? ''}'.trim().isEmpty
                      ? 'الرسالة الافتراضية'
                      : '${d['maintenanceMessage']}',
                  onTap: () async {
                    final v = await saAskText(context, 'رسالة الصيانة',
                        initial: '${d['maintenanceMessage'] ?? ''}', maxLines: 3);
                    if (v == null || !context.mounted) return;
                    await _set(context, {'maintenanceMessage': v}, 'رسالة الصيانة');
                  },
                ),
              ]),
              const SaSectionTitle('التحديث الإجباري'),
              SaCard(children: [
                SaTile(
                  icon: Icons.system_update_rounded,
                  color: minV.isEmpty ? Ax.muted : Ax.orangeText,
                  title: 'أقل نسخة مسموحة',
                  subtitle: minV.isEmpty
                      ? 'مش محدّدة هون (بيستعمل Remote Config إذا محدّد هناك)'
                      : '$minV — الأقدم منها لازم تتحدّث (بتنطبق عند فتح التطبيق)',
                  onTap: () async {
                    final v = await saAskText(context, 'أقل نسخة (مثلاً 1.4.0) — فاضي = بلا',
                        initial: minV);
                    if (v == null || !context.mounted) return;
                    if (v.isNotEmpty &&
                        !RegExp(r'^\d{1,4}(\.\d{1,4}){0,3}$').hasMatch(v)) {
                      await saRun(context,
                          () async => throw StateError('النسخة لازم تكون أرقام ونقاط، مثل 1.4.0'));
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
                  title: 'رابط المتجر (أندرويد)',
                  subtitle: '${d['updateUrlAndroid'] ?? ''}'.isEmpty
                      ? 'لازم يكون موجود ليشتغل الإجبار'
                      : '${d['updateUrlAndroid']}',
                  onTap: () async {
                    final v = await saAskText(context, 'رابط Google Play',
                        initial: '${d['updateUrlAndroid'] ?? ''}',
                        keyboard: TextInputType.url);
                    if (v == null || !context.mounted) return;
                    await _set(context, {'updateUrlAndroid': v}, 'رابط أندرويد');
                  },
                ),
                SaTile(
                  icon: Icons.phone_iphone_rounded,
                  title: 'رابط المتجر (آيفون)',
                  subtitle: '${d['updateUrlIos'] ?? ''}'.isEmpty
                      ? 'لازم يكون موجود ليشتغل الإجبار'
                      : '${d['updateUrlIos']}',
                  onTap: () async {
                    final v = await saAskText(context, 'رابط App Store',
                        initial: '${d['updateUrlIos'] ?? ''}',
                        keyboard: TextInputType.url);
                    if (v == null || !context.mounted) return;
                    await _set(context, {'updateUrlIos': v}, 'رابط آيفون');
                  },
                ),
              ]),
              const SaSectionTitle('مفاتيح المنصة'),
              SaCard(children: [
                SaTile(
                  icon: Icons.smart_toy_rounded,
                  color: ai ? Ax.goodText : Ax.danger,
                  title: 'ميزات الذكاء الاصطناعي',
                  subtitle: ai ? 'شغّالة للكل' : 'موقوفة للكل',
                  trailing: SaSwitch(
                    value: ai,
                    onChanged: (v) => _set(context, {'aiEnabled': v}, 'الذكاء الاصطناعي'),
                  ),
                ),
                SaTile(
                  icon: Icons.dynamic_feed_rounded,
                  color: community ? Ax.goodText : Ax.danger,
                  title: 'النشر بالمجتمع',
                  subtitle: community
                      ? 'الكل بيقدر ينشر ويعلّق'
                      : 'موقوف — المنشورات القديمة بتضل ظاهرة',
                  trailing: SaSwitch(
                    value: community,
                    onChanged: (v) =>
                        _set(context, {'communityEnabled': v}, 'النشر بالمجتمع'),
                  ),
                ),
              ]),
              SizedBox(height: 1.5.h),
              Text(
                'آخر تعديل: ${saWhen(saDate(d['updatedAt']))}',
                style: TextStyle(fontSize: 13.sp, color: Ax.muted),
              ),
            ],
          );
        },
      ),
    );
  }
}
