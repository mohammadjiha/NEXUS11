import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/nexus_athletic.dart';
import '../../core/router/app_router.dart' show completeLogin2FA;
import '../../core/services/device_id_service.dart';
import '../../core/widgets/app_snackbar.dart';
import '../../core/widgets/logout_loader.dart';
import '../auth/presentation/controllers/auth_controller.dart';
import '../user/presentation/widgets/account_block_layout.dart';
import 'device_lock_service.dart';

/// "Your account is open on another phone" — where a player lands on a phone
/// that isn't the one their account is bound to (the router sends them here
/// for every way of signing in, and the moment the account moves away).
///
/// Three ways on:
///  * move the account here with a code to the account's number — twice
///    every 30 days, no one else involved;
///  * ask the gym (or the super admin) to approve this phone;
///  * sign out.
/// The screen closes by itself when the account is bound to this phone: the
/// router follows the user document.
class DeviceLockedScreen extends ConsumerStatefulWidget {
  const DeviceLockedScreen({super.key});

  @override
  ConsumerState<DeviceLockedScreen> createState() => _DeviceLockedScreenState();
}

enum _Step { idle, sending, code, verifying }

class _DeviceLockedScreenState extends ConsumerState<DeviceLockedScreen> {
  DeviceLockStatus? _status;
  String _localId = '';
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _docSub;
  Map<String, dynamic> _doc = const {};

  _Step _step = _Step.idle;
  String? _verificationId;
  String _phone = '';
  String? _message;
  bool _messageIsError = false;
  bool _requesting = false;
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      _docSub = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .snapshots()
          .listen((s) {
        if (mounted) setState(() => _doc = s.data() ?? const {});
      }, onError: (Object _) {});
    }
  }

  Future<void> _load() async {
    final d = await DeviceIdService.identity();
    final s = await DeviceLockService.checkIn();
    if (!mounted) return;
    setState(() {
      _localId = d.id;
      _status = s;
    });
  }

  @override
  void dispose() {
    _docSub?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _say(String text, {bool error = false}) {
    setState(() {
      _message = text;
      _messageIsError = error;
    });
  }

  // ── Move the account here (SMS) ─────────────────────────────────────────

  Future<void> _startTransfer() async {
    setState(() {
      _step = _Step.sending;
      _message = null;
    });
    DeviceLockStatus s;
    try {
      s = await DeviceLockService.startTransfer();
    } catch (e) {
      final code = DeviceLockService.errorCode(e);
      setState(() => _step = _Step.idle);
      _say(
        switch (code) {
          'NO_PHONE' => L.t(
              'Your account has no phone number for the code. Ask your gym to approve this phone instead.',
              'حسابك ما فيه رقم نبعتله الكود. اطلب موافقة النادي بدالها.'),
          'TRANSFER_LIMIT' => L.t(
              'You have used both moves for this month. Ask your gym to approve this phone.',
              'استعملت النقلتين لهالشهر. اطلب موافقة النادي على هالجهاز.'),
          _ => L.t('Could not start — try again.', 'ما زبط، جرّب كمان مرة.'),
        },
        error: true,
      );
      return;
    }
    if (!s.locked) {
      setState(() => _step = _Step.idle);
      return; // already this phone's — the router takes over
    }
    _phone = s.phone;
    if (_phone.isEmpty) {
      setState(() => _step = _Step.idle);
      _say(L.t('No number on the account.', 'ما في رقم على الحساب.'),
          error: true);
      return;
    }
    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: _phone,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (credential) => _link(credential),
        verificationFailed: (e) {
          if (!mounted) return;
          setState(() => _step = _Step.idle);
          _say(
            L.t('The code could not be sent (${e.code}). Try again shortly.',
                'ما قدرنا نبعت الكود (${e.code}). جرّب بعد شوي.'),
            error: true,
          );
        },
        codeSent: (verificationId, _) {
          if (!mounted) return;
          setState(() {
            _verificationId = verificationId;
            _step = _Step.code;
          });
          _say(L.t('Code sent to ${_masked(_phone)}.',
              'بعتنا الكود على ${_masked(_phone)}.'));
        },
        codeAutoRetrievalTimeout: (verificationId) {
          _verificationId = verificationId;
        },
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _step = _Step.idle);
      _say(L.t('Could not send the code — try again.',
          'ما زبط نبعت الكود، جرّب كمان مرة.'), error: true);
    }
  }

  Future<void> _submitCode() async {
    final id = _verificationId;
    final code = _code.text.trim();
    if (id == null || code.length < 6) return;
    await _link(PhoneAuthProvider.credential(verificationId: id, smsCode: code));
  }

  /// Links the number back to the sign-in with the code (the proof the
  /// server checks), then moves the account to this phone.
  Future<void> _link(PhoneAuthCredential credential) async {
    if (_step == _Step.verifying) return;
    setState(() => _step = _Step.verifying);
    try {
      await FirebaseAuth.instance.currentUser?.updatePhoneNumber(credential);
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() => _step = _Step.code);
      _say(
        switch (e.code) {
          'invalid-verification-code' =>
            L.t('That code is not right.', 'الكود مش صحيح.'),
          'credential-already-in-use' => L.t(
              'This number belongs to another sign-in. Ask your gym to approve this phone.',
              'هالرقم مربوط بتسجيل دخول ثاني. اطلب موافقة النادي.'),
          'session-expired' || 'code-expired' => L.t(
              'The code expired — send a new one.', 'الكود انتهى، ابعت واحد جديد.'),
          _ => L.t('Could not check the code (${e.code}).',
              'ما قدرنا نتحقق من الكود (${e.code}).'),
        },
        error: true,
      );
      return;
    }
    try {
      final s = await DeviceLockService.transfer();
      if (!mounted) return;
      if (!s.locked) {
        // The number was just proven on this phone: no second code for 2FA.
        completeLogin2FA();
        AppSnackbar.success(
          context,
          L.t('Your account is on this phone now.', 'صار حسابك على هالجهاز.'),
        );
      }
      setState(() => _step = _Step.idle);
    } catch (e) {
      if (!mounted) return;
      setState(() => _step = _Step.idle);
      _say(
        DeviceLockService.errorCode(e) == 'TRANSFER_LIMIT'
            ? L.t('You have used both moves for this month.',
                'استعملت النقلتين لهالشهر.')
            : L.t('The move did not go through — try again.',
                'النقل ما زبط، جرّب كمان مرة.'),
        error: true,
      );
    }
  }

  // ── Ask the gym ─────────────────────────────────────────────────────────

  Future<void> _request() async {
    setState(() => _requesting = true);
    try {
      await DeviceLockService.requestApproval();
      if (!mounted) return;
      _say(L.t('Request sent. Your gym will see it.',
          'انبعت الطلب، النادي رح يشوفه.'));
    } catch (_) {
      if (!mounted) return;
      _say(L.t('Could not send the request — try again.',
          'ما زبط نبعت الطلب، جرّب كمان مرة.'), error: true);
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  static String _masked(String phone) {
    if (phone.length < 6) return phone;
    return '\u2066${phone.substring(0, 4)}•••${phone.substring(phone.length - 3)}\u2069';
  }

  String _date(DateTime d) => '${d.day}/${d.month}';

  @override
  Widget build(BuildContext context) {
    final s = _status;
    final boundName = (_doc['boundDevice'] is Map
            ? (_doc['boundDevice'] as Map)['name'] as String?
            : null) ??
        s?.boundDeviceName ??
        '';
    final pendingHere = _doc['deviceChangeRequested'] == true &&
        (_doc['pendingDeviceId'] as String? ?? '') == _localId &&
        _localId.isNotEmpty;
    final rejectedHere = _doc['deviceRequestStatus'] == 'rejected' &&
        (_doc['deviceRequestDeviceId'] as String? ?? '') == _localId;

    return AccountBlockLayout(
      icon: Icons.phonelink_lock_rounded,
      accent: const Color(0xFFFFC46B),
      badge: L.t('This phone', 'هالجهاز'),
      title: L.t('Your account is open on another phone',
          'حسابك مفتوح على جهاز ثاني'),
      message: boundName.isNotEmpty
          ? L.t('It is in use on: $boundName. One account works on one phone at a time.',
              'مستعمل على: $boundName. الحساب الواحد بيشتغل على جهاز واحد بالمرة.')
          : L.t('One account works on one phone at a time.',
              'الحساب الواحد بيشتغل على جهاز واحد بالمرة.'),
      showMembership: false,
      actions: _actions(s, pendingHere, rejectedHere),
      steps: [
        AccountBlockStep(
          Icons.sms_rounded,
          L.t(
            'Moving it yourself needs a code to the account\'s number — twice every 30 days.',
            'النقل بنفسك بيحتاج كود على رقم الحساب — مرتين كل 30 يوم.',
          ),
        ),
        AccountBlockStep(
          Icons.how_to_reg_rounded,
          L.t(
            'Or your gym approves this phone — you get a notification.',
            'أو النادي بيوافق على هالجهاز — وبيوصلك إشعار.',
          ),
        ),
        AccountBlockStep(
          Icons.lock_open_rounded,
          L.t(
            'As soon as the account is on this phone, the app opens by itself.',
            'أول ما يصير الحساب على هالجهاز، التطبيق بيفتح لحاله.',
          ),
        ),
      ],
      onSignOut: () => runSignOutWithLoader(
        context: context,
        message: 'logging_out'.tr(context),
        signOut: () => ref.read(authControllerProvider.notifier).signOut(),
        onDone: () => context.go('/login'),
      ),
    );
  }

  Widget _actions(DeviceLockStatus? s, bool pendingHere, bool rejectedHere) {
    if (s == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: CircularProgressIndicator(color: Ax.orange),
        ),
      );
    }
    final canMove = s.transfersLeft > 0 && s.hasPhone;
    final busy = _step == _Step.sending || _step == _Step.verifying;
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: Ax.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_step == _Step.code || _step == _Step.verifying) ...[
            Text(L.t('Enter the code', 'دخّل الكود'), style: Ax.heading),
            SizedBox(height: 1.h),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              textAlign: TextAlign.center,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: TextStyle(
                fontSize: 20.sp,
                fontWeight: FontWeight.w900,
                letterSpacing: 6,
              ),
              decoration: const InputDecoration(
                counterText: '',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) {
                if (v.trim().length == 6) _submitCode();
              },
            ),
            SizedBox(height: 1.2.h),
            _primary(
              L.t('Move my account here', 'انقل حسابي لهاد الجهاز'),
              busy ? null : _submitCode,
              loading: _step == _Step.verifying,
            ),
            TextButton(
              onPressed: busy ? null : _startTransfer,
              child: Text(L.t('Send a new code', 'ابعت كود جديد')),
            ),
          ] else ...[
            _primary(
              L.t('Move my account to this phone', 'انقل حسابي لهاد الجهاز'),
              canMove && !busy ? _startTransfer : null,
              loading: _step == _Step.sending,
            ),
            SizedBox(height: 0.8.h),
            Text(
              !s.hasPhone
                  ? L.t('Not available — the account has no phone number.',
                      'مش متاح — الحساب ما فيه رقم.')
                  : canMove
                      ? L.t(
                          '${s.transfersLeft} of ${s.transferLimit} moves left this month.',
                          'باقيلك ${s.transfersLeft} من ${s.transferLimit} نقلات هالشهر.')
                      : L.t(
                          'No moves left this month${s.nextTransferAt != null ? ' — next on ${_date(s.nextTransferAt!)}' : ''}.',
                          'خلصت النقلات هالشهر${s.nextTransferAt != null ? ' — الجاية بتاريخ ${_date(s.nextTransferAt!)}' : ''}.'),
              textAlign: TextAlign.center,
              style: Ax.caption,
            ),
          ],
          SizedBox(height: 1.6.h),
          const Divider(color: Ax.line, height: 1),
          SizedBox(height: 1.6.h),
          if (pendingHere)
            Text(
              L.t('Your request is with the gym. You will get a notification.',
                  'طلبك عند النادي، ورح يوصلك إشعار.'),
              textAlign: TextAlign.center,
              style: Ax.body.copyWith(
                color: Ax.blueText,
                fontWeight: FontWeight.w800,
              ),
            )
          else ...[
            if (rejectedHere)
              Padding(
                padding: EdgeInsets.only(bottom: 1.h),
                child: Text(
                  L.t('Your last request was turned down. You can ask again or talk to the gym.',
                      'طلبك الأخير انرفض. بتقدر تطلب كمان مرة أو تحكي مع النادي.'),
                  textAlign: TextAlign.center,
                  style: Ax.caption.copyWith(color: Ax.warn),
                ),
              ),
            OutlinedButton.icon(
              onPressed: _requesting ? null : _request,
              icon: const Icon(Icons.how_to_reg_rounded),
              label: Text(L.t('Ask my gym to approve this phone',
                  'اطلب من النادي يوافق على هالجهاز')),
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.symmetric(vertical: 1.5.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
          ],
          if (_message != null) ...[
            SizedBox(height: 1.4.h),
            Text(
              _message!,
              textAlign: TextAlign.center,
              style: Ax.caption.copyWith(
                color: _messageIsError ? Ax.danger : Ax.goodText,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _primary(String text, VoidCallback? onTap, {bool loading = false}) {
    return ElevatedButton(
      onPressed: onTap,
      style: ElevatedButton.styleFrom(
        backgroundColor: Ax.orange,
        disabledBackgroundColor: Ax.line,
        elevation: 0,
        padding: EdgeInsets.symmetric(vertical: 1.8.h),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(99),
        ),
      ),
      child: loading
          ? SizedBox(
              width: 5.w,
              height: 5.w,
              child: const CircularProgressIndicator(
                strokeWidth: 2.4,
                color: Colors.white,
              ),
            )
          : Text(
              text,
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w900,
                color: onTap == null ? Ax.muted : Ax.onOrange,
              ),
            ),
    );
  }
}
