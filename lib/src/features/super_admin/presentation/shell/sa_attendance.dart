import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import 'sa_ui.dart';

// Attendance for the Super Admin — read-only views of gyms/{gymId}/checkins,
// the same records the gym admin and the coach see. Automatic ones (the
// 30-minutes-inside geofence, onGymVisitWritten) carry auto: true.

String _todayKey() {
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

String _time(Map<String, dynamic> c) {
  final t = saDate(c['timestamp']) ?? DateTime.tryParse('${c['checkedInAt'] ?? ''}');
  if (t == null) return '';
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

final _gymTodayProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, gymId) {
      return FirebaseFirestore.instance
          .collection('gyms')
          .doc(gymId)
          .collection('checkins')
          .where('dateKey', isEqualTo: _todayKey())
          .snapshots()
          .map((s) => s.docs.map((d) => d.data()).toList()
            ..sort((a, b) => '${b['checkedInAt']}'.compareTo('${a['checkedInAt']}')));
    });

final _playerHistoryProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, ({String gymId, String uid})>((ref, k) {
      return FirebaseFirestore.instance
          .collection('gyms')
          .doc(k.gymId)
          .collection('checkins')
          .where('playerUid', isEqualTo: k.uid)
          .snapshots()
          .map((s) => s.docs.map((d) => d.data()).toList()
            ..sort((a, b) => '${b['dateKey']}'.compareTo('${a['dateKey']}')));
    });

Widget _autoPill(bool auto) => SaPill(
  auto ? L.t('Automatic 📍', 'تلقائي 📍') : L.t('Manual', 'يدوي'),
  color: auto ? Ax.goodText : Ax.muted,
);

/// Today's check-ins at one gym.
class SaGymAttendanceToday extends ConsumerWidget {
  const SaGymAttendanceToday({super.key, required this.gymId});
  final String gymId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(_gymTodayProvider(gymId)).asData?.value ?? const [];
    final auto = list.where((c) => c['auto'] == true).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SaSectionTitle(
        L.t("Today's attendance (${list.length})", 'حضور اليوم (${list.length})'),
        trailing: auto > 0 ? _autoPill(true) : null,
      ),
      if (list.isEmpty)
        Container(
          padding: EdgeInsets.all(4.w),
          decoration: Ax.card,
          child: Text(L.t('Nobody has checked in today yet', 'ما حدا سجّل حضور اليوم لسا'),
              style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
        )
      else
        SaCard(children: [
          for (final c in list.take(30))
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.1.h),
              child: Row(children: [
                Expanded(
                  child: Text('${c['playerName'] ?? '—'}',
                      style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
                ),
                Text(_time(c), style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
                SizedBox(width: 2.w),
                _autoPill(c['auto'] == true),
              ]),
            ),
        ]),
    ]);
  }
}

/// One player's attendance: this month's count and the latest days.
class SaPlayerAttendance extends ConsumerWidget {
  const SaPlayerAttendance({super.key, required this.gymId, required this.uid});
  final String gymId;
  final String uid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(_playerHistoryProvider((gymId: gymId, uid: uid))).asData?.value ??
        const [];
    final month = _todayKey().substring(0, 7);
    final thisMonth = list.where((c) => '${c['dateKey']}'.startsWith(month)).length;
    final today = list.isNotEmpty && list.first['dateKey'] == _todayKey();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SaSectionTitle(L.t('Attendance · $thisMonth days this month', 'الحضور · هالشهر $thisMonth يوم')),
      SaCard(children: [
        SaTile(
          icon: today ? Icons.check_circle_rounded : Icons.schedule_rounded,
          color: today ? Ax.goodText : Ax.muted,
          title: today ? L.t('Came in today', 'حضر اليوم') : L.t("Hasn't come in today yet", 'ما حضر اليوم لسا'),
          subtitle: today ? _time(list.first) : null,
          trailing: today ? _autoPill(list.first['auto'] == true) : null,
        ),
        for (final c in list.skip(today ? 1 : 0).take(6))
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
            child: Row(children: [
              Expanded(
                child: Text('${c['dateKey']}',
                    style: TextStyle(fontSize: 14.sp, color: Ax.inkSoft)),
              ),
              Text(_time(c), style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
              SizedBox(width: 2.w),
              _autoPill(c['auto'] == true),
            ]),
          ),
      ]),
    ]);
  }
}
