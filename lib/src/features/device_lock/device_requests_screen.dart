import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/nexus_athletic.dart';
import '../../core/widgets/app_snackbar.dart';
import 'device_lock_service.dart';

/// Players waiting for a new phone to be approved — all of them for the
/// super admin ([gymId] null), one gym's for its admin/owner. Each shows the
/// phone the account is on and the one it wants, with approve / reject, the
/// account's device history, and unbind.
final deviceRequestsProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, String?>((ref, gymId) {
  Query<Map<String, dynamic>> q = FirebaseFirestore.instance
      .collection('users')
      .where('deviceChangeRequested', isEqualTo: true);
  if (gymId != null) q = q.where('gymId', isEqualTo: gymId);
  return q.snapshots().map((s) => [
        for (final d in s.docs) {'uid': d.id, ...d.data()},
      ]);
});

/// How many are waiting (for a badge).
final deviceRequestCountProvider =
    Provider.autoDispose.family<int, String?>((ref, gymId) =>
        ref.watch(deviceRequestsProvider(gymId)).asData?.value.length ?? 0);

class DeviceRequestsScreen extends ConsumerWidget {
  const DeviceRequestsScreen({super.key, this.gymId});

  final String? gymId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(deviceRequestsProvider(gymId));
    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.hero,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          L.t('Phone change requests', 'طلبات تغيير الجهاز'),
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.w800),
        ),
      ),
      body: async.when(
        loading: () => const Center(
            child: CircularProgressIndicator(color: Ax.orange)),
        error: (e, _) => Center(
          child: Padding(
            padding: EdgeInsets.all(6.w),
            child: Text('$e', style: Ax.caption),
          ),
        ),
        data: (items) => items.isEmpty
            ? Center(
                child: Text(
                  L.t('No requests right now.', 'ما في طلبات هلأ.'),
                  style: Ax.caption,
                ),
              )
            : ListView(
                padding: EdgeInsets.all(4.w),
                children: [
                  for (final u in items) _RequestCard(user: u),
                ],
              ),
      ),
    );
  }
}

String _deviceLabel(Object? device, {String fallbackId = ''}) {
  if (device is Map) {
    final name = (device['name'] as String? ?? '').trim();
    final platform = (device['platform'] as String? ?? '').trim();
    if (name.isNotEmpty) {
      return platform.isEmpty ? name : '$name · ${platform == 'ios' ? 'iOS' : 'Android'}';
    }
  }
  if (fallbackId.isEmpty) return L.t('unknown phone', 'جهاز مش معروف');
  return '${L.t('phone', 'جهاز')} ${fallbackId.length > 8 ? fallbackId.substring(0, 8) : fallbackId}…';
}

String _personName(Map<String, dynamic> u) {
  final n = [u['firstName'], u['lastName']]
      .where((p) => p != null && '$p'.trim().isNotEmpty)
      .join(' ');
  return n.isNotEmpty ? n : (u['email'] as String? ?? u['uid'] as String? ?? '');
}

class _RequestCard extends StatefulWidget {
  const _RequestCard({required this.user});

  final Map<String, dynamic> user;

  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> {
  bool _busy = false;

  Map<String, dynamic> get u => widget.user;
  String get uid => u['uid'] as String? ?? '';

  Future<void> _run(Future<void> Function() action, String ok) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) AppSnackbar.success(context, ok);
    } catch (e) {
      if (mounted) {
        AppSnackbar.error(context, DeviceLockService.errorCode(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final at = u['deviceChangeRequestedAt'];
    final when = at is Timestamp ? at.toDate() : null;
    return Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.all(4.w),
      decoration: Ax.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_personName(u), style: Ax.heading),
          if (when != null)
            Text(
              '${when.day}/${when.month} ${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}',
              style: Ax.caption,
            ),
          SizedBox(height: 1.2.h),
          _row(PhosphorIconsDuotone.deviceMobile, L.t('Now on', 'حالياً على'),
              _deviceLabel(u['boundDevice'],
                  fallbackId: u['boundDeviceId'] as String? ?? '')),
          SizedBox(height: 0.6.h),
          _row(PhosphorIconsDuotone.deviceMobile, L.t('Wants', 'بدّه'),
              _deviceLabel(u['pendingDevice'],
                  fallbackId: u['pendingDeviceId'] as String? ?? ''),
              color: Ax.blueText),
          SizedBox(height: 1.6.h),
          Row(children: [
            Expanded(
              child: _btn(L.t('Approve', 'موافقة'), Ax.goodText, Ax.goodBg,
                  _busy
                      ? null
                      : () => _run(
                          () => DeviceLockService.decide(uid, approve: true),
                          L.t('Approved', 'تمت الموافقة'))),
            ),
            SizedBox(width: 2.w),
            Expanded(
              child: _btn(L.t('Reject', 'رفض'), Ax.warn, Ax.warnBg,
                  _busy
                      ? null
                      : () => _run(
                          () => DeviceLockService.decide(uid, approve: false),
                          L.t('Rejected', 'تم الرفض'))),
            ),
          ]),
          SizedBox(height: 0.8.h),
          Row(children: [
            TextButton.icon(
              onPressed: () => showDeviceHistorySheet(context, uid, _personName(u)),
              icon: const AppGlyph(PhosphorIconsDuotone.clockCounterClockwise),
              label: Text(L.t('History', 'السجل')),
            ),
            const Spacer(),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _run(() => DeviceLockService.resetBinding(uid),
                      L.t('Unbound', 'تم فك الربط')),
              child: Text(L.t('Unbind', 'فك الربط'),
                  style: const TextStyle(color: Ax.danger)),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _row(DuoIcon icon, String label, String value, {Color? color}) {
    return Row(children: [
      AppGlyph(icon, size: 15.sp, color: color ?? Ax.muted),
      SizedBox(width: 2.w),
      Text('$label: ', style: Ax.caption),
      Expanded(
        child: Text(
          value,
          style: Ax.body.copyWith(
            fontWeight: FontWeight.w800,
            color: color ?? Ax.ink,
          ),
        ),
      ),
    ]);
  }

  Widget _btn(String text, Color fg, Color bg, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(vertical: 1.2.h),
        decoration: BoxDecoration(
          color: onTap == null ? Ax.fill : bg,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w900,
            color: onTap == null ? Ax.muted : fg,
          ),
        ),
      ),
    );
  }
}

/// An account's device history (users/{uid}/deviceEvents), newest first.
Future<void> showDeviceHistorySheet(
  BuildContext context,
  String uid,
  String name,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('deviceEvents')
            .orderBy('at', descending: true)
            .limit(50)
            .snapshots(),
        builder: (ctx, snap) {
          final docs = snap.data?.docs ?? const [];
          return ListView(
            controller: scroll,
            padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
            children: [
              Text(L.t('Phones · $name', 'الأجهزة · $name'), style: Ax.title),
              SizedBox(height: 1.6.h),
              if (snap.connectionState == ConnectionState.waiting)
                const Center(child: CircularProgressIndicator(color: Ax.orange))
              else if (docs.isEmpty)
                Text(L.t('No history yet.', 'ما في سجل لسا.'), style: Ax.caption)
              else
                for (final d in docs) _eventTile(d.data()),
            ],
          );
        },
      ),
    ),
  );
}

Widget _eventTile(Map<String, dynamic> e) {
  final type = e['type'] as String? ?? '';
  final at = e['at'];
  final when = at is Timestamp ? at.toDate() : null;
  final device = (e['deviceName'] as String? ?? '').trim();
  final from = (e['fromDeviceName'] as String? ?? '').trim();
  final by = (e['byName'] as String? ?? '').trim();
  final (icon, color, title) = switch (type) {
    'bound' => (PhosphorIconsDuotone.link, Ax.goodText, L.t('First phone bound', 'انربط أول جهاز')),
    'transferred' => (PhosphorIconsDuotone.chatCircleText, Ax.blueText, L.t('Moved by the player (SMS)', 'نقله اللاعب (بكود SMS)')),
    'recovered' => (PhosphorIconsDuotone.lockOpen, Ax.blueText, L.t('Moved with a password reset', 'انتقل مع استرجاع كلمة السر')),
    'requested' => (PhosphorIconsDuotone.userCheck, Ax.warn, L.t('Asked for approval', 'طلب موافقة')),
    'approved' => (PhosphorIconsDuotone.checkCircle, Ax.goodText, L.t('Approved', 'انقبل')),
    'rejected' => (PhosphorIconsDuotone.xCircle, Ax.danger, L.t('Rejected', 'انرفض')),
    'reset' => (PhosphorIconsDuotone.linkBreak, Ax.danger, L.t('Unbound', 'انفكّ الربط')),
    _ => (PhosphorIconsDuotone.deviceMobile, Ax.muted, type),
  };
  final details = [
    if (device.isNotEmpty) device,
    if (from.isNotEmpty) L.t('from $from', 'من $from'),
    if (by.isNotEmpty) L.t('by $by', 'بواسطة $by'),
  ].join(' · ');
  return Padding(
    padding: EdgeInsets.only(bottom: 1.4.h),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppGlyph(icon, color: color, size: 17.sp),
        SizedBox(width: 3.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Ax.body.copyWith(fontWeight: FontWeight.w800)),
              if (details.isNotEmpty) Text(details, style: Ax.caption),
              if (when != null)
                Text(
                  '${when.day}/${when.month}/${when.year} ${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}',
                  style: Ax.caption,
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
