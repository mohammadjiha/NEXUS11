import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/push_permission_banner.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../features/coach/providers/notifications_provider.dart';

/// "3 hours ago" in the reader's language.
///
/// Was DateFormat('MMM d, h:mm a') — English month names ("Sep 27, 8:00 AM")
/// on an Arabic screen, and an absolute stamp where the question a player
/// asks of a notification is "how recent is this?".
bool _agoReady = false;
String _ago(DateTime d) {
  if (!_agoReady) {
    timeago.setLocaleMessages('ar', timeago.ArMessages());
    _agoReady = true;
  }
  return timeago.format(d, locale: L.isAr ? 'ar' : 'en');
}

/// The player's notifications.
///
/// Tapping a notification clears it and opens where it points (see
/// NotificationService.resolveTapped). Delete one / clear all are unchanged.
///
/// What changed, and why:
///   • iOS system blue for every icon, tint and unread dot → the player
///     palette: unread is an orange dot and a warm tint, read is plain white.
///   • A red trash can on EVERY row — the loudest thing in the list, repeated
///     — is now a quiet grey icon. Deleting stays one tap away; it just stops
///     shouting.
///   • "Clear all" in red beside the title → a quiet text button; the confirm
///     dialog is where the red belongs.
///   • Dividers between rows that were already separate cards → removed.
class NotificationsSheet extends ConsumerWidget {
  const NotificationsSheet({super.key, this.homeColors = false});

  /// Player home opens this with the home colours (navy and indigo); the
  /// coach screens keep the orange of [Ax].
  final bool homeColors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unit = ref.watch(weightUnitProvider);
    final notificationsAsync = ref.watch(notificationsProvider);
    final list = notificationsAsync.asData?.value ?? const [];
    final unread = list.where((n) => !n.read).length;
    final p = homeColors ? _Pal.home : _Pal.coach;

    return Container(
      padding: EdgeInsets.fromLTRB(
        NxSpace.gutter,
        NxSpace.sm,
        NxSpace.gutter,
        NxSpace.md,
      ),
      constraints: BoxConstraints(maxHeight: 70.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 12.w,
              height: 1.2.w,
              decoration: BoxDecoration(
                color: p.line,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          SizedBox(height: NxSpace.md),
          Row(
            children: [
              Text('coach_notifications'.tr(context), style: p.title),
              if (unread > 0) ...[
                SizedBox(width: NxSpace.xs),
                // A fixed-height pill with the count centred by a forced
                // strut. The digits come from a fallback face (Tajawal has no
                // Latin numerals) whose own metrics sat them low in the pill.
                Container(
                  height: 6.2.w,
                  constraints: BoxConstraints(minWidth: 6.2.w),
                  padding: EdgeInsets.symmetric(horizontal: 2.w),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.orange,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '$unread',
                    textAlign: TextAlign.center,
                    strutStyle: StrutStyle(
                      fontSize: 12.5.sp,
                      height: 1,
                      forceStrutHeight: true,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w900,
                      color: p.onOrange,
                      height: 1,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              if (list.isNotEmpty)
                Pressable(
                  onTap: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        backgroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: NxRadius.lgAll,
                        ),
                        title: Text(
                          'clear_all_notifications_q'.tr(context),
                          style: p.title,
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(
                              'cancel'.tr(context),
                              style: p.body.copyWith(color: p.muted),
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(
                              'delete'.tr(context),
                              style: p.body.copyWith(
                                color: p.danger,
                                fontWeight: NxType.strong,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                    if (ok ?? false) {
                      await ref.read(clearAllNotificationsProvider)();
                    }
                  },
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: NxSpace.xs,
                      vertical: NxSpace.xs,
                    ),
                    child: Text(
                      'clear_all'.tr(context),
                      style: p.caption.copyWith(fontWeight: NxType.emphasis),
                    ),
                  ),
                ),
              SizedBox(width: NxSpace.xxs),
              Pressable(
                onTap: () => Navigator.pop(context),
                child: Container(
                  width: 10.w,
                  height: 10.w,
                  decoration: BoxDecoration(
                    color: p.fill,
                    shape: BoxShape.circle,
                  ),
                  child: AppGlyph(
                    PhosphorIconsDuotone.x,
                    size: NxIconSize.sm,
                    color: p.ink,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: NxSpace.md),
          // Shown only when the phone refuses notifications — the list below
          // is then the ONLY place these messages appear.
          const PushPermissionBanner(),
          Expanded(
            child: notificationsAsync.when(
              data: (notifications) {
                if (notifications.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 20.w,
                          height: 20.w,
                          decoration: BoxDecoration(
                            color: p.fill,
                            shape: BoxShape.circle,
                          ),
                          child: AppGlyph(
                            PhosphorIconsDuotone.bell,
                            size: NxIconSize.lg,
                            color: p.muted,
                          ),
                        ),
                        SizedBox(height: NxSpace.md),
                        Text(
                          'coach_no_notifications_yet'.tr(context),
                          textAlign: TextAlign.center,
                          style: p.body.copyWith(color: p.muted),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.separated(
                  itemCount: notifications.length,
                  separatorBuilder: (context, index) =>
                      SizedBox(height: NxSpace.xs),
                  itemBuilder: (context, index) {
                    final note = notifications[index];
                    final isNew = !note.read;
                    return Pressable(
                      scale: 0.98,
                      // Tap = handled: it leaves the list, and opens where
                      // it points if that is still live. If it has ended
                      // (an expired spot request…), it says so instead.
                      onTap: () async {
                        unawaited(HapticFeedback.selectionClick());
                        final nav = Navigator.of(context);
                        final r = await NotificationService.resolveTapped(
                          route: note.route,
                          notifId: note.id,
                          type: note.type,
                          title: note.title,
                          body: note.body,
                        );
                        nav.pop();
                        if (r.target != null) {
                          // The same as a push tapped in the shade: the
                          // chat, the post, the player — on top of home.
                          NotificationService.openLink(r.target!);
                        } else if (r.ended) {
                          NotificationService.endedNote(null);
                        } else {
                          // Nowhere to go: it is a message, so show it.
                          NotificationService.showMessage(
                              null, r.title, r.body);
                        }
                      },
                      child: AnimatedContainer(
                        duration: NxMotion.base,
                        padding: EdgeInsets.all(NxSpace.sm),
                        decoration: BoxDecoration(
                          color: isNew ? p.orangeBg : Colors.white,
                          borderRadius: NxRadius.lgAll,
                          border: Border.all(
                            color: isNew
                                ? p.orange.withValues(alpha: 0.25)
                                : p.line,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: 10.w,
                                  height: 10.w,
                                  decoration: BoxDecoration(
                                    color: isNew ? Colors.white : p.fill,
                                    shape: BoxShape.circle,
                                  ),
                                  child: AppGlyph(
                                    PhosphorIconsDuotone.bell,
                                    size: NxIconSize.sm,
                                    color: isNew ? p.orangeText : p.muted,
                                  ),
                                ),
                                // Unread: a dot ON the icon, where every app
                                // puts it — not a stray dot at the far edge.
                                if (isNew)
                                  PositionedDirectional(
                                    top: 0,
                                    end: 0,
                                    child: Container(
                                      width: 2.6.w,
                                      height: 2.6.w,
                                      decoration: BoxDecoration(
                                        color: p.orange,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: p.orangeBg,
                                          width: 1.5,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            SizedBox(width: NxSpace.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    note.title,
                                    style: NxType.body.copyWith(
                                      fontWeight: isNew
                                          ? NxType.strong
                                          : NxType.emphasis,
                                      color: p.ink,
                                      height: 1.35,
                                    ),
                                  ),
                                  SizedBox(height: NxSpace.xxs * 0.5),
                                  Text(
                                    // Spot texts carry a weight written in
                                    // kg on the server — shown in the
                                    // reader's unit.
                                    note.type.startsWith('spot')
                                        ? convertKgText(note.body, unit)
                                        : note.body,
                                    style: p.body.copyWith(
                                      color: p.inkSoft,
                                      height: 1.45,
                                    ),
                                  ),
                                  SizedBox(height: NxSpace.xxs),
                                  Text(_ago(note.createdAt), style: p.caption),
                                ],
                              ),
                            ),
                            SizedBox(width: NxSpace.xxs),
                            Pressable(
                              onTap: () async {
                                await ref.read(deleteNotificationProvider)(
                                  note.id,
                                );
                              },
                              child: Tooltip(
                                message: 'delete'.tr(context),
                                child: Padding(
                                  padding: EdgeInsets.all(NxSpace.xxs),
                                  child: AppGlyph(
                                    PhosphorIconsDuotone.trash,
                                    color: p.faint,
                                    size: NxIconSize.sm,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
              loading: () => const SkeletonListPage(count: 5),
              error: (err, stack) =>
                  Center(child: Text('${'error_prefix'.tr(context)}$err')),
            ),
          ),
        ],
      ),
    );
  }
}

/// The colours of this sheet, so the coach and the player each get their own.
class _Pal {
  const _Pal({
    required this.line,
    required this.fill,
    required this.faint,
    required this.ink,
    required this.inkSoft,
    required this.muted,
    required this.orange,
    required this.orangeBg,
    required this.orangeText,
    required this.onOrange,
    required this.danger,
  });

  final Color line, fill, faint, ink, inkSoft, muted;
  final Color orange, orangeBg, orangeText, onOrange, danger;

  TextStyle get title => NxType.title.copyWith(color: ink);
  TextStyle get body => NxType.body.copyWith(color: ink);
  TextStyle get caption => NxType.caption.copyWith(color: muted);

  static const coach = _Pal(
    line: Hp.line,
    fill: Hp.fill,
    faint: Hp.faint,
    ink: Hp.ink,
    inkSoft: Hp.inkSoft,
    muted: Hp.muted,
    orange: Hp.orange,
    orangeBg: Hp.orangeBg,
    orangeText: Hp.orangeText,
    onOrange: Hp.onOrange,
    danger: Hp.danger,
  );

  static const home = _Pal(
    line: Hp.line,
    fill: Hp.fill,
    faint: Hp.faint,
    ink: Hp.ink,
    inkSoft: Hp.inkSoft,
    muted: Hp.muted,
    orange: Hp.orange,
    orangeBg: Hp.orangeBg,
    orangeText: Hp.orangeText,
    onOrange: Hp.onOrange,
    danger: Hp.danger,
  );
}
