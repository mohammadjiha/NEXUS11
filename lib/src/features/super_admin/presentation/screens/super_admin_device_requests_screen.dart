import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/widgets/skeleton.dart';
import '../../data/super_admin_service.dart';

/// Super Admin panel for one-device-lock change requests. When a user tries to
/// sign in on a device other than their bound one, they're blocked and a
/// request lands here. The Super Admin can approve (switch the account to the
/// new device), reject (keep the old device), or fully unbind.
class SuperAdminDeviceRequestsScreen extends ConsumerWidget {
  const SuperAdminDeviceRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requestsAsync = ref.watch(deviceChangeRequestsProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF0E0E10),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0E0E10),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text('طلبات تغيير الجهاز',
            style:
                TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      ),
      body: requestsAsync.when(
        loading: () => const SkeletonListPage(count: 6),
        error: (e, _) => Center(
          child: Text('خطأ: $e',
              style: const TextStyle(color: Colors.white70)),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const Center(
              child: Text('لا توجد طلبات حالياً',
                  style: TextStyle(color: Colors.white54)),
            );
          }
          return ListView.builder(
            padding: EdgeInsets.all(4.w),
            itemCount: items.length,
            itemBuilder: (context, i) => _card(context, ref, items[i]),
          );
        },
      ),
    );
  }

  Widget _card(
      BuildContext context, WidgetRef ref, Map<String, dynamic> u) {
    final uid = u['uid'] as String? ?? '';
    final name = [u['firstName'], u['lastName']]
        .where((p) => p != null && '$p'.trim().isNotEmpty)
        .join(' ');
    final email = u['email'] as String? ?? '';
    final bound = (u['boundDeviceId'] as String?) ?? '—';
    final pending = (u['pendingDeviceId'] as String?) ?? '—';

    String short(String s) => s.length > 14 ? '${s.substring(0, 14)}…' : s;

    Future<void> run(Future<void> Function() action, String okMsg) async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await action();
        messenger.showSnackBar(SnackBar(content: Text(okMsg)));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    }

    return Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name.isEmpty ? (email.isEmpty ? uid : email) : name,
            style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Colors.white),
          ),
          if (email.isNotEmpty)
            Text(email,
                style: TextStyle(fontSize: 11.sp, color: Colors.white54)),
          SizedBox(height: 1.h),
          Text('الجهاز الحالي: ${short(bound)}',
              style: TextStyle(fontSize: 11.sp, color: Colors.white60)),
          Text('الجهاز الجديد المطلوب: ${short(pending)}',
              style: TextStyle(
                  fontSize: 11.sp, color: const Color(0xFF5BA8FF))),
          SizedBox(height: 1.5.h),
          Row(
            children: [
              Expanded(
                child: _btn('موافقة', const Color(0xFF34C759),
                    () => run(() => approveDeviceChange(uid), 'تمت الموافقة')),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: _btn('رفض', const Color(0xFFFF9500),
                    () => run(() => rejectDeviceChange(uid), 'تم الرفض')),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: _btn('فك الربط', const Color(0xFFFF3B30),
                    () => run(() => resetDeviceBinding(uid), 'تم فك الربط')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _btn(String label, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(vertical: 1.1.h),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(2.w),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(
          label,
          style: TextStyle(
              fontSize: 11.sp, fontWeight: FontWeight.w800, color: color),
        ),
      ),
    );
  }
}
