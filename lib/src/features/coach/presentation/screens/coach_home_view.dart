import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../admin/data/admin_repository.dart';
import '../../../admin/presentation/views/admin_checkin_view.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../machines/presentation/gym_machines_screen.dart';
import '../../../player/providers/dashboard_providers.dart' show dashboardDateLabel;
import '../../../profile/data/avatar_catalog.dart';
import '../../../profile/data/body_data.dart';
import '../../../smart_workout/presentation/screens/gym_training_screen.dart';
import '../../../spotter/spotter_widgets.dart';
import '../../../super_admin/presentation/shell/sa_exercise_review_screen.dart';
import '../../../user/models/user_model.dart';
import '../../data/coach_repository.dart';
import '../../providers/notifications_provider.dart';
import '../widgets/coach_priority_list.dart';
import 'coach_broadcast_screen.dart';
import 'coach_dashboard_screen.dart' show coachBottomNavProvider;
import 'notifications_sheet.dart';

// ─────────────────────────────────────────────────────────────────────────────
// The coach's home — in the player's «clean athletic» look.
//
// What a coach opens the app to do, top to bottom:
//
//   header       who I am · today's date · the bell (what I RECEIVED)
//   hero         my players today: how many, who came, who needs me
//   «شو بدك تعمل؟»  every action as a big labelled tile — no hidden links
//   priorities   who to deal with today, with the reason
//   spotting     am I taking spot requests
//   my players   the first five, «الكل» opens the players tab
//
// UX changes, and why:
//   • The bell used to open the history of notifications the coach had SENT.
//     A bell everywhere means "what came to me" — it now opens the coach's
//     received notifications (spot requests, support replies…) with an unread
//     count. The sent history is one tap away inside «رسالة للاعب».
//   • Three different ways to send a message (an inline form at the very
//     bottom, the bell screen, an alert card) are now two clearly named
//     tiles: «رسالة للاعب» (one player or all, opens a sheet) and «تنبيه
//     لكل لاعبيّ» (push with sound).
//   • Section links that looked tappable but weren't ("كل اللاعبين ←",
//     "السجل ←") now go somewhere.
//   • The gym's raw id under the name is gone.
//
// Every destination and every write is the one it was: the check-in screen,
// /coach_templates, CoachBroadcastScreen, /coach_player_detail,
// /members_management, /coach_notifications, and
// coachRepository.sendQuickNotification with the same fields.
// ─────────────────────────────────────────────────────────────────────────────

class CoachHomeView extends ConsumerWidget {
  const CoachHomeView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final firstName = (me?.firstName ?? '').trim();

    return ColoredBox(
      color: Hp.ground,
      child: Column(
        children: [
          _Header(me: me, firstName: firstName),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                NxSpace.gutter,
                NxSpace.md,
                NxSpace.gutter,
                14.h, // clears the floating tab bar
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TodayHero(me: me),
                  SizedBox(height: NxSpace.xl),

                  Text(L.t('What do you want to do?', 'شو بدك تعمل؟'), style: Hp.title),
                  SizedBox(height: NxSpace.sm),
                  _ActionGrid(me: me),
                  SizedBox(height: NxSpace.xl),

                  Text(L.t("Today's priorities", 'أولويات اليوم'), style: Hp.title),
                  SizedBox(height: NxSpace.xxs),
                  Text(
                    L.t('Who needs you today, and why — tap a name to open them.',
                        'مين محتاجك اليوم وليش — اكبس على الاسم لتفتحه.'),
                    style: Hp.caption,
                  ),
                  SizedBox(height: NxSpace.sm),
                  const CoachPriorityList(),
                  SizedBox(height: NxSpace.lg),

                  const SpotAvailabilityCard(),
                  SizedBox(height: NxSpace.xl),

                  _SectionHeader(
                    title: L.t('My players', 'لاعبيني'),
                    link: L.t('All', 'الكل'),
                    onTap: () => ref.read(coachBottomNavProvider.notifier).setIndex(1),
                  ),
                  SizedBox(height: NxSpace.sm),
                  const _PlayersPreview(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Header ──────────────────────────────────────────────────────────────────

class _Header extends ConsumerWidget {
  const _Header({required this.me, required this.firstName});
  final UserModel? me;
  final String firstName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final initials = firstName.isEmpty ? '' : firstName[0].toUpperCase();
    final unread = ref.watch(unreadNotificationsCountProvider);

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
          MediaQuery.paddingOf(context).top + NxSpace.sm,
          NxSpace.gutter,
          NxSpace.lg,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadiusDirectional.only(
            bottomStart: Radius.circular(NxRadius.sheet),
            bottomEnd: Radius.circular(NxRadius.sheet),
          ),
          boxShadow: Hp.cardShadow,
        ),
        child: Row(
          children: [
            // Avatar + greeting → the coach's own profile.
            Expanded(
              child: Pressable(
                onTap: () => context.push('/profile'),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: SweepGradient(colors: [Hp.orange, Hp.blue, Hp.orange]),
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        child: ClipOval(
                          child: SizedBox(
                            width: 13.w,
                            height: 13.w,
                            child: UserAvatar(
                              size: 13.w,
                              shape: BoxShape.rectangle,
                              photoUrl: me?.photoUrl,
                              avatarId: me?.avatarId,
                              initials: initials,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: NxSpace.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            dashboardDateLabel(DateTime.now(), isAr),
                            style: NxType.caption.copyWith(color: Hp.muted, fontWeight: NxType.emphasis),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              firstName.isEmpty
                                  ? L.t('Hello, coach', 'مرحباً كوتش')
                                  : L.t('Hello, coach $firstName', 'مرحباً كوتش $firstName'),
                              style: NxType.display.copyWith(color: Hp.ink),
                            ),
                          ),
                          SizedBox(height: NxSpace.xxs),
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: NxSpace.xxs * 0.6),
                            decoration: BoxDecoration(color: Hp.orangeBg, borderRadius: NxRadius.pillAll),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              AppGlyph(PhosphorIconsDuotone.chalkboardTeacher, size: NxIconSize.xs, color: Hp.orangeText),
                              SizedBox(width: NxSpace.xxs),
                              Text(L.t('Coach', 'مدرّب'),
                                  style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: Hp.orangeText)),
                            ]),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: NxSpace.xs),
            // The bell: what came TO the coach.
            Pressable(
              onTap: () => showModalBottomSheet<void>(
                useSafeArea: true,
                context: context,
                backgroundColor: Colors.white,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                ),
                builder: (_) => const NotificationsSheet(),
              ),
              child: Container(
                width: 11.5.w,
                height: 11.5.w,
                decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    AppGlyph(PhosphorIconsDuotone.bell, color: Hp.ink, size: NxIconSize.md),
                    if (unread > 0)
                      PositionedDirectional(
                        top: -NxSpace.xxs,
                        end: -NxSpace.xxs,
                        child: Container(
                          constraints: BoxConstraints(minWidth: 6.2.w),
                          height: 6.2.w,
                          padding: EdgeInsets.symmetric(horizontal: 1.2.w),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Hp.orange,
                            borderRadius: NxRadius.pillAll,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: Text(
                            unread > 9 ? '9+' : '$unread',
                            strutStyle: StrutStyle(
                              fontSize: 13.sp,
                              height: 1,
                              forceStrutHeight: true,
                              leadingDistribution: TextLeadingDistribution.even,
                            ),
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.ink,
                              height: 1,
                              leadingDistribution: TextLeadingDistribution.even,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Hero: my players today ──────────────────────────────────────────────────

/// Same three counts the old blue card had, plus today's check-ins — each
/// one now a door: players → the players tab, came → the check-in screen.
class _TodayHero extends ConsumerWidget {
  const _TodayHero({required this.me});
  final UserModel? me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final players = ref.watch(coachMembersProvider).asData?.value ?? const <UserModel>[];
    final attention = players.where(_needsAttention).length;
    final mine = players.map((p) => p.uid).toSet();
    final checkins = ref.watch(todayCheckInsProvider(me?.gymId ?? '')).asData?.value ?? const [];
    final came = checkins.where((c) => mine.contains(c['playerUid'] as String? ?? '')).length;

    void toPlayers() => ref.read(coachBottomNavProvider.notifier).setIndex(1);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(NxSpace.lg),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: NxRadius.lgAll,
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(L.t('Your players today', 'لاعبينك اليوم'),
              style: NxType.caption.copyWith(color: Hp.onHeroMuted, fontWeight: NxType.emphasis)),
          SizedBox(height: NxSpace.xxs),
          Text(
            attention == 0
                ? L.t('All good — nobody is waiting on you.', 'كله تمام — ما في حدا مستنّيك.')
                : L.t('$attention need your attention', '$attention بحاجة انتباهك'),
            style: NxType.title.copyWith(color: Colors.white),
          ),
          SizedBox(height: NxSpace.lg),
          Row(
            children: [
              _heroStat('${players.length}', L.t('Players', 'لاعب'), toPlayers),
              _divider(),
              _heroStat('$came', L.t('Came today', 'حضروا اليوم'), () => _openCheckin(context, me)),
              _divider(),
              _heroStat('$attention', L.t('Need you', 'بحاجتك'), toPlayers,
                  color: attention > 0 ? Hp.orange : Colors.white),
            ],
          ),
        ],
      ),
    );
  }

  Widget _divider() => Container(
        width: 1,
        height: 5.h,
        margin: EdgeInsets.symmetric(horizontal: NxSpace.xs),
        color: Colors.white.withValues(alpha: 0.12),
      );

  Widget _heroStat(String value, String label, VoidCallback onTap, {Color color = Colors.white}) {
    return Expanded(
      child: Pressable(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Three across — sized for that, and never wider than its third
            // (a 3-digit roster used to push past it).
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                value,
                maxLines: 1,
                style: NxType.display.copyWith(
                  color: color,
                  height: 1,
                  fontSize: 22.sp,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            SizedBox(height: NxSpace.xxs),
            Row(children: [
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NxType.caption.copyWith(color: Hp.onHeroMuted, fontWeight: NxType.emphasis)),
              ),
              SizedBox(width: NxSpace.xxs * 0.5),
              AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, size: NxIconSize.xs * 0.7, color: Hp.onHeroMuted),
            ]),
          ],
        ),
      ),
    );
  }
}

// ── «شو بدك تعمل؟» ──────────────────────────────────────────────────────────

class _ActionGrid extends ConsumerWidget {
  const _ActionGrid({required this.me});
  final UserModel? me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiles = <Widget>[
      _ActionTile(
        icon: PhosphorIconsDuotone.userCheck,
        color: Hp.good,
        bg: Hp.goodBg,
        title: L.t("Today's check-in", 'حضور اليوم'),
        hint: L.t('Who came today', 'مين إجا اليوم'),
        onTap: () => _openCheckin(context, me),
      ),
      _ActionTile(
        icon: PhosphorIconsDuotone.paperPlaneRight,
        color: Hp.blueText,
        bg: Hp.blueBg,
        title: L.t('Message a player', 'رسالة للاعب'),
        hint: L.t('To one player or all', 'للاعب واحد أو للكل'),
        onTap: () => showQuickSendSheet(context),
      ),
      _ActionTile(
        icon: PhosphorIconsDuotone.megaphone,
        color: Hp.orangeText,
        bg: Hp.orangeBg,
        title: L.t('Alert all players', 'تنبيه لكل لاعبيّ'),
        hint: L.t('Push with sound', 'إشعار بصوت'),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const CoachBroadcastScreen()),
        ),
      ),
      _ActionTile(
        icon: PhosphorIconsDuotone.barbell,
        color: Hp.ink,
        bg: Hp.fill,
        title: L.t('My templates', 'قوالبي'),
        hint: L.t('Ready workouts to send', 'تمارين جاهزة تبعتها'),
        onTap: () => context.push('/coach_templates'),
      ),
      _ActionTile(
        icon: PhosphorIconsDuotone.userGear,
        color: Hp.inkSoft,
        bg: Hp.fill,
        title: L.t('Manage players', 'إدارة اللاعبين'),
        hint: L.t('Add or remove', 'إضافة أو إزالة'),
        onTap: () => context.push('/members_management'),
      ),
      _ActionTile(
        icon: PhosphorIconsDuotone.clockCounterClockwise,
        color: Hp.inkSoft,
        bg: Hp.fill,
        title: L.t('What I sent', 'شو بعتت'),
        hint: L.t('Messages history', 'سجل رسائلك'),
        onTap: () => context.push('/coach_notifications'),
      ),
      _ActionTile(
        icon: PhosphorIconsDuotone.barbell,
        color: Hp.orangeText,
        bg: Hp.orangeBg,
        title: L.t('Gym equipment', 'أجهزة النادي'),
        hint: L.t('What is here, and alternatives', 'الموجود، وبدائل التمارين'),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const GymTrainingScreen()),
        ),
      ),
      _ActionTile(
        icon: PhosphorIconsDuotone.qrCode,
        color: Hp.ink,
        bg: Hp.fill,
        title: L.t('Machines & QR', 'الأجهزة والـQR'),
        hint: L.t('NEXUS Scan', 'NEXUS Scan'),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const GymMachinesScreen()),
        ),
      ),
      // Only for a coach the super admin made an exercise reviewer.
      if (me?.exerciseReviewer ?? false)
        _ActionTile(
          icon: PhosphorIconsDuotone.sealCheck,
          color: Hp.goodText,
          bg: Hp.goodBg,
          title: L.t('Review exercises', 'مراجعة التمارين'),
          hint: L.t('What the plan engine uses', 'اللي بيستعمله محرك الخطط'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
                builder: (_) => const SaExerciseReviewScreen()),
          ),
        ),
    ];

    // Two columns, three rows — big targets, every one named.
    return Column(
      children: [
        for (var i = 0; i < tiles.length; i += 2) ...[
          if (i > 0) SizedBox(height: NxSpace.sm),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[i]),
                SizedBox(width: NxSpace.sm),
                Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox()),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.color,
    required this.bg,
    required this.title,
    required this.hint,
    required this.onTap,
  });

  final DuoIcon icon;
  final Color color;
  final Color bg;
  final String title;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: EdgeInsets.all(NxSpace.md),
        decoration: Hp.card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 11.w,
              height: 11.w,
              decoration: BoxDecoration(color: bg, borderRadius: NxRadius.mdAll),
              child: AppGlyph(icon, color: color, size: NxIconSize.md),
            ),
            SizedBox(height: NxSpace.sm),
            Text(title, style: Hp.heading),
            SizedBox(height: NxSpace.xxs * 0.5),
            Text(hint, style: Hp.caption),
          ],
        ),
      ),
    );
  }
}

void _openCheckin(BuildContext context, UserModel? me) {
  final gymId = me?.gymId ?? '';
  final uid = me?.uid ?? '';
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AdminCheckinView(gymId: gymId, adminUid: uid, coachUid: uid),
    ),
  );
}

// ── Section header ──────────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.link, required this.onTap});
  final String title;
  final String link;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(title, style: Hp.title)),
        Pressable(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: NxSpace.xs),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(link, style: NxType.body.copyWith(fontWeight: NxType.emphasis, color: Hp.blueText)),
              SizedBox(width: NxSpace.xxs * 0.5),
              AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, size: NxIconSize.xs * 0.8, color: Hp.blueText),
            ]),
          ),
        ),
      ],
    );
  }
}

// ── My players (first five) ─────────────────────────────────────────────────

class _PlayersPreview extends ConsumerWidget {
  const _PlayersPreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(coachMembersProvider).when(
          loading: () => Padding(
            padding: EdgeInsets.all(NxSpace.lg),
            child: const SkeletonListPage(count: 3),
          ),
          error: (e, _) => Text('${'error_prefix'.tr(context)} $e', style: Hp.caption),
          data: (players) {
            if (players.isEmpty) {
              return Container(
                width: double.infinity,
                padding: EdgeInsets.all(NxSpace.lg),
                decoration: Hp.card,
                child: Column(children: [
                  AppGlyph(PhosphorIconsDuotone.usersThree, color: Hp.muted, size: NxIconSize.lg),
                  SizedBox(height: NxSpace.xs),
                  Text('coach_assigned_will_appear'.tr(context),
                      textAlign: TextAlign.center, style: Hp.caption),
                ]),
              );
            }
            return Container(
              decoration: Hp.card,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < players.length && i < 5; i++) ...[
                    if (i > 0) Divider(height: 1, thickness: 1, color: Hp.line, indent: 18.w),
                    _PlayerRow(player: players[i]),
                  ],
                ],
              ),
            );
          },
        );
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({required this.player});
  final UserModel player;

  @override
  Widget build(BuildContext context) {
    final s = _status(context, player);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => context.push('/coach_player_detail', extra: player),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: NxSpace.md, vertical: NxSpace.sm),
          child: Row(
            children: [
              ClipOval(
                child: SizedBox(
                  width: 11.w,
                  height: 11.w,
                  child: UserAvatar(
                    size: 11.w,
                    shape: BoxShape.rectangle,
                    photoUrl: player.photoUrl,
                    avatarId: player.avatarId,
                    initials: _initials(player),
                  ),
                ),
              ),
              SizedBox(width: NxSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_name(player),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: Hp.heading),
                    Text(_meta(player),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: Hp.caption),
                  ],
                ),
              ),
              SizedBox(width: NxSpace.xs),
              Container(
                padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: NxSpace.xxs * 0.6),
                decoration: BoxDecoration(color: s.bg, borderRadius: NxRadius.pillAll),
                child: Text(s.label,
                    style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: s.color)),
              ),
              SizedBox(width: NxSpace.xxs),
              AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, size: NxIconSize.xs * 0.8, color: Hp.faint),
            ],
          ),
        ),
      ),
    );
  }
}

// ── «رسالة للاعب» — the quick-send form, now in a sheet ─────────────────────

/// The same form that sat at the bottom of the home page: recipients (search,
/// one player or all), type, title, message → coachRepository
/// .sendQuickNotification. Opened from the «رسالة للاعب» tile.
Future<void> showQuickSendSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(NxRadius.sheet)),
    ),
    builder: (_) => const _QuickSendSheet(),
  );
}

class _QuickSendSheet extends ConsumerStatefulWidget {
  const _QuickSendSheet();

  @override
  ConsumerState<_QuickSendSheet> createState() => _QuickSendSheetState();
}

class _QuickSendSheetState extends ConsumerState<_QuickSendSheet> {
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  String? _selectedPlayerUid;
  String _selectedType = 'coach_feedback';
  bool _sending = false;
  String _query = '';

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playersAsync = ref.watch(coachMembersProvider);
    final players = playersAsync.asData?.value ?? const <UserModel>[];

    return Padding(
      padding: EdgeInsets.fromLTRB(
        NxSpace.gutter,
        NxSpace.sm,
        NxSpace.gutter,
        MediaQuery.viewInsetsOf(context).bottom + NxSpace.lg,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 1.2.w,
                decoration: BoxDecoration(color: Hp.line, borderRadius: NxRadius.pillAll),
              ),
            ),
            SizedBox(height: NxSpace.md),
            Row(
              children: [
                Expanded(child: Text(L.t('Message a player', 'رسالة للاعب'), style: Hp.title)),
                Pressable(
                  onTap: () {
                    Navigator.of(context).pop();
                    context.push('/coach_notifications');
                  },
                  child: Padding(
                    padding: EdgeInsets.all(NxSpace.xxs),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      AppGlyph(PhosphorIconsDuotone.clockCounterClockwise, size: NxIconSize.xs, color: Hp.blueText),
                      SizedBox(width: NxSpace.xxs),
                      Text(L.t('What I sent', 'شو بعتت'),
                          style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: Hp.blueText)),
                    ]),
                  ),
                ),
              ],
            ),
            Text('coach_select_players_desc'.tr(context), style: Hp.caption),
            SizedBox(height: NxSpace.lg),

            _label('1 · ${'coach_recipients'.tr(context)}'),
            _recipients(playersAsync),
            SizedBox(height: NxSpace.lg),

            _label('2 · ${'coach_type'.tr(context)}'),
            Wrap(
              spacing: NxSpace.xs,
              runSpacing: NxSpace.xs,
              children: [
                for (final t in const ['coach_feedback', 'coach_plan', 'coach_reminder', 'coach_motivation'])
                  _pill(t.tr(context), _selectedType == t, () => setState(() => _selectedType = t)),
              ],
            ),
            SizedBox(height: NxSpace.lg),

            _label('3 · ${L.t('Message', 'الرسالة')}'),
            TextField(
              controller: _titleCtrl,
              decoration: _deco('coach_title_placeholder'.tr(context)),
              style: Hp.body.copyWith(fontWeight: NxType.emphasis),
            ),
            SizedBox(height: NxSpace.xs),
            TextField(
              controller: _bodyCtrl,
              maxLines: 3,
              decoration: _deco('coach_message_placeholder'.tr(context)),
              style: Hp.body,
            ),
            SizedBox(height: NxSpace.lg),

            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Hp.orange,
                foregroundColor: Hp.onOrange,
                disabledBackgroundColor: Hp.fill,
                minimumSize: Size(double.infinity, 6.h),
                shape: RoundedRectangleBorder(borderRadius: NxRadius.mdAll),
              ),
              onPressed: _sending ? null : () => _send(players),
              icon: _sending
                  ? SizedBox(
                      width: 5.w,
                      height: 5.w,
                      child: const CircularProgressIndicator(strokeWidth: 2, color: Hp.ink),
                    )
                  : AppGlyph(PhosphorIconsDuotone.paperPlaneRight, size: NxIconSize.sm),
              label: Text(
                _buttonText(players),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NxType.body.copyWith(fontWeight: NxType.strong),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String t) => Padding(
        padding: EdgeInsets.only(bottom: NxSpace.xs),
        child: Text(t, style: Hp.heading),
      );

  Widget _pill(String label, bool selected, VoidCallback onTap) => Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: NxMotion.fast,
          padding: EdgeInsets.symmetric(horizontal: NxSpace.sm, vertical: NxSpace.xs),
          decoration: BoxDecoration(
            color: selected ? Hp.ink : Hp.fill,
            borderRadius: NxRadius.pillAll,
          ),
          child: Text(label,
              style: NxType.caption.copyWith(
                fontWeight: NxType.emphasis,
                color: selected ? Colors.white : Hp.inkSoft,
              )),
        ),
      );

  InputDecoration _deco(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: Hp.body.copyWith(color: Hp.faint),
        filled: true,
        fillColor: Hp.fill,
        contentPadding: EdgeInsets.symmetric(horizontal: NxSpace.sm, vertical: NxSpace.sm),
        border: OutlineInputBorder(borderRadius: NxRadius.mdAll, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: NxRadius.mdAll,
          borderSide: const BorderSide(color: Hp.orange, width: 1.5),
        ),
      );

  Widget _recipients(AsyncValue<List<UserModel>> playersAsync) {
    return playersAsync.when(
      loading: () => const LinearProgressIndicator(color: Hp.orange),
      error: (e, _) => Text('${'error_prefix'.tr(context)} $e',
          style: Hp.caption.copyWith(color: Hp.danger)),
      data: (players) {
        if (players.isEmpty) {
          return Text('add_players_first_notifications'.tr(context), style: Hp.caption);
        }
        final selection = _selectedPlayerUid ?? players.first.uid;
        _selectedPlayerUid ??= selection;
        final q = _query.toLowerCase().trim();
        final filtered = q.isEmpty ? players : players.where((p) => _name(p).toLowerCase().contains(q)).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _searchCtrl,
              onChanged: (v) => debounceSetState(this, () => setState(() => _query = v)),
              style: Hp.body,
              decoration: _deco('search_player'.tr(context)).copyWith(
                prefixIcon: AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Hp.muted, size: NxIconSize.sm),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: AppGlyph(PhosphorIconsDuotone.x, color: Hp.muted, size: NxIconSize.sm),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
            ),
            SizedBox(height: NxSpace.xs),
            if (filtered.isEmpty)
              Text('${'no_results_found_for'.tr(context)} "$_query"', style: Hp.caption)
            else
              Wrap(
                spacing: NxSpace.xs,
                runSpacing: NxSpace.xs,
                children: [
                  if (q.isEmpty)
                    _pill(L.t('All (${players.length})', 'الكل (${players.length})'), selection == 'all',
                        () => setState(() => _selectedPlayerUid = 'all')),
                  for (final p in filtered)
                    _pill(_name(p), selection == p.uid, () => setState(() => _selectedPlayerUid = p.uid)),
                ],
              ),
          ],
        );
      },
    );
  }

  Future<void> _send(List<UserModel> players) async {
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (players.isEmpty) {
      AppSnackbar.warning(context, 'add_players_first'.tr(context));
      return;
    }
    if (title.isEmpty || body.isEmpty) {
      AppSnackbar.warning(context, 'write_title_and_message'.tr(context));
      return;
    }
    final targets = _selectedPlayerUid == 'all'
        ? players
        : players.where((p) => p.uid == (_selectedPlayerUid ?? players.first.uid)).toList();
    if (targets.isEmpty) {
      AppSnackbar.warning(context, 'select_a_player'.tr(context));
      return;
    }
    setState(() => _sending = true);
    try {
      await ref.read(coachRepositoryProvider).sendQuickNotification(
            targets: targets,
            title: title,
            body: body,
            type: _selectedType,
          );
      if (!mounted) return;
      // Shown first (on the page under the sheet), then the sheet closes
      // and reveals it.
      AppSnackbar.success(context, 'notification_sent'.tr(context));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'error_with_detail'.trP(context, {'e': e}));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _buttonText(List<UserModel> players) {
    if (_sending) return 'sending_ellipsis'.tr(context);
    if (players.isEmpty) return 'no_players_label'.tr(context);
    if (_selectedPlayerUid == 'all') {
      return 'send_to_all_count'.trP(context, {'count': players.length});
    }
    final selected = players.firstWhere(
      (p) => p.uid == (_selectedPlayerUid ?? players.first.uid),
      orElse: () => players.first,
    );
    return 'send_to_name'.trP(context, {'name': _name(selected)});
  }
}

// ── Helpers (unchanged rules) ───────────────────────────────────────────────

String _name(UserModel p) {
  final n = [p.firstName, p.lastName]
      .where((s) => s != null && s.trim().isNotEmpty)
      .map((s) => s!.trim())
      .join(' ');
  return n.isNotEmpty ? n : p.email.split('@').first;
}

String _initials(UserModel p) {
  final first = (p.firstName ?? p.email).trim();
  final last = (p.lastName ?? '').trim();
  return '${first.isEmpty ? 'P' : first[0]}${last.isEmpty ? '' : last[0]}'.toUpperCase();
}

String _meta(UserModel p) {
  final goal = _goalLabel(p.goal ?? 'get_fit');
  final w = p.weight == null ? '-' : '${p.weight!.toStringAsFixed(0)} ${L.t('kg', 'كغ')}';
  final h = p.height == null ? '-' : '${p.height!.toStringAsFixed(0)} ${L.t('cm', 'سم')}';
  return '$goal · $w · $h';
}

String _goalLabel(String value) {
  // The one goal list first (body_data.dart); older free-text values fall
  // through to the table below.
  if (canonicalBodyGoal(value).isNotEmpty) return bodyGoalLabel(value);
  if (L.isAr) {
    const ar = {
      'build_muscle': 'بناء عضل',
      'muscle_gain': 'بناء عضل',
      'lose_weight': 'خسارة وزن',
      'weight_loss': 'خسارة وزن',
      'get_fit': 'لياقة',
      'general_fitness': 'لياقة عامة',
      'gain_strength': 'زيادة قوة',
      'strength': 'قوة',
      'endurance': 'تحمّل',
      'tone': 'شدّ الجسم',
    };
    return ar[value.toLowerCase()] ?? _titleCase(value);
  }
  return _titleCase(value);
}

String _titleCase(String v) => v
    .replaceAll('_', ' ')
    .split(' ')
    .where((s) => s.isNotEmpty)
    .map((s) => '${s[0].toUpperCase()}${s.substring(1)}')
    .join(' ');

bool _needsAttention(UserModel p) {
  final remaining = p.amountRemaining ?? 0;
  final end = p.subscriptionEnd;
  final expiring = end != null && end.difference(DateTime.now()).inDays <= 7;
  return remaining > 0 || expiring;
}

({String label, Color color, Color bg}) _status(BuildContext context, UserModel p) {
  final remaining = p.amountRemaining ?? 0;
  final end = p.subscriptionEnd;
  if (remaining > 0) {
    return (label: 'payment_label'.tr(context), color: Hp.danger, bg: Hp.dangerBg);
  }
  if (end != null && end.isBefore(DateTime.now())) {
    return (label: 'expired_label'.tr(context), color: Hp.danger, bg: Hp.dangerBg);
  }
  if (end != null && end.difference(DateTime.now()).inDays <= 7) {
    return (label: 'expiring_label'.tr(context), color: Hp.warn, bg: Hp.warnBg);
  }
  return (label: 'coach_active'.tr(context), color: Hp.goodText, bg: Hp.goodBg);
}
