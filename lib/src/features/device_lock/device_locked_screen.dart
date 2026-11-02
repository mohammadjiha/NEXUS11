import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/nexus_athletic.dart';
import '../../core/services/device_id_service.dart';
import '../../core/widgets/logout_loader.dart';
import '../auth/presentation/controllers/auth_controller.dart';
import '../user/presentation/widgets/account_block_layout.dart';
import 'device_lock_service.dart';

/// "Your account is linked to another phone" — where a player lands on a
/// phone that isn't the one their account is bound to (the router sends them
/// here for every way of signing in, and the moment the account moves away).
///
/// One way on: «ابعت طلب لـ NEXUS» — the super admin gets a notification and
/// approves or rejects (functions: requestDeviceApproval / decideDeviceRequest).
/// Moving the account yourself with an SMS code is switched off. Or sign out.
/// The screen closes by itself when the account is bound to this phone: the
/// router follows the user document.
class DeviceLockedScreen extends ConsumerStatefulWidget {
  const DeviceLockedScreen({super.key});

  @override
  ConsumerState<DeviceLockedScreen> createState() => _DeviceLockedScreenState();
}

class _DeviceLockedScreenState extends ConsumerState<DeviceLockedScreen> {
  DeviceLockStatus? _status;
  String _localId = '';
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _docSub;
  Map<String, dynamic> _doc = const {};

  String? _message;
  bool _messageIsError = false;
  bool _requesting = false;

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
    super.dispose();
  }

  void _say(String text, {bool error = false}) {
    setState(() {
      _message = text;
      _messageIsError = error;
    });
  }

  /// «ابعت طلب لـ NEXUS» — the super admin is notified and decides.
  Future<void> _request() async {
    setState(() => _requesting = true);
    try {
      await DeviceLockService.requestApproval();
      if (!mounted) return;
      _say(L.t(
        'Request sent to NEXUS. You will get a notification when it is decided.',
        'انبعت الطلب لـ NEXUS. رح يوصلك إشعار أول ما ينقبل أو ينرفض.',
      ));
    } catch (_) {
      if (!mounted) return;
      _say(
        L.t('Could not send the request — check the internet and try again.',
            'ما زبط نبعت الطلب — تأكد من الإنترنت وجرّب كمان مرة.'),
        error: true,
      );
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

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
      icon: PhosphorIconsDuotone.deviceMobile,
      accent: const Color(0xFFFFC46B),
      badge: L.t('This phone', 'هالجهاز'),
      title: L.t('Your account is linked to another phone',
          'حسابك مربوط بجهاز تاني'),
      message: boundName.isNotEmpty
          ? L.t(
              'Your account works on: $boundName. For your safety, one account works on one phone only. To use it on this phone instead, send a request to NEXUS.',
              'حسابك شغّال على: $boundName. لحمايتك، الحساب الواحد بيشتغل على جهاز واحد بس. إذا بدك تستعمله على هالجهاز بدل القديم، ابعت طلب لـ NEXUS.')
          : L.t(
              'For your safety, one account works on one phone only. To use it on this phone instead, send a request to NEXUS.',
              'لحمايتك، الحساب الواحد بيشتغل على جهاز واحد بس. إذا بدك تستعمله على هالجهاز بدل القديم، ابعت طلب لـ NEXUS.'),
      showMembership: false,
      actions: _actions(s, pendingHere, rejectedHere),
      steps: [
        AccountBlockStep(
          PhosphorIconsDuotone.paperPlaneRight,
          L.t('Send a request to NEXUS to change the phone.',
              'ابعت طلب لـ NEXUS لتغيير الجهاز.'),
        ),
        AccountBlockStep(
          PhosphorIconsDuotone.userCheck,
          L.t('NEXUS reviews it, and you get a notification with the answer.',
              'NEXUS بيراجع الطلب، وبيوصلك إشعار بالجواب.'),
        ),
        AccountBlockStep(
          PhosphorIconsDuotone.lockOpen,
          L.t(
            'Once approved, the app opens here by itself and the old phone is signed out.',
            'أول ما ينقبل، التطبيق بيفتح هون لحاله، والجهاز القديم بيطلع من الحساب.',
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
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: Ax.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (pendingHere) ...[
            AppGlyph(PhosphorIconsDuotone.hourglassHigh, color: Ax.blueText, size: 26.sp),
            SizedBox(height: 1.h),
            Text(
              L.t('Your request is with NEXUS',
                  'طلبك عند NEXUS'),
              textAlign: TextAlign.center,
              style: Ax.heading.copyWith(color: Ax.blueText),
            ),
            SizedBox(height: 0.5.h),
            Text(
              L.t('You will get a notification when it is decided. You can close the app meanwhile.',
                  'رح يوصلك إشعار أول ما ينقبل أو ينرفض. بتقدر تسكّر التطبيق هلّق.'),
              textAlign: TextAlign.center,
              style: Ax.caption,
            ),
          ] else ...[
            if (rejectedHere)
              Padding(
                padding: EdgeInsets.only(bottom: 1.2.h),
                child: Text(
                  L.t(
                    'Your last request was turned down. You can send a new one, or contact NEXUS.',
                    'طلبك الأخير انرفض. بتقدر تبعت طلب جديد، أو تتواصل مع NEXUS.',
                  ),
                  textAlign: TextAlign.center,
                  style: Ax.caption.copyWith(color: Ax.warn),
                ),
              ),
            ElevatedButton.icon(
              onPressed: _requesting ? null : _request,
              icon: _requesting
                  ? SizedBox(
                      width: 5.w,
                      height: 5.w,
                      child: const CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : const AppGlyph(PhosphorIconsDuotone.paperPlaneRight, matchTextDirection: true, color: Ax.onOrange),
              label: Text(
                L.t('Send a request to NEXUS to change the phone',
                    'ابعت طلب لـ NEXUS لتغيير الجهاز'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5.sp,
                  fontWeight: FontWeight.w900,
                  color: _requesting ? Ax.muted : Ax.onOrange,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Ax.orange,
                disabledBackgroundColor: Ax.line,
                elevation: 0,
                padding: EdgeInsets.symmetric(vertical: 1.8.h, horizontal: 4.w),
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
}
