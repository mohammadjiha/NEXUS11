import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';

import '../../auth/data/auth_repository.dart';
import '../data/trial_service.dart';

/// Reached only after the router's identity, account and consent gates.
/// The live profile snapshot moves the user on after server confirmation.
class TrialStartScreen extends ConsumerStatefulWidget {
  const TrialStartScreen({super.key});

  @override
  ConsumerState<TrialStartScreen> createState() => _TrialStartScreenState();
}

class _TrialStartScreenState extends ConsumerState<TrialStartScreen> {
  bool _busy = true;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await ref.read(trialStarterProvider)();
      if (mounted) {
        setState(
          () => _message = L.t(
            'Activation confirmed. Waiting for your account to sync. You can retry safely.',
            'تم تأكيد التفعيل. بانتظار مزامنة حسابك، ويمكنك إعادة المحاولة بأمان.',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = L.t(
            'Could not confirm activation. Check your connection and retry. Retrying will not restart the trial.',
            'تعذّر تأكيد التفعيل. تأكد من الاتصال وأعد المحاولة. إعادة المحاولة لا تعيد بدء مدة التجربة.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(L.t('Starting your trial', 'بدء تجربتك')),
      automaticallyImplyLeading: false,
    ),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_busy) const CircularProgressIndicator(),
            const SizedBox(height: 20),
            Text(
              _message ?? L.t('Preparing your trial…', 'جارٍ تجهيز تجربتك…'),
              textAlign: TextAlign.center,
            ),
            if (!_busy)
              FilledButton(
                onPressed: _start,
                child: Text(L.t('Retry', 'إعادة المحاولة')),
              ),
            TextButton(
              onPressed: () => ref.read(authRepositoryProvider).endSession(),
              child: Text(L.t('Sign out', 'تسجيل الخروج')),
            ),
          ],
        ),
      ),
    ),
  );
}
