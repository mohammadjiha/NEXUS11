part of '../super_admin_dashboard_screen.dart';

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
      final data = await ProviderScope.containerOf(context, listen: false)
          .read(superAdminRepositoryProvider)
          .callFunction('broadcastToAllUsers', {
        'title': title,
        'body':  body,
        'type':  'broadcast',
        'route': '/dashboard',
      });
      final sentCount = (data['sentCount'] as num?)?.toInt() ?? 0;
      // Everyone gets the in-app copy; only accounts with a device token get
      // a notification outside the app. Said separately, because "sent to
      // 269" read as 269 phones ringing when most of them could not.
      final reachable = (data['reachable'] as num?)?.toInt();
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
