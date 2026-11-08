part of '../forgot_phone_screen.dart';

extension _ForgotPhoneEmailRecovery on _ForgotPhoneScreenState {
  Future<void> _recoverByEmail() async {
    final controller = TextEditingController();
    final email = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          L.t('Recover by email', 'استرجاع الحساب بالبريد الإلكتروني'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              L.t(
                'For this account, confirm ownership through your email. Enter your account email to request a recovery link, or contact your gym if you cannot access it.',
                'لحماية هذا الحساب، أكّد ملكيته من بريدك الإلكتروني. أدخل بريد الحساب لطلب رابط استرجاع، أو تواصل مع النادي إذا ما بتقدر توصله.',
              ),
            ),
            TextField(
              controller: controller,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: L.t('Email', 'البريد الإلكتروني'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.contains('@') && value.length <= 254) {
                Navigator.pop(ctx, value);
              }
            },
            child: Text(L.t('Send link', 'إرسال الرابط')),
          ),
        ],
      ),
    );
    // A dialog's reverse transition may still reference its controller.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    if (email == null || !mounted) return;
    _rebuild(() => _isLoading = true);
    try {
      await ref.read(authRepositoryProvider).sendPasswordResetEmail(email);
    } on FirebaseAuthException catch (e) {
      // Never disclose whether an email address exists.
      if (e.code != 'user-not-found') {
        if (mounted) _rebuild(() => _error = 'generic_error_retry'.tr(context));
        return;
      }
    } finally {
      if (mounted) _rebuild(() => _isLoading = false);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          L.t(
            'If the email can receive recovery links, check its inbox.',
            'إذا البريد مؤهل لاسترجاع الحساب، راجع رسائله لرابط الاسترجاع.',
          ),
        ),
      ),
    );
  }
}
