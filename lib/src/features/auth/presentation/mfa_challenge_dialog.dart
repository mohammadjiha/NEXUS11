import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../../../core/localization/app_localizations.dart';

/// Firebase keeps the first-factor session inside the resolver. No signed-in
/// application session is issued until resolveSignIn accepts the SMS proof.
Future<UserCredential> resolveMfaChallenge(
  BuildContext context,
  MultiFactorResolver resolver,
) async {
  final result = await showDialog<UserCredential>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _MfaChallenge(resolver: resolver),
  );
  if (result == null) {
    throw FirebaseAuthException(code: 'user-cancelled');
  }
  return result;
}

class _MfaChallenge extends StatefulWidget {
  const _MfaChallenge({required this.resolver});
  final MultiFactorResolver resolver;
  @override
  State<_MfaChallenge> createState() => _MfaChallengeState();
}

class _MfaChallengeState extends State<_MfaChallenge> {
  final _code = TextEditingController();
  String? _verificationId;
  String? _error;
  bool _busy = false;
  bool _resolving = false;
  bool _finished = false;
  Timer? _sendTimeout;

  @override
  void initState() {
    super.initState();
    _send();
  }

  @override
  void dispose() {
    _sendTimeout?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final phones = widget.resolver.hints.whereType<PhoneMultiFactorInfo>();
    if (phones.isEmpty) {
      setState(
        () => _error = L.t(
          'Contact support to recover your second factor.',
          'تواصل مع الدعم لاسترجاع وسيلة التحقق.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    _sendTimeout = Timer(const Duration(seconds: 30), () {
      if (mounted && !_finished && _verificationId == null) {
        _failed('network-request-failed');
      }
    });
    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        multiFactorSession: widget.resolver.session,
        multiFactorInfo: phones.first,
        verificationCompleted: _resolve,
        verificationFailed: (e) => _failed(e.code),
        codeSent: (id, _) {
          _sendTimeout?.cancel();
          if (!mounted || _finished) return;
          setState(() {
            _verificationId = id;
            _busy = false;
          });
        },
        codeAutoRetrievalTimeout: (id) {
          _sendTimeout?.cancel();
          if (!mounted || _finished) return;
          setState(() {
            _verificationId = id;
            _busy = false;
          });
        },
      );
    } on FirebaseAuthException catch (e) {
      _failed(e.code);
    } catch (_) {
      _failed('network-request-failed');
    }
  }

  void _failed(String code) {
    _sendTimeout?.cancel();
    if (!mounted || _finished) return;
    setState(() {
      _busy = false;
      _error = L.t(
        'Verification failed. Try again ($code).',
        'تعذّر التحقق. حاول مرة ثانية ($code).',
      );
    });
  }

  Future<void> _resolve(PhoneAuthCredential credential) async {
    if (_resolving || _finished || !mounted) return;
    _resolving = true;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.resolver.resolveSignIn(
        PhoneMultiFactorGenerator.getAssertion(credential),
      );
      _finished = true;
      if (mounted) Navigator.pop(context, result);
    } on FirebaseAuthException catch (e) {
      _failed(e.code);
    } catch (_) {
      _failed('network-request-failed');
    } finally {
      _resolving = false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(L.t('Verify your sign-in', 'تأكيد تسجيل الدخول')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            L.t(
              'Enter the 6-digit code sent to your enrolled phone.',
              'أدخل رمز التحقق من 6 أرقام المرسل لرقمك المسجّل.',
            ),
          ),
          TextField(
            controller: _code,
            enabled: !_busy,
            maxLength: 6,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            textDirection: TextDirection.ltr,
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) Text(_error!),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(L.t('Cancel', 'إلغاء')),
        ),
        TextButton(
          onPressed: _busy || _verificationId == null
              ? null
              : () {
                  if (!RegExp(r'^\d{6}$').hasMatch(_code.text.trim())) return;
                  _resolve(
                    PhoneAuthProvider.credential(
                      verificationId: _verificationId!,
                      smsCode: _code.text.trim(),
                    ),
                  );
                },
          child: Text(L.t('Verify', 'تأكيد')),
        ),
      ],
    ),
  );
}
