import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../auth/data/auth_repository.dart';
import '../../data/coach_repository.dart';
import 'coach_home_view.dart' show showQuickSendSheet;

/// «شو بعتت» — every message the coach has sent to players.
///
/// This screen used to be titled «الإشعارات», open from the bell, and lead
/// with a full composer — so a coach looking for what had come IN found a
/// form for sending OUT. The bell now opens received notifications, and this
/// is what it actually is: the coach's sent history, newest first, with a
/// «رسالة جديدة» button that opens the same composer as the home tile.
///
/// Same stream (coachSentNotificationsProvider), same delete-one and
/// clear-all, both behind a confirm. Sending goes through the same
/// coachRepository.sendQuickNotification.
class CoachNotificationsView extends ConsumerStatefulWidget {
  const CoachNotificationsView({super.key});

  @override
  ConsumerState<CoachNotificationsView> createState() => _CoachNotificationsViewState();
}

bool _agoReady = false;
String _ago(DateTime d) {
  if (!_agoReady) {
    timeago.setLocaleMessages('ar', timeago.ArMessages());
    _agoReady = true;
  }
  return timeago.format(d, locale: L.isAr ? 'ar' : 'en');
}

class _CoachNotificationsViewState extends ConsumerState<CoachNotificationsView> {
  @override
  Widget build(BuildContext context) {
    final sentAsync = ref.watch(coachSentNotificationsProvider);
    final items = sentAsync.asData?.value ?? const <CoachSentNotification>[];

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(
        children: [
          _header(context, items.length),
          Expanded(
            child: RefreshIndicator(
              color: Ax.orange,
              onRefresh: () async {
                ref.invalidate(coachMembersProvider);
                ref.invalidate(coachSentNotificationsProvider);
              },
              child: sentAsync.when(
                loading: () => const Center(child: CircularProgressIndicator(color: Ax.orange)),
                error: (err, _) => ListView(children: [
                  Padding(
                    padding: EdgeInsets.all(NxSpace.lg),
                    child: Text('${'error_prefix'.tr(context)} $err',
                        style: Ax.caption.copyWith(color: Ax.danger)),
                  ),
                ]),
                data: (items) {
                  if (items.isEmpty) {
                    return ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(height: 12.h),
                        Center(
                          child: Container(
                            width: 20.w,
                            height: 20.w,
                            decoration: const BoxDecoration(color: Ax.fill, shape: BoxShape.circle),
                            child: Icon(Icons.outbox_rounded, size: NxIconSize.lg, color: Ax.muted),
                          ),
                        ),
                        SizedBox(height: NxSpace.md),
                        Text('coach_no_notifications_sent_yet'.tr(context),
                            textAlign: TextAlign.center, style: Ax.body.copyWith(color: Ax.muted)),
                        SizedBox(height: NxSpace.lg),
                        Center(child: _newButton(big: true)),
                      ],
                    );
                  }
                  return ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(NxSpace.gutter, NxSpace.md, NxSpace.gutter, 6.h),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => SizedBox(height: NxSpace.sm),
                    itemBuilder: (context, i) => _card(items[i]),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, int count) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(
          NxSpace.gutter,
          MediaQuery.paddingOf(context).top + NxSpace.xs,
          NxSpace.gutter,
          NxSpace.md,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadiusDirectional.only(
            bottomStart: Radius.circular(NxRadius.sheet),
            bottomEnd: Radius.circular(NxRadius.sheet),
          ),
          boxShadow: Ax.cardShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Pressable(
                  onTap: () => context.pop(),
                  child: Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: const BoxDecoration(color: Ax.fill, shape: BoxShape.circle),
                    child: Icon(Icons.arrow_back_rounded, size: NxIconSize.md, color: Ax.ink),
                  ),
                ),
                const Spacer(),
                _newButton(),
              ],
            ),
            SizedBox(height: NxSpace.sm),
            Text(L.t('What I sent', 'شو بعتت'), style: NxType.display.copyWith(color: Ax.ink)),
            Row(
              children: [
                Expanded(
                  child: Text(
                    count == 0
                        ? L.t('Messages you send to players show here.', 'الرسائل يلي بتبعتها للاعبين بتطلع هون.')
                        : L.t('$count messages · newest first', '$count رسالة · الأحدث أول'),
                    style: Ax.caption,
                  ),
                ),
                if (count > 0)
                  Pressable(
                    onTap: _confirmClearSent,
                    child: Padding(
                      padding: EdgeInsets.all(NxSpace.xxs),
                      child: Text('clear_all'.tr(context),
                          style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: Ax.muted)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _newButton({bool big = false}) {
    return Pressable(
      onTap: () => showQuickSendSheet(context),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: big ? NxSpace.lg : NxSpace.sm,
          vertical: big ? NxSpace.sm : NxSpace.xs,
        ),
        decoration: BoxDecoration(
          color: Ax.orange,
          borderRadius: NxRadius.pillAll,
          boxShadow: big ? Ax.orangeShadow : null,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.send_rounded, size: NxIconSize.sm, color: Ax.onOrange),
          SizedBox(width: NxSpace.xxs),
          Text(L.t('New message', 'رسالة جديدة'),
              style: (big ? NxType.body : NxType.caption).copyWith(fontWeight: NxType.strong, color: Ax.onOrange)),
        ]),
      ),
    );
  }

  Widget _card(CoachSentNotification item) {
    final recipient = item.targetCount == 1
        ? (item.targetNames.isEmpty ? 'player'.tr(context) : item.targetNames.first)
        : '${'coach_all_players'.tr(context)} (${item.targetCount})';
    final t = _type(item.type);

    return GestureDetector(
      onLongPress: () => _confirmDeleteSent(item.id),
      child: Container(
        padding: EdgeInsets.all(NxSpace.md),
        decoration: Ax.card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10.w,
                  height: 10.w,
                  decoration: BoxDecoration(color: t.bg, borderRadius: NxRadius.mdAll),
                  child: Icon(t.icon, color: t.fg, size: NxIconSize.sm),
                ),
                SizedBox(width: NxSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(Icons.person_outline_rounded, size: NxIconSize.xs, color: Ax.muted),
                        SizedBox(width: NxSpace.xxs * 0.5),
                        Flexible(
                          child: Text(L.t('To $recipient', 'إلى $recipient'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NxType.caption.copyWith(color: Ax.muted, fontWeight: NxType.emphasis)),
                        ),
                      ]),
                      Text('${_typeLabel(item.type)} · ${_ago(item.createdAt)}', style: Ax.caption),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'delete'.tr(context),
                  onPressed: () => _confirmDeleteSent(item.id),
                  icon: Icon(Icons.delete_outline_rounded, color: Ax.faint, size: NxIconSize.sm),
                ),
              ],
            ),
            SizedBox(height: NxSpace.sm),
            Text(item.title, style: Ax.heading),
            SizedBox(height: NxSpace.xxs * 0.5),
            Text(item.body, style: Ax.body.copyWith(color: Ax.inkSoft, height: 1.45)),
            SizedBox(height: NxSpace.sm),
            Container(
              padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: NxSpace.xxs * 0.6),
              decoration: BoxDecoration(color: Ax.goodBg, borderRadius: NxRadius.pillAll),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.done_all_rounded, size: NxIconSize.xs, color: Ax.goodText),
                SizedBox(width: NxSpace.xxs),
                Text('delivered_count'.tr(context).replaceAll('{count}', '${item.targetCount}'),
                    style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: Ax.goodText)),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  ({IconData icon, Color fg, Color bg}) _type(String type) {
    switch (type) {
      case 'coach_plan':
      case 'plan':
        return (icon: Icons.fitness_center_rounded, fg: Ax.goodText, bg: Ax.goodBg);
      case 'coach_reminder':
      case 'reminder':
        return (icon: Icons.alarm_rounded, fg: Ax.orangeText, bg: Ax.orangeBg);
      case 'coach_motivation':
      case 'motivation':
        return (icon: Icons.emoji_events_rounded, fg: Ax.warn, bg: Ax.warnBg);
      default:
        return (icon: Icons.chat_bubble_outline_rounded, fg: Ax.blueText, bg: Ax.blueBg);
    }
  }

  String _typeLabel(String type) {
    switch (type) {
      case 'coach_plan':
      case 'plan':
        return 'coach_plan'.tr(context);
      case 'coach_reminder':
      case 'reminder':
        return 'coach_reminder'.tr(context);
      case 'coach_motivation':
      case 'motivation':
        return 'coach_motivation'.tr(context);
      default:
        return 'coach_feedback'.tr(context);
    }
  }

  Future<void> _confirmClearSent() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: NxRadius.lgAll),
        title: Text('clear_all_notifications_q'.tr(context), style: Ax.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('cancel'.tr(context), style: Ax.body.copyWith(color: Ax.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('delete'.tr(context),
                style: Ax.body.copyWith(color: Ax.danger, fontWeight: NxType.strong)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final uid = ref.read(currentUserModelProvider).value?.uid;
    if (uid == null) return;
    try {
      await ref.read(coachRepositoryProvider).clearSentNotifications(uid);
    } catch (e) {
      _showSnack('${'error_prefix'.tr(context)}$e');
    }
  }

  Future<void> _confirmDeleteSent(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: NxRadius.lgAll),
        title: Text('delete'.tr(context), style: Ax.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('cancel'.tr(context), style: Ax.body.copyWith(color: Ax.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('delete'.tr(context),
                style: Ax.body.copyWith(color: Ax.danger, fontWeight: NxType.strong)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(coachRepositoryProvider).deleteSentNotification(id);
    } catch (e) {
      _showSnack('${'error_prefix'.tr(context)}$e');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    AppSnackbar.error(context, message);
  }
}
