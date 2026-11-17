import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/nexus_athletic.dart';
import '../../core/router/app_router.dart';
import '../../core/utils/report_error.dart';
import 'data/spotter_repository.dart';
import 'spotter_service.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

/// While the app is OPEN, a spot request for this member pops up as a box in
/// the middle of the screen:
///
///     سليم بحاجة لمساندة
///     مساند بالتمرين · بنش — منطقة الأوزان
///     [أقبل]  [ما بقدر]
///
/// In the background the same request arrives as a normal push (written by
/// onSpotRequestCreated), whose tap opens /spot_request. Accepting goes
/// through acceptSpotRequest, which locks the request to the first person —
/// a second helper is told someone got there first. Either button removes
/// the notification so the box never comes back.
class SpotIncomingWatcher extends StatefulWidget {
  const SpotIncomingWatcher({super.key, required this.child});
  final Widget child;

  @override
  State<SpotIncomingWatcher> createState() => _SpotIncomingWatcherState();
}

class _SpotIncomingWatcherState extends State<SpotIncomingWatcher> {
  StreamSubscription<String?>? _auth;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _notes;
  final Set<String> _shown = {};
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _auth = SpotterRepository.instance.watchUid().listen((uid) {
      _notes?.cancel();
      _notes = null;
      _shown.clear();
      if (uid == null) return;
      _notes = SpotterRepository.instance
          .watchUnreadSpotNotifications(uid)
          .listen(_onNotes,
              onError: (Object e) =>
                  logIgnoredError(e, 'spotter.incoming.watch'));
    });
  }

  @override
  void dispose() {
    _auth?.cancel();
    _notes?.cancel();
    super.dispose();
  }

  Future<void> _onNotes(QuerySnapshot<Map<String, dynamic>> q) async {
    if (_open) return;
    final now = DateTime.now();
    for (final d in q.docs) {
      if (_shown.contains(d.id)) continue;
      final at = (d.data()['createdAt'] as Timestamp?)?.toDate();
      if (at != null && now.difference(at) > SpotterService.requestLife) continue;
      final route = '${d.data()['route'] ?? ''}';
      final id = Uri.tryParse(route)?.queryParameters['id'] ?? '';
      if (id.isEmpty) continue;
      _shown.add(d.id);
      final snap = await SpotterRepository.instance.getRequest(id);
      if (!snap.exists) continue;
      final r = SpotRequest.fromDoc(snap);
      if (r.status != 'open' || r.expired) {
        unawaited(d.reference.update({'read': true}).catchError((_) {}));
        continue;
      }
      await _show(r, d.reference);
      break; // one box at a time
    }
  }

  Future<void> _show(SpotRequest r, DocumentReference<Map<String, dynamic>> note) async {
    final ctx = appRouter.routerDelegate.navigatorKey.currentContext;
    if (ctx == null) return;
    _open = true;
    unawaited(HapticFeedback.heavyImpact());
    final accepted = await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (dctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: EdgeInsets.symmetric(horizontal: 7.w),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: EdgeInsets.all(5.w),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: EdgeInsets.all(3.w),
              decoration: const BoxDecoration(color: Ax.orangeBg, shape: BoxShape.circle),
              child: AppIcon(AppIcons.spotMe, size: (24.sp) * 1.3),
            ),
            SizedBox(height: 1.6.h),
            Text(
              L.t('${r.requesterName} needs a spot', '${r.requesterName} بحاجة لمساندة'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Ax.ink),
            ),
            SizedBox(height: 0.8.h),
            Text(r.summary,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: Ax.inkSoft)),
            if (r.whereText.isNotEmpty)
              GlyphLabel(PhosphorIconsDuotone.mapPin, r.whereText,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
            SizedBox(height: 2.4.h),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Ax.inkSoft,
                    side: const BorderSide(color: Ax.line),
                    padding: EdgeInsets.symmetric(vertical: 1.5.h),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => Navigator.pop(dctx, false),
                  child: Text(L.t("Can't now", 'ما بقدر'),
                      style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800)),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Ax.orange,
                    padding: EdgeInsets.symmetric(vertical: 1.5.h),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => Navigator.pop(dctx, true),
                  child: Text(L.t('Accept', 'أقبل'),
                      style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900)),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
    _open = false;
    // Answered (either button) = handled: it leaves the notifications list.
    unawaited(note.delete().catchError((_) {}));
    if (accepted != true) return;

    final uid = SpotterRepository.instance.currentUid;
    if (uid == null) return;
    // The helper must be in the gym — checked here, enforced by the server.
    // Every failure is shown; nothing may end silently after «أقبل».
    _toast(appRouter.routerDelegate.navigatorKey.currentContext,
        L.t('Checking you are in the gym…', 'عم نتأكد إنك بالنادي…'));
    try {
      final c = await SpotterService.markPresent(gymId: r.gymId, uid: uid, accepting: true);
      if (!c.inside) {
        _toast(appRouter.routerDelegate.navigatorKey.currentContext, c.message);
        return;
      }
      final err = await SpotterService.accept(r.id);
      if (err != null) {
        _toast(appRouter.routerDelegate.navigatorKey.currentContext, err);
        return;
      }
      unawaited(appRouter.push('/spot_chat?id=${r.id}'));
    } catch (e) {
      _toast(appRouter.routerDelegate.navigatorKey.currentContext,
          L.t('Could not accept: $e', 'ما زبط القبول: $e'));
    }
  }

  void _toast(BuildContext? ctx, String msg) {
    if (ctx == null) return;
    final m = ScaffoldMessenger.maybeOf(ctx);
    m?.clearSnackBars();
    m?.showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 5)));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
