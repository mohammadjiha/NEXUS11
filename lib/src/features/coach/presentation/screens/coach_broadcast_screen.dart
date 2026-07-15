import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/widgets/app_snackbar.dart';

/// Lets a coach send an alert / message to their assigned players. The message
/// is delivered as a push notification WITH SOUND (via the coachBroadcastToPlayers
/// Cloud Function → onNotificationCreated trigger), so players actually notice it.
class CoachBroadcastScreen extends StatefulWidget {
  const CoachBroadcastScreen({super.key});

  @override
  State<CoachBroadcastScreen> createState() => _CoachBroadcastScreenState();
}

class _CoachBroadcastScreenState extends State<CoachBroadcastScreen> {
  static const _bg = Color(0xFFF5F5F7);
  static const _card = Colors.white;
  static const _ink = Color(0xFF1C1C1E);
  static const _ink2 = Color(0xFF6E6E73);
  static const _line = Color(0xFFE5E5EA);

  // (type, emoji, arLabel, enLabel, color)
  static const _types = [
    ('general', '📢', 'عام', 'General', Color(0xFF007AFF)),
    ('alert', '⚠️', 'تنبيه', 'Alert', Color(0xFFFF9500)),
    ('payment', '💰', 'دفع', 'Payment', Color(0xFF34C759)),
    ('event', '🎉', 'فعالية', 'Event', Color(0xFFAF52DE)),
  ];

  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  String _type = 'general';
  bool _sending = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (title.isEmpty || body.isEmpty) {
      AppSnackbar.warning(
          context, L.t('Title and message are required', 'العنوان والرسالة مطلوبين'));
      return;
    }
    setState(() => _sending = true);
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('coachBroadcastToPlayers')
          .call({'title': title, 'body': body, 'type': _type});
      final sent = (res.data as Map?)?['sent'] ?? 0;
      if (!mounted) return;
      AppSnackbar.success(
          context, L.t('Sent to $sent players ✅', 'تم الإرسال لـ $sent لاعب ✅'));
      _titleCtrl.clear();
      _bodyCtrl.clear();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        AppSnackbar.error(context,
            '${L.t('Send failed', 'فشل الإرسال')}: ${e.toString()}');
        setState(() => _sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: _ink),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          L.t('Alert my Players', 'تنبيه لاعبيّ'),
          style: TextStyle(
              color: _ink, fontSize: 18.sp, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
        children: [
          Text(
            L.t('The message is delivered as a push notification with sound so your players notice it.',
                'الرسالة توصل كإشعار على الجهاز مع صوت عشان اللاعبين ينتبهوا لها.'),
            style: TextStyle(color: _ink2, fontSize: 12.5.sp, height: 1.5),
          ),
          SizedBox(height: 2.5.h),
          Text(L.t('Type', 'النوع'),
              style: TextStyle(
                  color: _ink, fontSize: 13.sp, fontWeight: FontWeight.w700)),
          SizedBox(height: 1.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: _types.map((t) {
              final selected = _type == t.$1;
              return GestureDetector(
                onTap: () => setState(() => _type = t.$1),
                child: Container(
                  padding:
                      EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
                  decoration: BoxDecoration(
                    color: selected ? t.$5 : _card,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: selected ? t.$5 : _line),
                  ),
                  child: Text(
                    '${t.$2} ${L.t(t.$4, t.$3)}',
                    style: TextStyle(
                        color: selected ? Colors.white : _ink2,
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w700),
                  ),
                ),
              );
            }).toList(),
          ),
          SizedBox(height: 2.5.h),
          _field(_titleCtrl, L.t('Title', 'العنوان'), false),
          SizedBox(height: 1.5.h),
          _field(_bodyCtrl, L.t('Message', 'الرسالة'), true),
          SizedBox(height: 3.h),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _sending ? null : _send,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF007AFF),
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(vertical: 1.9.h),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w)),
              ),
              icon: _sending
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.notifications_active_rounded),
              label: Text(
                _sending ? L.t('Sending…', 'جارٍ الإرسال…') : L.t('Send', 'إرسال'),
                style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(TextEditingController c, String label, bool multiline) {
    return TextField(
      controller: c,
      maxLines: multiline ? 5 : 1,
      minLines: multiline ? 3 : 1,
      style: TextStyle(color: _ink, fontSize: 14.sp),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: _ink2, fontSize: 13.sp),
        filled: true,
        fillColor: _card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3.w),
          borderSide: const BorderSide(color: _line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3.w),
          borderSide: const BorderSide(color: _line),
        ),
      ),
    );
  }
}
