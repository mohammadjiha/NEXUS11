import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../feedback/data/feedback_repository.dart';
import '../../../payment/super_admin_invoices_screen.dart';
import '../../data/super_admin_service.dart';
import 'create_gym_screen.dart';
import 'shop_products_screen.dart';
import 'super_admin_consents_screen.dart';
import 'super_admin_device_requests_screen.dart';
import 'super_admin_feedback_screen.dart';
import 'super_admin_gym_detail_screen.dart';
import 'super_admin_sent_messages_screen.dart';

class SuperAdminDashboardScreen extends ConsumerWidget {
  const SuperAdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final gymsAsync = ref.watch(allGymsStreamProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      body: SafeArea(
        child: Column(
          children: [
            _buildTopbar(context, ref, user?.firstName ?? 'Super Admin'),
            Expanded(
              child: gymsAsync.when(
                loading: () => const SkeletonListPage(),
                error: (e, _) => Center(
                  child: Text(
                    L.t('Error: $e', 'خطأ: $e'),
                    style: TextStyle(color: Colors.white54, fontSize: 10.sp),
                  ),
                ),
                data: (gyms) => gyms.isEmpty
                    ? _buildEmpty(context)
                    : _buildGymList(context, ref, gyms),
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Hp.danger,
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const CreateGymScreen()),
        ),
        icon: const Icon(Icons.add_rounded, color: Colors.white),
        label: Text(
          L.t('New club', 'نادي جديد'),
          style: TextStyle(
            color: Colors.white,
            fontSize: 11.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  // ── Topbar ────────────────────────────────────────────────────────────────

  Widget _buildTopbar(BuildContext context, WidgetRef ref, String name) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SUPER ADMIN',
                style: TextStyle(
                  fontSize: 8.sp,
                  fontWeight: FontWeight.w600,
                  color: Hp.danger.withValues(alpha: 0.7),
                  letterSpacing: 0.5,
                ),
              ),
              Text(
                'App Control Center 🔑',
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(
            children: [
              GestureDetector(
                onTap: () => _showBroadcastSheet(context, ref),
                child: Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: Hp.warn.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.campaign_rounded,
                          color: Hp.warn,
                          size: 11.sp),
                      SizedBox(width: 1.w),
                      Text(
                        L.t('Broadcast', 'إشعار عام'),
                        style: TextStyle(
                            fontSize: 9.sp,
                            fontWeight: FontWeight.w700,
                            color: Hp.warn),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        const SuperAdminSentMessagesScreen(),
                  ),
                ),
                child: Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: const Color(0xFF5BA8FF).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.send_rounded,
                          color: const Color(0xFF5BA8FF),
                          size: 11.sp),
                      SizedBox(width: 1.w),
                      Text(
                        L.t('Sent messages', 'الرسائل المرسلة'),
                        style: TextStyle(
                            fontSize: 9.sp,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF5BA8FF)),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              // Invoices button
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const SuperAdminInvoicesScreen(),
                  ),
                ),
                child: Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: Hp.good.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.receipt_long,
                          color: Hp.good,
                          size: 11.sp),
                      SizedBox(width: 1.w),
                      Text(
                        L.t('Invoices', 'الفواتير'),
                        style: TextStyle(
                            fontSize: 9.sp,
                            fontWeight: FontWeight.w700,
                            color: Hp.good),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              // Shop products button
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ShopProductsScreen(),
                  ),
                ),
                child: Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: Hp.warn.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.shopping_bag_rounded,
                          color: Hp.warn,
                          size: 11.sp),
                      SizedBox(width: 1.w),
                      Text(
                        L.t('Nexus shop', 'متجر Nexus'),
                        style: TextStyle(
                            fontSize: 9.sp,
                            fontWeight: FontWeight.w700,
                            color: Hp.warn),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              // Device-change requests button (with pending count badge)
              Consumer(builder: (context, ref, _) {
                final count = ref
                        .watch(deviceChangeRequestsProvider)
                        .asData
                        ?.value
                        .length ??
                    0;
                return GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          const SuperAdminDeviceRequestsScreen(),
                    ),
                  ),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: 3.w, vertical: 1.h),
                    decoration: BoxDecoration(
                      color: Hp.danger.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.devices_rounded,
                            color: Hp.danger, size: 11.sp),
                        SizedBox(width: 1.w),
                        Text(
                          count > 0 ? L.t('Machines ($count)', 'الأجهزة ($count)') : L.t('Machines', 'الأجهزة'),
                          style: TextStyle(
                              fontSize: 9.sp,
                              fontWeight: FontWeight.w700,
                              color: Hp.danger),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              SizedBox(width: 2.w),
              // Feedback / support inbox button
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const SuperAdminFeedbackScreen(),
                  ),
                ),
                child: Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: const Color(0xFFAF52DE).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.support_agent_rounded,
                          color: const Color(0xFFAF52DE), size: 11.sp),
                      SizedBox(width: 1.w),
                      Consumer(builder: (context, ref, _) {
                        final n = ref.watch(superAdminInboxCountProvider)
                                .asData?.value ?? 0;
                        return Text(
                        n > 0 ? L.t('Feedback ($n)', 'الملاحظات ($n)') : L.t('Feedback', 'الملاحظات'),
                        style: TextStyle(
                            fontSize: 9.sp,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFFAF52DE)),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              // Legal consent log button
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const SuperAdminConsentsScreen(),
                  ),
                ),
                child: Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: Hp.good.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.verified_user_rounded,
                          color: Hp.good, size: 11.sp),
                      SizedBox(width: 1.w),
                      Text(
                        L.t('Approvals', 'الموافقات'),
                        style: TextStyle(
                            fontSize: 9.sp,
                            fontWeight: FontWeight.w700,
                            color: Hp.good),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              GestureDetector(
                onTap: () => ref.read(authRepositoryProvider).signOut(),
                child: Container(
                  padding: EdgeInsets.all(2.5.w),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.logout_rounded,
                    color: Colors.white54,
                    size: 14.sp,
                  ),
                ),
              ),
            ],
          ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Gym list ──────────────────────────────────────────────────────────────

  Widget _buildGymList(
      BuildContext context, WidgetRef ref, List<Map<String, dynamic>> gyms) {
    return ListView(
      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 12.h),
      children: [
        _buildStatsStrip(gyms.length),
        SizedBox(height: 2.h),
        Text(
          L.t('Clubs (${gyms.length})', 'الأندية (${gyms.length})'),
          style: TextStyle(
            fontSize: 10.sp,
            fontWeight: FontWeight.w700,
            color: Colors.white54,
            letterSpacing: 0.3,
          ),
        ),
        SizedBox(height: 1.h),
        ...gyms.map((gym) => _buildGymCard(context, ref, gym)),
      ],
    );
  }

  Widget _buildStatsStrip(int total) {
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Hp.danger, Color(0xFFC0392B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Row(
        children: [
          _stripStat(total.toString(), L.t('Total clubs', 'إجمالي الأندية')),
          _vDivider(),
          _stripStat(L.t('Active', 'نشط'), L.t('Status', 'الحالة')),
          _vDivider(),
          _stripStat('∞', L.t('Capacity', 'السعة')),
        ],
      ),
    );
  }

  Widget _stripStat(String val, String lbl) => Expanded(
        child: Column(
          children: [
            Text(
              val,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                height: 1,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              lbl,
              style: TextStyle(
                fontSize: 7.sp,
                color: Colors.white60,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Widget _vDivider() => Container(
        width: 0.5,
        height: 5.h,
        color: Colors.white24,
        margin: EdgeInsets.symmetric(horizontal: 2.w),
      );

  Widget _buildGymCard(
      BuildContext context, WidgetRef ref, Map<String, dynamic> gym) {
    final name     = gym['name'] as String? ?? 'Unknown';
    final id       = gym['id'] as String? ?? '';
    final city     = gym['city'] as String? ?? '';
    final isActive = gym['isActive'] as bool? ?? true;
    final commissionOn = gym['commissionEnabled'] != false; // default ON

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SuperAdminGymDetailScreen(gym: gym),
        ),
      ),
      child: Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08), width: 0.5),
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Row(
        children: [
          Container(
            width: 11.w,
            height: 11.w,
            decoration: BoxDecoration(
              color: Hp.danger.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(3.w),
            ),
            alignment: Alignment.center,
            child: Text('🏋️', style: TextStyle(fontSize: 14.sp)),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 0.3.h),
                Text(
                  'ID: $id  •  $city',
                  style: TextStyle(
                    fontSize: 8.sp,
                    color: Colors.white38,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          // Commission toggle (ON/OFF) — super admin decides if the gym pays.
          GestureDetector(
            onTap: () => ref
                .read(superAdminServiceProvider)
                .setGymCommission(id, !commissionOn),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.5.h),
              decoration: BoxDecoration(
                color: commissionOn
                    ? const Color(0xFF5BA8FF).withValues(alpha: 0.18)
                    : Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: commissionOn
                      ? const Color(0xFF5BA8FF).withValues(alpha: 0.5)
                      : Colors.white24,
                ),
              ),
              child: Text(
                commissionOn ? L.t('Commission ON', 'عمولة ON') : L.t('Commission OFF', 'عمولة OFF'),
                style: TextStyle(
                  fontSize: 8.sp,
                  fontWeight: FontWeight.w800,
                  color: commissionOn
                      ? const Color(0xFF5BA8FF)
                      : Colors.white38,
                ),
              ),
            ),
          ),
          SizedBox(width: 2.w),
          // Status badge
          Container(
            padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.5.h),
            decoration: BoxDecoration(
              color: isActive
                  ? Hp.good.withValues(alpha: 0.15)
                  : Colors.red.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              isActive ? L.t('Active', 'نشط') : L.t('Suspended', 'موقوف'),
              style: TextStyle(
                fontSize: 8.sp,
                fontWeight: FontWeight.w700,
                color: isActive
                    ? Hp.good
                    : Hp.danger,
              ),
            ),
          ),
          SizedBox(width: 2.w),
          Icon(Icons.chevron_right_rounded, color: Colors.white24, size: 16.sp),
        ],
      ),
      ),
    );
  }

  // ── Broadcast sheet ───────────────────────────────────────────────────────

  void _showBroadcastSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      useSafeArea: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const SuperAdminBroadcastSheet(),
    );
  }

  // ── Empty state ───────────────────────────────────────────────────────────

  Widget _buildEmpty(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('🏗️', style: TextStyle(fontSize: 40.sp)),
          SizedBox(height: 2.h),
          Text(
            L.t('No clubs yet', 'لا يوجد أندية بعد'),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            L.t('Tap + to create the first club', 'اضغط + لإنشاء أول نادي'),
            style: TextStyle(fontSize: 11.sp, color: Colors.white38),
          ),
        ],
      ),
    );
  }
}

// ─── Broadcast Sheet ──────────────────────────────────────────────────────────

class SuperAdminBroadcastSheet extends StatefulWidget {
  const SuperAdminBroadcastSheet({super.key});

  @override
  State<SuperAdminBroadcastSheet> createState() => SuperAdminBroadcastSheetState();
}

class SuperAdminBroadcastSheetState extends State<SuperAdminBroadcastSheet> {
  final _titleCtrl = TextEditingController();
  final _bodyCtrl  = TextEditingController();
  bool _loading    = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final title = _titleCtrl.text.trim();
    final body  = _bodyCtrl.text.trim();
    if (title.isEmpty || body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.t('Please fill in the title and the text', 'يرجى ملء العنوان والنص'))),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      final fn = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('broadcastToAllUsers');
      final result = await fn.call({
        'title': title,
        'body':  body,
        'type':  'broadcast',
        'route': '/dashboard',
      });
      final data = result.data as Map?;
      final sentCount = (data?['sentCount'] as num?)?.toInt() ?? 0;
      // Everyone gets the in-app copy; only accounts with a device token get
      // a notification outside the app. Said separately, because "sent to
      // 269" read as 269 phones ringing when most of them could not.
      final reachable = (data?['reachable'] as num?)?.toInt();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 8),
            content: Text(reachable == null
                ? L.t('✅ Sent to $sentCount users', '✅ تم الإرسال إلى $sentCount مستخدم')
                : L.t("✅ Reached $sentCount in the app, and $reachable as a phone notification.${sentCount - reachable > 0 ? ' The rest (${sentCount - reachable}) have notifications off — they see it when they open the app.' : ''}", '✅ وصل داخل التطبيق لـ $sentCount، وكإشعار على الجوال لـ $reachable.'
                    '${sentCount - reachable > 0 ? ' الباقي (${sentCount - reachable}) ما عندهم إشعارات مفعّلة — بيشوفوه لما يفتحوا التطبيق.' : ''}')),
            backgroundColor: Ax.good,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(L.t('Error: $e', 'خطأ: $e')),
            backgroundColor: Ax.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Ax.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        left: 5.w,
        right: 5.w,
        top: 2.h,
        bottom: MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            2.h,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Handle
          Center(
            child: Container(
              width: 10.w,
              height: 0.4.h,
              decoration: BoxDecoration(
                color: Ax.faint,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          SizedBox(height: 2.h),

          // Header
          Row(children: [
            Container(
              padding: EdgeInsets.all(2.w),
              decoration: BoxDecoration(
                color: Ax.orange.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Icon(Icons.campaign_rounded,
                  color: Ax.orange, size: 14.sp),
            ),
            SizedBox(width: 3.w),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(L.t('Broadcast 📢', 'إشعار عام 📢'),
                  style: TextStyle(
                      color: Ax.ink,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800)),
              Text(L.t('It reaches every app user', 'سيصل لجميع مستخدمي التطبيق'),
                  style: TextStyle(color: Ax.muted, fontSize: 13.sp)),
            ]),
          ]),
          SizedBox(height: 2.5.h),

          // Title field
          _label(L.t('Title', 'العنوان')),
          SizedBox(height: 0.8.h),
          _field(_titleCtrl, L.t('e.g. A new app update 🎉', 'مثال: تحديث جديد في التطبيق 🎉'), maxLines: 1),
          SizedBox(height: 1.5.h),

          // Body field
          _label(L.t('Text', 'النص')),
          SizedBox(height: 0.8.h),
          _field(_bodyCtrl, L.t('Write the notification here...', 'اكتب محتوى الإشعار هنا...'), maxLines: 4),
          SizedBox(height: 2.h),

          // Warning banner
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
            decoration: BoxDecoration(
              color: Ax.orange.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(2.w),
              border: Border.all(
                  color: Ax.orange.withValues(alpha: 0.2)),
            ),
            child: Row(children: [
              Icon(Icons.warning_amber_rounded,
                  color: Ax.orange, size: 12.sp),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  L.t('Every coach, admin and member in every club will get this notification.', 'سيتلقى هذا الإشعار جميع المدربين والمشرفين والمشتركين في جميع الأندية.'),
                  style: TextStyle(
                      color: Ax.orange.withValues(alpha: 0.8),
                      fontSize: 13.sp,
                      height: 1.4),
                ),
              ),
            ]),
          ),
          SizedBox(height: 2.h),

          // Send button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _loading ? null : _send,
              style: ElevatedButton.styleFrom(
                backgroundColor: Ax.orange,
                disabledBackgroundColor: Ax.fill,
                padding: EdgeInsets.symmetric(vertical: 1.8.h),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w)),
              ),
              child: _loading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : Text(L.t('Send to everyone', 'إرسال للجميع'),
                      style: TextStyle(
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String text) => Text(
        text,
        style: TextStyle(
            color: Ax.muted,
            fontSize: 13.sp,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3),
      );

  Widget _field(TextEditingController ctrl, String hint,
      {required int maxLines}) =>
      TextField(
        controller: ctrl,
        maxLines: maxLines,
        style: TextStyle(color: Ax.ink, fontSize: 13.5.sp),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle:
              TextStyle(color: Ax.faint, fontSize: 13.5.sp),
          filled: true,
          fillColor: Ax.fill,
          contentPadding:
              EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(2.5.w),
            borderSide: const BorderSide(color: Ax.line),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(2.5.w),
            borderSide: const BorderSide(color: Ax.line),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(2.5.w),
            borderSide:
                const BorderSide(color: Ax.orange, width: 1.2),
          ),
        ),
      );
}
