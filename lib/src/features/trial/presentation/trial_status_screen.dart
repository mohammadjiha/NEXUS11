import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../auth/data/auth_repository.dart';
import '../data/trial_service.dart';
import '../domain/trial_info.dart';

/// Where a requester waits: their own request and its status, nothing else.
///
/// The router sends a phone-verified person with no account here (see
/// app_router.dart, `needsTrialStatus`). Once a super admin approves, the
/// server creates their account and the router moves them on by itself.
class TrialStatusScreen extends ConsumerStatefulWidget {
  const TrialStatusScreen({super.key});

  @override
  ConsumerState<TrialStatusScreen> createState() => _TrialStatusScreenState();
}

class _TrialStatusScreenState extends ConsumerState<TrialStatusScreen> {
  final _answer = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  Future<void> _sendAnswer(String requestId) async {
    final text = _answer.text.trim();
    if (text.isEmpty) return;
    setState(() => _busy = true);
    try {
      await TrialService.answer(requestId, text);
      _answer.clear();
      if (mounted) AppSnackbar.success(context, L.t('Your reply reached the NEXUS team', 'وصل ردّك لفريق NEXUS'));
    } on FirebaseFunctionsException catch (e) {
      if (mounted) AppSnackbar.error(context, e.message ?? L.t("That didn't work, try again", 'ما زبط، جرّب كمان مرة'));
    } catch (caught) {
      logIgnoredError(caught, 'trial.trial_status_screen');
      if (mounted) AppSnackbar.error(context, L.t("That didn't work, try again", 'ما زبط، جرّب كمان مرة'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    await ref.read(authRepositoryProvider).endSession();
    if (mounted) context.go('/onboarding');
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(myTrialRequestProvider);
    final r = async.asData?.value;
    final status = r?['status'] as String?;

    final (DuoIcon icon, Color color, String title, String body) = switch (status) {
      null => (
          PhosphorIconsDuotone.clipboardText,
          Hp.muted,
          L.t('No trial request', 'ما في طلب تجربة'),
          L.t("Your number is verified, but we haven't received a request from you. Request a NEXUS trial here.", 'تحقق رقمك، بس ما وصلنا طلب منك. اطلب تجربة NEXUS من هون.'),
        ),
      TrialStatus.pending => (
          PhosphorIconsDuotone.envelopeOpen,
          Hp.goodText,
          L.t('Your request was received', 'وصل طلبك بنجاح'),
          L.t("Your request is now waiting for the NEXUS team to review it. We'll notify you when it's approved or if we need more information.", 'طلبك الآن بانتظار مراجعة فريق NEXUS. سنرسل لك إشعارًا عند الموافقة أو إذا احتجنا معلومات إضافية.'),
        ),
      TrialStatus.needsInfo => (
          PhosphorIconsDuotone.question,
          Hp.warn,
          L.t('We need something from you', 'نحتاج معلومة منك'),
          L.t('The NEXUS team has a question about your request. Reply below and your request goes back to review.', 'فريق NEXUS عنده سؤال عن طلبك. ردّ عليه تحت ويرجع طلبك للمراجعة.'),
        ),
      TrialStatus.approved || TrialStatus.active => (
          PhosphorIconsDuotone.confetti,
          Hp.goodText,
          L.t('Your trial is approved 🎉', 'تمت الموافقة على تجربتك 🎉'),
          L.t("Sign in now with your email and password and start your NEXUS trial. You'll find the trial end date in your profile.", 'ادخل الآن بإيميلك وكلمة السر وابدأ تجربتك في NEXUS. ستجد تاريخ انتهاء التجربة في ملفك الشخصي.'),
        ),
      TrialStatus.rejected => (
          PhosphorIconsDuotone.prohibit,
          Hp.danger,
          L.t("Your request wasn't approved", 'ما تمت الموافقة على طلبك'),
          L.t('Thanks for your interest in NEXUS. If you join a club that uses NEXUS, the club opens an account for you.', 'شكرًا لاهتمامك بـ NEXUS. إذا انضميت لنادٍ يستعمل NEXUS، النادي بيفتحلك حساب.'),
        ),
      _ => (
          PhosphorIconsDuotone.timer,
          Hp.muted,
          L.t('Trial ended', 'انتهت التجربة'),
          L.t('Your account is kept. Contact NEXUS or join a club to continue.', 'حسابك محفوظ. تواصل مع NEXUS أو انضم لنادٍ لتكمل.'),
        ),
    };

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: SafeArea(
          child: async.isLoading
              ? const Center(child: CircularProgressIndicator(color: Hp.orange))
              : ListView(
                  padding: EdgeInsets.fromLTRB(5.w, 4.h, 5.w, 4.h),
                  children: [
                    Text(L.t('NEXUS trial request', 'طلب تجربة NEXUS'),
                        style: TextStyle(
                            fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.muted)),
                    SizedBox(height: 2.h),
                    Container(
                      decoration: Hp.card,
                      padding: EdgeInsets.all(5.w),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppGlyph(icon, color: color, size: 30.sp),
                          SizedBox(height: 1.5.h),
                          Text(title,
                              style: TextStyle(
                                  fontSize: 19.sp,
                                  fontWeight: FontWeight.w900,
                                  color: Hp.ink)),
                          SizedBox(height: 1.h),
                          Text(body,
                              style: TextStyle(
                                  fontSize: 14.sp, color: Hp.inkSoft, height: 1.6)),
                          if (status != null) ...[
                            SizedBox(height: 1.6.h),
                            _Pill(TrialStatus.label(status), color: color),
                          ],
                          if (status == TrialStatus.rejected &&
                              (r?['rejectReason'] as String? ?? '').isNotEmpty) ...[
                            SizedBox(height: 1.6.h),
                            Text(L.t("Reason: ${r!['rejectReason']}", 'السبب: ${r['rejectReason']}'),
                                style: TextStyle(fontSize: 14.sp, color: Hp.inkSoft)),
                          ],
                        ],
                      ),
                    ),
                    if (status == TrialStatus.needsInfo) ...[
                      SizedBox(height: 2.h),
                      Container(
                        decoration: Hp.card,
                        padding: EdgeInsets.all(4.w),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(L.t('Question from the NEXUS team', 'سؤال فريق NEXUS'),
                                style: TextStyle(
                                    fontSize: 12.5.sp,
                                    fontWeight: FontWeight.w800,
                                    color: Hp.muted)),
                            SizedBox(height: 0.6.h),
                            Text('${r?['infoQuestion'] ?? ''}',
                                style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w700,
                                    color: Hp.ink)),
                            SizedBox(height: 1.5.h),
                            TextField(
                              controller: _answer,
                              maxLines: 4,
                              minLines: 2,
                              maxLength: 500,
                              decoration: InputDecoration(
                                hintText: L.t('Write your reply', 'اكتب ردّك'),
                                filled: true,
                                fillColor: Hp.fill,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                            SizedBox(height: 1.h),
                            FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: Hp.orange),
                              onPressed: _busy ? null : () => _sendAnswer('${r!['id']}'),
                              child: Text(_busy ? '...' : L.t('Send reply', 'أرسل الرد'),
                                  style: TextStyle(
                                      fontSize: 14.sp, fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (status == null) ...[
                      SizedBox(height: 2.h),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Hp.orange,
                          padding: EdgeInsets.symmetric(vertical: 1.6.h),
                        ),
                        onPressed: () => context.go('/trial_request'),
                        child: Text(L.t('Request a NEXUS trial', 'اطلب تجربة NEXUS'),
                            style:
                                TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800)),
                      ),
                    ],
                    SizedBox(height: 3.h),
                    OutlinedButton(
                      onPressed: _signOut,
                      child: Text(L.t('Sign out', 'خروج'),
                          style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.5.h),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(text,
            style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: color)),
      );
}
