import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../shell/sa_ui.dart';
import 'sa_chats_screen.dart';
import 'sa_data_views.dart';

/// Everything one person has in the app — every record under users/{uid} and
/// everything elsewhere that points at them — each opening onto its full,
/// unfiltered documents.
class SaPersonDataScreen extends StatelessWidget {
  const SaPersonDataScreen({super.key, required this.uid, required this.name});
  final String uid;
  final String name;

  CollectionReference<Map<String, dynamic>> _sub(String c) =>
      FirebaseFirestore.instance.collection('users').doc(uid).collection(c);

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    // (title, icon, query, item title, item subtitle)
    final training = <_Src>[
      _Src(L.t('Completed sessions', 'الجلسات المكتملة'), Icons.fitness_center_rounded,
          _sub('workoutHistory'),
          t: (d) => '${d['routineName'] ?? d['dayName'] ?? 'جلسة'}',
          s: (d) => [
                '${d['date'] ?? saDay(saDocTime(d))}',
                if (d['durationMinutes'] != null) L.t("${d['durationMinutes']} min", '${d['durationMinutes']} د'),
                if (d['totalSets'] != null)
                  L.t("${d['completedSets'] ?? 0}/${d['totalSets']} sets", '${d['completedSets'] ?? 0}/${d['totalSets']} مجموعة'),
                if (d['source'] != null) '${d['source']}',
              ].join(' · ')),
      _Src(L.t('Routines and plans', 'الروتينات والخطط'), Icons.event_note_rounded, _sub('routines'),
          t: (d) => '${d['name'] ?? d['title'] ?? 'روتين'}'),
      _Src(L.t('Exercise log (weights and reps)', 'سجل التمارين (أوزان وتكرارات)'), Icons.show_chart_rounded,
          _sub('exerciseHistory'),
          t: (d) => '${d['exerciseName'] ?? d['name'] ?? d['exerciseId'] ?? ''}'),
      _Src(L.t('Custom exercises', 'تمارين خاصة'), Icons.add_box_rounded, _sub('customExercises'),
          t: (d) => '${d['name'] ?? d['Name'] ?? ''}'),
      _Src(L.t('Exercise ratings', 'تقييمات التمارين'), Icons.thumbs_up_down_rounded,
          _sub('exercise_feedback')),
      _Src(L.t('Weekly reviews', 'مراجعات أسبوعية'), Icons.calendar_view_week_rounded,
          _sub('weeklyReviews')),
      _Src(L.t('Cycle reviews', 'مراجعات الدورة'), Icons.loop_rounded, _sub('cycleReviews')),
      _Src(L.t('Plan change suggestions', 'اقتراحات تعديل الخطة'), Icons.tips_and_updates_rounded,
          _sub('planSuggestions'),
          t: (d) => '${d['title'] ?? d['type'] ?? 'اقتراح'}',
          s: (d) => '${d['status'] ?? ''} · ${saWhen(saDocTime(d))}'),
      _Src(L.t('Training signals', 'إشارات التدريب'), Icons.sensors_rounded, _sub('trainingSignals')),
      _Src(L.t('AI tracking', 'تتبّع الذكاء الاصطناعي'), Icons.smart_toy_rounded,
          _sub('aiTracking')),
      _Src(L.t('App data (saved plans)', 'بيانات التطبيق (الخطط المحفوظة)'), Icons.storage_rounded,
          _sub('appData')),
    ];
    final nutrition = <_Src>[
      _Src(L.t('Daily food', 'الأكل اليومي'), Icons.restaurant_rounded, _sub('daily_nutrition'),
          t: (d) => '${d['date'] ?? ''}',
          s: (d) => [
                if (d['totalCalories'] != null) L.t("${d['totalCalories']} kcal", '${d['totalCalories']} سعرة'),
                if (d['calories'] != null) L.t("${d['calories']} kcal", '${d['calories']} سعرة'),
                if (d['finished'] == true) L.t('Day finished', 'مخلّص اليوم'),
              ].join(' · ')),
      _Src(L.t('Nutrition plan from the coach', 'خطة التغذية من المدرب'), Icons.menu_book_rounded,
          _sub('coachNutritionPlan')),
      _Src(L.t('Supplements', 'المكمّلات'), Icons.medication_rounded, _sub('supplements_routine')),
      _Src(L.t('Supplements log', 'سجل المكمّلات'), Icons.history_rounded, _sub('supplements_history')),
      _Src(L.t('Scanned/custom foods', 'أطعمة ممسوحة/خاصة'), Icons.qr_code_scanner_rounded,
          _sub('scannedFoods'),
          t: (d) => '${d['name'] ?? d['nameAr'] ?? ''}'),
    ];
    final progress = <_Src>[
      _Src(L.t('Measurements and weight', 'القياسات والوزن'), Icons.monitor_weight_rounded, _sub('metrics'),
          t: (d) => [
                if (d['weight'] != null) L.t("${d['weight']} kg", '${d['weight']} كغ'),
                if (d['bodyFat'] != null) L.t("Fat ${d['bodyFat']}%", 'دهون ${d['bodyFat']}%'),
                if (d['muscleMass'] != null) L.t("Muscle ${d['muscleMass']}", 'عضل ${d['muscleMass']}'),
              ].join(' · ')),
      _Src(L.t('Progress photos', 'صور التقدّم'), Icons.photo_library_rounded, _sub('progressPhotos')),
      _Src(L.t('Progress mirror', 'مرآة التقدّم'), Icons.compare_rounded, _sub('progressMirror')),
      _Src(L.t('Health data (watch/steps)', 'بيانات صحية (ساعة/خطوات)'), Icons.favorite_rounded,
          _sub('healthMetrics')),
      _Src(L.t('Monthly progress notes', 'ملاحظات التقدّم الشهرية'), Icons.sticky_note_2_rounded,
          _sub('progressNotes')),
      _Src(L.t('Trophies', 'الكؤوس'), Icons.emoji_events_rounded, _sub('trophyAwards')),
      _Src(L.t('Journey', 'الرحلة'), Icons.route_rounded, _sub('journey')),
    ];
    final account = <_Src>[
      _Src(L.t('Notifications they received', 'الإشعارات اللي وصلته'), Icons.notifications_rounded,
          _sub('notifications'),
          t: (d) => '${d['title'] ?? ''}',
          s: (d) => [
                '${d['body'] ?? ''}',
                saWhen(saDocTime(d)),
                if (d['read'] == true) L.t('Read', 'مقروء'),
                if (d['push'] is Map) 'push: ${(d['push'] as Map)['status']}',
              ].join(' · ')),
      _Src(L.t('Payments', 'المدفوعات'), Icons.payments_rounded, _sub('payments'),
          t: (d) => L.t("${saMoney(d['amount'])} JD · ${d['planName'] ?? ''}", '${saMoney(d['amount'])} د.أ · ${d['planName'] ?? ''}'),
          s: (d) => '${d['paymentMethod'] ?? ''} · ${saWhen(saDocTime(d))}'),
      _Src(L.t('Commission credit', 'رصيد العمولة'), Icons.account_balance_wallet_rounded,
          _sub('creditHistory')),
      _Src(L.t('Commission invoices', 'فواتير العمولة'), Icons.receipt_long_rounded,
          _sub('commissionInvoices')),
      _Src(L.t('Device events', 'أحداث الجهاز'), Icons.phonelink_setup_rounded, _sub('deviceEvents'),
          t: (d) => '${d['type'] ?? d['event'] ?? ''}'),
      _Src(L.t('AI notes', 'ملاحظات الذكاء الاصطناعي'), Icons.auto_awesome_rounded,
          _sub('aiNotes')),
    ];
    final elsewhere = <_Src>[
      _Src(L.t('Their community posts', 'منشوراته بالمجتمع'), Icons.dynamic_feed_rounded,
          db.collection('communityPosts').where('userId', isEqualTo: uid),
          t: (d) => '${d['content'] ?? d['workoutTitle'] ?? ''}',
          s: (d) =>
              '❤ ${d['likesCount'] ?? 0} · 💬 ${d['commentsCount'] ?? 0} · ${saWhen(saDocTime(d))}',
          delete: true),
      _Src(L.t('Kitchen orders', 'طلبات المطابخ'), Icons.delivery_dining_rounded,
          db.collection('mealOrders').where('uid', isEqualTo: uid),
          t: (d) => L.t("${d['vendorName'] ?? ''} · ${saMoney(d['total'] ?? d['totalAmount'])} JD", '${d['vendorName'] ?? ''} · ${saMoney(d['total'] ?? d['totalAmount'])} د.أ'),
          s: (d) => '${d['status'] ?? ''} · ${saWhen(saDocTime(d))}'),
      _Src(L.t('NEXUS shop orders', 'طلبات متجر NEXUS'), Icons.shopping_bag_rounded,
          db.collection('shopOrders').where('uid', isEqualTo: uid),
          t: (d) => '${d['productName'] ?? ''} × ${d['quantity'] ?? 1}',
          s: (d) => L.t("${d['status'] ?? ''} · ${saMoney(d['totalAmount'])} JD", '${d['status'] ?? ''} · ${saMoney(d['totalAmount'])} د.أ')),
      _Src(L.t('Support chats', 'محادثات الدعم'), Icons.support_agent_rounded,
          db.collection('supportTickets').where('uid', isEqualTo: uid)),
      _Src(L.t('Their notes to the developer', 'ملاحظاته للمطوّر'), Icons.feedback_rounded,
          db.collection('feedback').where('uid', isEqualTo: uid),
          t: (d) => '${d['message'] ?? d['text'] ?? ''}'),
      _Src(L.t('Reports they filed', 'بلاغات قدّمها'), Icons.flag_rounded,
          db.collection('contentReports').where('reporterId', isEqualTo: uid),
          t: (d) => '${d['reason'] ?? d['type'] ?? ''}'),
      _Src(L.t('Spot requests they made', 'طلبات Spot اللي طلبها'), Icons.handshake_rounded,
          db.collection('spotRequests').where('requesterUid', isEqualTo: uid),
          t: (d) => '${d['exercise'] ?? d['exerciseName'] ?? 'Spot'}',
          s: (d) => '${d['status'] ?? ''} · ${saWhen(saDocTime(d))}'),
      _Src(L.t('Spot requests they accepted', 'طلبات Spot اللي قبلها'), Icons.handshake_outlined,
          db.collection('spotRequests').where('acceptedBy', isEqualTo: uid),
          t: (d) => '${d['exercise'] ?? d['exerciseName'] ?? 'Spot'}',
          s: (d) => '${d['status'] ?? ''} · ${saWhen(saDocTime(d))}'),
    ];

    return SaPage(
      title: name,
      subtitle: L.t('Full profile — all their data in the app', 'الملف الكامل — كل بياناته بالتطبيق'),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 6.h),
        children: [
          SaSectionTitle(L.t('Chats', 'المحادثات')),
          SaCard(children: [
            SaTile(
              icon: Icons.forum_rounded,
              color: Ax.blueText,
              title: L.t('Their chats (with the coach and others)', 'محادثاته (مع المدرب وغيره)'),
              subtitle: L.t('Read only', 'قراءة فقط'),
              trailing: SaCount(db
                  .collection('chats')
                  .where('participants', arrayContains: uid)),
              onTap: () => saPush(
                  context, SaChatsScreen(participantUid: uid, title: name)),
            ),
          ]),
          ..._section(context, L.t('Training', 'التدريب'), training),
          ..._section(context, L.t('Nutrition', 'التغذية'), nutrition),
          ..._section(context, L.t('Progress', 'التقدّم'), progress),
          ..._section(context, L.t('Account and activity', 'الحساب والنشاط'), account),
          ..._section(context, L.t('Elsewhere in the app', 'بباقي التطبيق'), elsewhere),
        ],
      ),
    );
  }

  List<Widget> _section(BuildContext context, String title, List<_Src> list) => [
        SaSectionTitle(title),
        SaCard(children: [
          for (final s in list)
            SaTile(
              icon: s.icon,
              title: s.title,
              trailing: SaCount(s.query),
              onTap: () => saPush(
                context,
                SaListScreen(
                  title: s.title,
                  subtitle: name,
                  query: s.query,
                  icon: s.icon,
                  itemTitle: s.t,
                  itemSubtitle: s.s,
                  allowDelete: s.delete,
                ),
              ),
            ),
        ]),
      ];
}

class _Src {
  _Src(this.title, this.icon, this.query, {this.t, this.s, this.delete = false});
  final String title;
  final IconData icon;
  final Query<Map<String, dynamic>> query;
  final String Function(Map<String, dynamic>)? t;
  final String Function(Map<String, dynamic>)? s;
  final bool delete;
}
