import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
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
      _Src('الجلسات المكتملة', Icons.fitness_center_rounded,
          _sub('workoutHistory'),
          t: (d) => '${d['routineName'] ?? d['dayName'] ?? 'جلسة'}',
          s: (d) => [
                '${d['date'] ?? saDay(saDocTime(d))}',
                if (d['durationMinutes'] != null) '${d['durationMinutes']} د',
                if (d['totalSets'] != null)
                  '${d['completedSets'] ?? 0}/${d['totalSets']} مجموعة',
                if (d['source'] != null) '${d['source']}',
              ].join(' · ')),
      _Src('الروتينات والخطط', Icons.event_note_rounded, _sub('routines'),
          t: (d) => '${d['name'] ?? d['title'] ?? 'روتين'}'),
      _Src('سجل التمارين (أوزان وتكرارات)', Icons.show_chart_rounded,
          _sub('exerciseHistory'),
          t: (d) => '${d['exerciseName'] ?? d['name'] ?? d['exerciseId'] ?? ''}'),
      _Src('تمارين خاصة', Icons.add_box_rounded, _sub('customExercises'),
          t: (d) => '${d['name'] ?? d['Name'] ?? ''}'),
      _Src('تقييمات التمارين', Icons.thumbs_up_down_rounded,
          _sub('exercise_feedback')),
      _Src('مراجعات أسبوعية', Icons.calendar_view_week_rounded,
          _sub('weeklyReviews')),
      _Src('مراجعات الدورة', Icons.loop_rounded, _sub('cycleReviews')),
      _Src('اقتراحات تعديل الخطة', Icons.tips_and_updates_rounded,
          _sub('planSuggestions'),
          t: (d) => '${d['title'] ?? d['type'] ?? 'اقتراح'}',
          s: (d) => '${d['status'] ?? ''} · ${saWhen(saDocTime(d))}'),
      _Src('إشارات التدريب', Icons.sensors_rounded, _sub('trainingSignals')),
      _Src('تتبّع الذكاء الاصطناعي', Icons.smart_toy_rounded,
          _sub('aiTracking')),
      _Src('بيانات التطبيق (الخطط المحفوظة)', Icons.storage_rounded,
          _sub('appData')),
    ];
    final nutrition = <_Src>[
      _Src('الأكل اليومي', Icons.restaurant_rounded, _sub('daily_nutrition'),
          t: (d) => '${d['date'] ?? ''}',
          s: (d) => [
                if (d['totalCalories'] != null) '${d['totalCalories']} سعرة',
                if (d['calories'] != null) '${d['calories']} سعرة',
                if (d['finished'] == true) 'مخلّص اليوم',
              ].join(' · ')),
      _Src('خطة التغذية من المدرب', Icons.menu_book_rounded,
          _sub('coachNutritionPlan')),
      _Src('المكمّلات', Icons.medication_rounded, _sub('supplements_routine')),
      _Src('سجل المكمّلات', Icons.history_rounded, _sub('supplements_history')),
      _Src('أطعمة ممسوحة/خاصة', Icons.qr_code_scanner_rounded,
          _sub('scannedFoods'),
          t: (d) => '${d['name'] ?? d['nameAr'] ?? ''}'),
    ];
    final progress = <_Src>[
      _Src('القياسات والوزن', Icons.monitor_weight_rounded, _sub('metrics'),
          t: (d) => [
                if (d['weight'] != null) '${d['weight']} كغ',
                if (d['bodyFat'] != null) 'دهون ${d['bodyFat']}%',
                if (d['muscleMass'] != null) 'عضل ${d['muscleMass']}',
              ].join(' · ')),
      _Src('صور التقدّم', Icons.photo_library_rounded, _sub('progressPhotos')),
      _Src('مرآة التقدّم', Icons.compare_rounded, _sub('progressMirror')),
      _Src('بيانات صحية (ساعة/خطوات)', Icons.favorite_rounded,
          _sub('healthMetrics')),
      _Src('ملاحظات التقدّم الشهرية', Icons.sticky_note_2_rounded,
          _sub('progressNotes')),
      _Src('الكؤوس', Icons.emoji_events_rounded, _sub('trophyAwards')),
      _Src('الرحلة', Icons.route_rounded, _sub('journey')),
    ];
    final account = <_Src>[
      _Src('الإشعارات اللي وصلته', Icons.notifications_rounded,
          _sub('notifications'),
          t: (d) => '${d['title'] ?? ''}',
          s: (d) => [
                '${d['body'] ?? ''}',
                saWhen(saDocTime(d)),
                if (d['read'] == true) 'مقروء',
                if (d['push'] is Map) 'push: ${(d['push'] as Map)['status']}',
              ].join(' · ')),
      _Src('المدفوعات', Icons.payments_rounded, _sub('payments'),
          t: (d) => '${saMoney(d['amount'])} د.أ · ${d['planName'] ?? ''}',
          s: (d) => '${d['paymentMethod'] ?? ''} · ${saWhen(saDocTime(d))}'),
      _Src('رصيد العمولة', Icons.account_balance_wallet_rounded,
          _sub('creditHistory')),
      _Src('فواتير العمولة', Icons.receipt_long_rounded,
          _sub('commissionInvoices')),
      _Src('أحداث الجهاز', Icons.phonelink_setup_rounded, _sub('deviceEvents'),
          t: (d) => '${d['type'] ?? d['event'] ?? ''}'),
      _Src('ملاحظات الذكاء الاصطناعي', Icons.auto_awesome_rounded,
          _sub('aiNotes')),
    ];
    final elsewhere = <_Src>[
      _Src('منشوراته بالمجتمع', Icons.dynamic_feed_rounded,
          db.collection('communityPosts').where('userId', isEqualTo: uid),
          t: (d) => '${d['content'] ?? d['workoutTitle'] ?? ''}',
          s: (d) =>
              '❤ ${d['likesCount'] ?? 0} · 💬 ${d['commentsCount'] ?? 0} · ${saWhen(saDocTime(d))}',
          delete: true),
      _Src('طلبات المطابخ', Icons.delivery_dining_rounded,
          db.collection('mealOrders').where('uid', isEqualTo: uid),
          t: (d) => '${d['vendorName'] ?? ''} · ${saMoney(d['total'] ?? d['totalAmount'])} د.أ',
          s: (d) => '${d['status'] ?? ''} · ${saWhen(saDocTime(d))}'),
      _Src('طلبات متجر NEXUS', Icons.shopping_bag_rounded,
          db.collection('shopOrders').where('uid', isEqualTo: uid),
          t: (d) => '${d['productName'] ?? ''} × ${d['quantity'] ?? 1}',
          s: (d) => '${d['status'] ?? ''} · ${saMoney(d['totalAmount'])} د.أ'),
      _Src('محادثات الدعم', Icons.support_agent_rounded,
          db.collection('supportTickets').where('uid', isEqualTo: uid)),
      _Src('ملاحظاته للمطوّر', Icons.feedback_rounded,
          db.collection('feedback').where('uid', isEqualTo: uid),
          t: (d) => '${d['message'] ?? d['text'] ?? ''}'),
      _Src('بلاغات قدّمها', Icons.flag_rounded,
          db.collection('contentReports').where('reporterId', isEqualTo: uid),
          t: (d) => '${d['reason'] ?? d['type'] ?? ''}'),
      _Src('طلبات Spot اللي طلبها', Icons.handshake_rounded,
          db.collection('spotRequests').where('requesterUid', isEqualTo: uid),
          t: (d) => '${d['exercise'] ?? d['exerciseName'] ?? 'Spot'}',
          s: (d) => '${d['status'] ?? ''} · ${saWhen(saDocTime(d))}'),
      _Src('طلبات Spot اللي قبلها', Icons.handshake_outlined,
          db.collection('spotRequests').where('acceptedBy', isEqualTo: uid),
          t: (d) => '${d['exercise'] ?? d['exerciseName'] ?? 'Spot'}',
          s: (d) => '${d['status'] ?? ''} · ${saWhen(saDocTime(d))}'),
    ];

    return SaPage(
      title: name,
      subtitle: 'الملف الكامل — كل بياناته بالتطبيق',
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 6.h),
        children: [
          const SaSectionTitle('المحادثات'),
          SaCard(children: [
            SaTile(
              icon: Icons.forum_rounded,
              color: Ax.blueText,
              title: 'محادثاته (مع المدرب وغيره)',
              subtitle: 'قراءة فقط',
              trailing: SaCount(db
                  .collection('chats')
                  .where('participants', arrayContains: uid)),
              onTap: () => saPush(
                  context, SaChatsScreen(participantUid: uid, title: name)),
            ),
          ]),
          ..._section(context, 'التدريب', training),
          ..._section(context, 'التغذية', nutrition),
          ..._section(context, 'التقدّم', progress),
          ..._section(context, 'الحساب والنشاط', account),
          ..._section(context, 'بباقي التطبيق', elsewhere),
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
