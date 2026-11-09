part of '../verify_phone_2fa_screen.dart';

/// Asks whether to leave the code screen, which signs out. True only when
/// the person chose to leave.
Future<bool> _askToLeave(BuildContext context) async {
  final leave = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5.w)),
      title: Text(
        'otp_abort_title'.tr(ctx),
        style: TextStyle(
          fontSize: 17.sp,
          fontWeight: FontWeight.w900,
          color: Hp.ink,
        ),
      ),
      content: Text(
        'otp_abort_body'.tr(ctx),
        style: TextStyle(fontSize: 14.sp, height: 1.55, color: Hp.inkSoft),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(
            'otp_abort_stay'.tr(ctx),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: Hp.muted,
            ),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(
            'otp_abort_leave'.tr(ctx),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w900,
              color: Hp.orangeText,
            ),
          ),
        ),
      ],
    ),
  );
  return leave ?? false;
}
