import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/features/payment/commission_payment_dialog.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/utils/intl_formatter.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../profile/presentation/widgets/body_data_status.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../core/widgets/whatsapp_dues_button.dart';
import '../../../admin/data/admin_repository.dart' hide PaymentRecord;
import '../../../auth/data/auth_repository.dart';
import '../../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../nutrition/data/daily_meal_tracking_repository.dart';
import '../../../smart_workout/providers/coach_plan_provider.dart';
import '../../../smart_workout/providers/split_setup_provider.dart';
import '../../../smart_workout/providers/workout_history_provider.dart';
import '../../../user/models/user_model.dart';
import '../../../wearables/providers/wearables_provider.dart';
import '../../data/coach_repository.dart';
import '../../models/payment_record.dart';
import '../../providers/coach_monitoring_provider.dart';
import 'coach_player_nutrition_detail_screen.dart';
import 'coach_workout_builder_screen.dart';
import '../../../smart_workout/presentation/widgets/plan_suggestions_panel.dart';
import '../../../smart_workout/presentation/widgets/player_health_panel.dart';
import '../../../journey/journey_widgets.dart';
import '../../../progress_report/progress_report_screen.dart';
import '../../../progress_mirror/mirror_home_screen.dart';

part 'coach_player_detail_screen/renew_subscription_sheet.dart';
part 'coach_player_detail_screen/coach_plan_tab.dart';
part 'coach_player_detail_screen/push_workout_template_sheet.dart';
part 'coach_player_detail_screen/edit_plan_sheet.dart';

class CoachPlayerDetailScreen extends ConsumerStatefulWidget {
  final UserModel? player;
  final String? playerName;

  const CoachPlayerDetailScreen({super.key, this.player, this.playerName});

  @override
  ConsumerState<CoachPlayerDetailScreen> createState() =>
      _CoachPlayerDetailScreenState();
}

class _CoachPlayerDetailScreenState
    extends ConsumerState<CoachPlayerDetailScreen> {
  int _currentTab = 0;
  bool _resettingPassword = false;

  @override
  Widget build(BuildContext context) {
    final player = _currentPlayer();
    if (player == null) {
      return const Scaffold(
        backgroundColor: Hp.ground,
        body: Center(child: CircularProgressIndicator(color: Hp.orange)),
      );
    }

    // The header (who, status, the tab bar) stays put; only the tab's
    // content scrolls under it.
    return Scaffold(
      backgroundColor: Hp.ground,
      body: Column(
        children: [
          _buildTopbar(player),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.only(top: NxSpace.xs),
              child: _buildCurrentTab(player),
            ),
          ),
        ],
      ),
    );
  }

  UserModel? _currentPlayer() {
    // Always resolve against the LIVE members stream so subscription / payment
    // edits made from ANY role (coach, admin, super-admin) show immediately.
    // The snapshot passed in via widget.player is only a fallback used until
    // the stream loads — relying on it alone left this screen showing stale
    // subscription data after an edit elsewhere.
    final players =
        ref.watch(coachMembersProvider).asData?.value ?? const <UserModel>[];
    final snapshot = widget.player;
    if (snapshot != null) {
      for (final p in players) {
        if (p.uid == snapshot.uid) return p;
      }
      return snapshot;
    }
    try {
      return players.firstWhere(
        (p) => '${p.firstName} ${p.lastName}'.trim() == widget.playerName,
      );
    } catch (e) {
      return null;
    }
  }

  String _displayName(UserModel player) {
    return '${player.firstName ?? ''} ${player.lastName ?? ''}'.trim();
  }

  String _formatDob(DateTime? date) {
    if (date == null) return 'unknown'.tr(context);
    return AppIntl.shortDateYear(context, date);
  }

  String _formatLastLogin(DateTime? date) {
    if (date == null) return 'never'.tr(context);
    return AppIntl.fullDateTime(context, date);
  }

  /// Who this is, and a tab bar you can see.
  ///
  /// The five sections used to be switched only by two of the quick-action
  /// tiles ("Training" → plan, "Payment" → finance). There was no way back
  /// to the overview except leaving the screen, and Body was unreachable.
  /// Now every section is a named tab, always on screen. (The history tab
  /// was an empty placeholder and is left out until it has something.)
  Widget _buildTopbar(UserModel player) {
    final status = player.isSubscriptionExpired
        ? ('expired_label'.tr(context), Hp.danger, Hp.dangerBg)
        : (player.isActive
            ? ('active_label'.tr(context), Hp.goodText, Hp.goodBg)
            : ('inactive_label'.tr(context), Hp.danger, Hp.dangerBg));
    final name = _displayName(player).isEmpty ? player.email : _displayName(player);
    final initials = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();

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
          NxSpace.sm,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadiusDirectional.only(
            bottomStart: Radius.circular(NxRadius.sheet),
            bottomEnd: Radius.circular(NxRadius.sheet),
          ),
          boxShadow: Hp.cardShadow,
        ),
        child: Column(
          children: [
            Row(
              children: [
                _circleButton(PhosphorIconsDuotone.arrowLeft, () => context.pop()),
                SizedBox(width: NxSpace.sm),
                ClipOval(
                  child: SizedBox(
                    width: 12.w,
                    height: 12.w,
                    child: UserAvatar(
                      size: 12.w,
                      shape: BoxShape.rectangle,
                      photoUrl: player.photoUrl,
                      avatarId: player.avatarId,
                      initials: initials,
                    ),
                  ),
                ),
                SizedBox(width: NxSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NxType.title.copyWith(color: Hp.ink)),
                      SizedBox(height: NxSpace.xxs * 0.5),
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: NxSpace.xxs * 0.5),
                        decoration: BoxDecoration(color: status.$3, borderRadius: NxRadius.pillAll),
                        child: Text(status.$1,
                            style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: status.$2)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: NxSpace.sm),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final t in const [0, 1, 2, 4]) _tabPill(t),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabPill(int tab) {
    final selected = _currentTab == tab;
    final icon = switch (tab) {
      1 => PhosphorIconsDuotone.barbell,
      2 => PhosphorIconsDuotone.heartbeat,
      4 => PhosphorIconsDuotone.money,
      _ => PhosphorIconsDuotone.user,
    };
    final label = switch (tab) {
      1 => L.t('Training', 'التمرين'),
      2 => L.t('Body', 'الجسم'),
      4 => L.t('Money', 'المالية'),
      _ => L.t('Overview', 'نظرة عامة'),
    };
    return Padding(
      padding: EdgeInsetsDirectional.only(end: NxSpace.xs),
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _currentTab = tab);
        },
        child: AnimatedContainer(
          duration: NxMotion.fast,
          padding: EdgeInsets.symmetric(horizontal: NxSpace.sm, vertical: NxSpace.xs),
          decoration: BoxDecoration(
            color: selected ? Hp.ink : Hp.fill,
            borderRadius: NxRadius.pillAll,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            AppGlyph(icon, size: NxIconSize.xs, color: selected ? Colors.white : Hp.inkSoft),
            SizedBox(width: NxSpace.xxs),
            Text(label,
                style: NxType.caption.copyWith(
                  fontWeight: NxType.emphasis,
                  color: selected ? Colors.white : Hp.inkSoft,
                )),
          ]),
        ),
      ),
    );
  }

  Widget _circleButton(DuoIcon icon, VoidCallback onTap) {
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: AppGlyph(icon, size: NxIconSize.md, color: Hp.ink),
      ),
    );
  }

  Widget _buildCurrentTab(UserModel player) {
    switch (_currentTab) {
      case 0:
        return _buildOverviewTab(player);
      case 1:
        return _buildTrainingTab(player, context);
      case 2:
        return _buildBodyTab(player, context);
      case 3:
        return _buildHistoryTab(player, context);
      case 4:
        return _buildFinanceTab(player, context);
      default:
        return const SizedBox();
    }
  }

  Widget _buildOverviewTab(UserModel player) {
    return Column(
      children: [
        _buildHeroSection(player),
        _buildQuickActions(player),
        CoachJourneyCard(player: player),
        _buildNutritionComplianceCard(player),
        _buildPersonalInfoCard(player, context),
        _buildAccountInfoCard(player, context),
        SizedBox(height: 4.h),
      ],
    );
  }

  Widget _buildNutritionComplianceCard(UserModel player) {
    final trackingAsync = ref.watch(last7DaysTrackingProvider(player.uid));

    return trackingAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (days) {
        // Only show if player has any tracking data
        final hasDays = days.any((d) => d.totalCount > 0);
        if (!hasDays) return const SizedBox.shrink();

        return Container(
          margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4.w),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AppGlyph.emoji('🍽️', size: 16.sp),
                  SizedBox(width: 2.w),
                  Text(
                    'nutrition_compliance_label'.tr(context),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'last_7_days_label'.tr(context),
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 2.h),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: days.reversed.map((d) {
                  final label = _shortDayLabel(d.date);
                  final rate = d.complianceRate;
                  final color = rate == 0
                      ? Hp.line
                      : rate < 0.5
                      ? Hp.orange
                      : Hp.good;

                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 0.5.w),
                      child: Column(
                        children: [
                          Container(
                            height: 7.h,
                            decoration: BoxDecoration(
                              color: Hp.fill,
                              borderRadius: BorderRadius.circular(2.w),
                            ),
                            alignment: Alignment.bottomCenter,
                            clipBehavior: Clip.hardEdge,
                            child: FractionallySizedBox(
                              heightFactor: d.totalCount == 0
                                  ? 0.05
                                  : rate.clamp(0.05, 1.0),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: color,
                                  borderRadius: BorderRadius.circular(2.w),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 0.5.h),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 11.sp,
                              color: Hp.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (d.totalCount > 0) ...[
                            Text(
                              '${d.completedCount}/${d.totalCount}',
                              style: TextStyle(
                                fontSize: 10.sp,
                                color: color,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );
  }

  String _shortDayLabel(String dateStr) {
    try {
      final parts = dateStr.split('-');
      final d = DateTime(
        int.parse(parts[0]),
        int.parse(parts[1]),
        int.parse(parts[2]),
      );
      final now = DateTime.now();
      if (d.day == now.day && d.month == now.month) return 'today'.tr(context);
      return DateFormat('EEE').format(d); // Mon, Tue...
    } catch (_) {
      return '';
    }
  }

  /// The navy hero: the four numbers a coach checks first. Same values as
  /// before; the made-up "Gamma membership plan" badge is gone (no such
  /// field exists — every player showed it).
  Widget _buildHeroSection(UserModel player) {
    final daysLeft = player.subscriptionEnd == null
        ? 0
        : max(0, player.subscriptionEnd!.difference(DateTime.now()).inDays);
    return Container(
      margin: EdgeInsets.fromLTRB(NxSpace.gutter, NxSpace.sm, NxSpace.gutter, NxSpace.lg),
      padding: EdgeInsets.all(NxSpace.lg),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: NxRadius.lgAll,
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'id_member_since'.trP(context, {
                    'id': player.uid.substring(0, 4).toUpperCase(),
                    'date': DateFormat('d MMM yyyy').format(player.subscriptionStart ?? player.createdAt),
                  }),
                  style: NxType.caption.copyWith(color: Hp.onHeroMuted, fontWeight: NxType.emphasis),
                ),
              ),
              _buildHeroBadge('🔥 ${player.currentStreak} ${'streak_label'.tr(context)}', Hp.heroRaised, Colors.white),
            ],
          ),
          // Goal and level in the words the player sees, and when the
          // numbers were last confirmed.
          SizedBox(height: NxSpace.sm),
          BodyDataSummaryRow(player: player, onDark: true),
          SizedBox(height: NxSpace.lg),
          Row(
            children: [
              _buildHeroStat('${player.totalSessionsCompleted}', 'sessions_upper'.tr(context)),
              _buildHeroVerticalDivider(),
              _buildHeroStat('${player.adherenceScore.toInt()}%', 'adherence_upper'.tr(context)),
              _buildHeroVerticalDivider(),
              _buildHeroStat(
                '${player.weightProgress > 0 ? '+' : ''}${player.weightProgress} ${L.t('kg', 'كغ')}',
                'progress_upper'.tr(context),
              ),
              _buildHeroVerticalDivider(),
              _buildHeroStat(
                '$daysLeft',
                L.t('Days left', 'يوم باقي'),
                color: daysLeft <= 7 ? Hp.orange : Colors.white,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroBadge(String text, Color bgColor, Color textColor) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: NxSpace.xxs * 0.6),
      decoration: BoxDecoration(color: bgColor, borderRadius: NxRadius.pillAll),
      child: EmojiLabel(text, color: textColor, style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: textColor)),
    );
  }

  Widget _buildHeroStat(String value, String label, {Color color = Colors.white}) {
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: NxType.heading.copyWith(color: color, fontWeight: FontWeight.w900)),
          ),
          SizedBox(height: NxSpace.xxs * 0.5),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: NxType.caption.copyWith(color: Hp.onHeroMuted)),
        ],
      ),
    );
  }

  Widget _buildHeroVerticalDivider() {
    return Container(height: 4.h, width: 1, color: Colors.white.withValues(alpha: 0.12));
  }

  /// «شو بدك تعمل مع هاللاعب؟» — every action, named and grouped.
  ///
  /// These were eleven emoji tiles in one sideways-scrolling strip: only the
  /// first four were on screen, the rest had to be discovered by swiping, and
  /// two of them («Monitor» and «Report») shared the same 📋. Now they are
  /// three labelled groups, all visible: talk to them, their training and
  /// food, their subscription. Same eleven actions, same destinations.
  Widget _buildQuickActions(UserModel player) {
    void openChat() {
      final coachUid = ref.read(currentUserModelProvider).value?.uid;
      if (coachUid != null && widget.player != null) {
        final name = [
          widget.player!.firstName,
          widget.player!.lastName,
        ].where((p) => p != null).join(' ');
        final displayName = name.trim().isEmpty ? widget.player!.email : name.trim();
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => HumanCoachChatScreen(
              chatId: '${widget.player!.uid.trim()}_${coachUid.trim()}',
              participantName: displayName,
              isCoachView: true,
            ),
          ),
        );
      }
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: NxSpace.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(L.t('What do you want to do?', 'شو بدك تعمل؟'), style: Hp.title),
          SizedBox(height: NxSpace.sm),
          _qaGroup(L.t('Talk to them', 'تواصل'), [
            _buildQaItem(PhosphorIconsDuotone.chatCircle, 'message_label'.tr(context), openChat,
                color: Hp.blueText, bg: Hp.blueBg),
            // Reaches a player who never installed NEXUS — prefilled with
            // what they owe.
            _buildQaItem(
              PhosphorIconsDuotone.deviceMobile,
              'whatsapp_label'.tr(context),
              () => openWhatsAppToPlayer(
                context,
                phone: player.phone,
                playerName: '${player.firstName ?? ''} ${player.lastName ?? ''}'.trim(),
                amountDue: player.amountRemaining,
              ),
              color: const Color(0xFF128C7E),
              bg: const Color(0xFFE3F5F1),
            ),
            _buildQaItem(PhosphorIconsDuotone.alarm, 'session_label'.tr(context), () => _scheduleSessionFlow(player),
                color: Hp.orangeText, bg: Hp.orangeBg),
          ]),
          SizedBox(height: NxSpace.sm),
          _qaGroup(L.t('Training & food', 'التمرين والأكل'), [
            _buildQaItem(PhosphorIconsDuotone.barbell, L.t('Workout plan', 'خطة التمرين'),
                () => setState(() => _currentTab = 1)),
            _buildQaItem(PhosphorIconsDuotone.forkKnife, 'nutrition_label'.tr(context), () {
              if (widget.player != null) {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => CoachPlayerNutritionDetailScreen(player: widget.player!)),
                );
              }
            }),
            _buildQaItem(PhosphorIconsDuotone.chartLineUp, 'monitor_label'.tr(context),
                () => context.push('/coach_monitoring', extra: player)),
            _buildQaItem(PhosphorIconsDuotone.fileText, L.t('Report', 'التقرير'), () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ProgressReportScreen(player: player)),
              );
            }),
            // Only what the player chose to share — the rules enforce it.
            _buildQaItem(PhosphorIconsDuotone.camera, L.t('Mirror', 'المرآة'), () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => MirrorHomeScreen(uid: player.uid, coachView: true, playerName: player.firstName),
                ),
              );
            }),
          ]),
          SizedBox(height: NxSpace.sm),
          _qaGroup(L.t('Subscription', 'الاشتراك'), [
            _buildQaItem(PhosphorIconsDuotone.money, 'payment_label'.tr(context),
                () => setState(() => _currentTab = 4),
                color: Hp.goodText, bg: Hp.goodBg),
            _buildQaItem(PhosphorIconsDuotone.arrowsClockwise, 'renew_label'.tr(context), () => _showRenewSheet(player),
                color: Hp.goodText, bg: Hp.goodBg),
            _buildQaItem(PhosphorIconsDuotone.calendarPlus, 'edit_sub_label'.tr(context), () => _showEditSubSheet(player),
                color: Hp.goodText, bg: Hp.goodBg),
          ]),
          SizedBox(height: NxSpace.lg),
        ],
      ),
    );
  }

  /// One labelled card of actions, three to a row.
  Widget _qaGroup(String title, List<Widget> items) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(NxSpace.sm, NxSpace.sm, NxSpace.sm, NxSpace.xs),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.only(start: NxSpace.xxs, bottom: NxSpace.xs),
            child: Text(title, style: NxType.caption.copyWith(color: Hp.muted, fontWeight: NxType.emphasis)),
          ),
          LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth / 3;
              return Wrap(
                children: [for (final it in items) SizedBox(width: w, child: it)],
              );
            },
          ),
        ],
      ),
    );
  }

  // ─── Schedule Session (ring + notification reminder on the player's own
  // device) ─────────────────────────────────────────────────────────────────
  Future<void> _scheduleSessionFlow(UserModel player) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
    );
    if (time == null || !mounted) return;

    final sessionAt = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );

    final noteCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(
          'schedule_session_title'.tr(context),
          style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'schedule_session_desc'.tr(context),
              style: TextStyle(fontSize: 13.sp, color: Hp.muted),
            ),
            SizedBox(height: 1.5.h),
            Text(
              DateFormat('EEE, MMM d · h:mm a').format(sessionAt),
              style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 1.5.h),
            TextField(
              controller: noteCtrl,
              decoration: InputDecoration(
                hintText: 'schedule_session_note_hint'.tr(context),
                hintStyle: const TextStyle(fontSize: 13),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('go_back'.tr(context)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'schedule_session_confirm'.tr(context),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final coachUid = ref.read(currentUserModelProvider).value?.uid;
      await FirebaseFirestore.instance
          .collection('users')
          .doc(player.uid)
          .collection('appData')
          .doc('coach_session')
          .set({
            'sessionAt': Timestamp.fromDate(sessionAt),
            'note': noteCtrl.text.trim(),
            'setByCoachUid': coachUid,
            'updatedAt': FieldValue.serverTimestamp(),
          });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'session_scheduled_success'.trP(context, {
              'date': DateFormat('EEE, MMM d · h:mm a').format(sessionAt),
            }),
          ),
          backgroundColor: Hp.good,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('session_scheduled_error'.tr(context)),
          backgroundColor: Hp.danger,
        ),
      );
    }
  }

  Widget _buildQaItem(
    DuoIcon icon,
    String title,
    VoidCallback onTap, {
    Color color = Hp.ink,
    Color bg = Hp.fill,
  }) {
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: NxSpace.xs, horizontal: NxSpace.xxs),
        child: Column(
          children: [
            Container(
              width: 12.w,
              height: 12.w,
              decoration: BoxDecoration(color: bg, borderRadius: NxRadius.mdAll),
              child: AppGlyph(icon, color: color, size: NxIconSize.md),
            ),
            SizedBox(height: NxSpace.xxs),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: Hp.ink),
            ),
          ],
        ),
      ),
    );
  }

  void _showAiTrackingSheet(UserModel player, BuildContext context) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: EdgeInsets.fromLTRB(
            5.w,
            4.h,
            5.w,
            MediaQuery.of(ctx).viewInsets.bottom +
                MediaQuery.of(ctx).viewPadding.bottom +
                3.h,
          ),
          height: 75.h,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'coach_ai_nutrition_tracking'.tr(context),
                    style: TextStyle(
                      fontSize: 22.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 3.w,
                      vertical: 0.8.h,
                    ),
                    decoration: BoxDecoration(
                      color: Hp.blueBg,
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Text(
                      'today'.tr(context),
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w700,
                        color: Hp.blueText,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.h),
              Text(
                'monitor_name_macro_adherence'.trP(context, {
                  'name': _displayName(player),
                }),
                style: TextStyle(
                  fontSize: 12.sp,
                  color: Hp.muted,
                ),
              ),
              SizedBox(height: 4.h),
              _buildMacroProgress(
                'protein_title'.tr(context),
                150,
                200,
                Hp.blue,
              ),
              SizedBox(height: 2.h),
              _buildMacroProgress(
                'carbs_title'.tr(context),
                200,
                250,
                Hp.orange,
              ),
              SizedBox(height: 2.h),
              _buildMacroProgress('fat_title'.tr(context), 50, 70, Colors.red),
              SizedBox(height: 4.h),
              Container(
                padding: EdgeInsets.all(4.w),
                decoration: BoxDecoration(
                  color: Hp.fill,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: Row(
                  children: [
                    AppGlyph(
                      PhosphorIconsDuotone.chartLineUp,
                      color: Hp.blueText,
                      size: 24.sp,
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Text(
                        'coach_ai_analysis_macro_warning'.tr(context),
                        style: TextStyle(
                          fontSize: 12.sp,
                          color: Hp.ink,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 6.5.h,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.blueText,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3.w),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(
                    'close'.tr(context),
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMacroProgress(
    String label,
    int current,
    int target,
    Color color,
  ) {
    double progress = current / target;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700),
            ),
            Text(
              '$current / $target g',
              style: TextStyle(fontSize: 12.sp, color: Colors.grey[700]),
            ),
          ],
        ),
        SizedBox(height: 1.h),
        ClipRRect(
          borderRadius: BorderRadius.circular(2.w),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 1.5.h,
            backgroundColor: Hp.line,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  void _showRenewSheet(UserModel player) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => RenewSubscriptionSheet(player: player),
    );
  }

  void _showEditSubSheet(UserModel player) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) =>
          RenewSubscriptionSheet(player: player, isEditMode: true),
    );
  }

  Widget _buildPersonalInfoCard(UserModel player, BuildContext context) {
    return _buildCard(
      title: 'personal_info'.tr(context),
      icon: '👤',
      iconBg: Hp.blueBg,
      iconColor: Hp.blueText,
      children: [
        _buildInfoRow('full_name'.tr(context), _displayName(player)),
        _buildDivider(),
        _buildInfoRow(
          'date_of_birth'.tr(context),
          _formatAgeAndDob(player.dateOfBirth, context),
        ),
        _buildDivider(),
        _buildInfoRow('gender'.tr(context), player.gender ?? 'male'),
        _buildDivider(),
        _buildInfoRow(
          'phone'.tr(context),
          player.phone ?? '0780805230',
          valueColor: Hp.blueText,
        ),
        _buildDivider(),
        _buildInfoRow(
          'email'.tr(context),
          player.email,
          valueColor: Hp.blueText,
        ),
        _buildDivider(),
        _buildInfoRow(
          'gym'.tr(context),
          player.gymId ?? 'Iron Peak Gym',
        ),
        _buildDivider(),
        _buildInfoRow(
          'coach'.tr(context),
          player.assignedCoachName ?? 'qutaiba',
        ),
        _buildDivider(),
        _buildInfoRow(
          'training_mode'.tr(context),
          player.trainingMode ?? 'gym_only',
        ),
      ],
    );
  }

  String _formatAgeAndDob(DateTime? date, BuildContext context) {
    if (date == null) return 'Dec 31, 2006 (20 ${'years_short'.tr(context)})';
    int age = DateTime.now().year - date.year;
    return '${DateFormat('MMM d, yyyy').format(date)} ($age ${'years_short'.tr(context)})';
  }

  Widget _buildAccountInfoCard(UserModel player, BuildContext context) {
    return _buildCard(
      title: 'account'.tr(context),
      icon: '🔐',
      iconBg: const Color(0xFFF3E8FF),
      iconColor: Colors.purple,
      children: [
        _buildInfoRow(
          'username'.tr(context),
          '@${player.firstName ?? 'غالب'}',
          valueColor: Hp.blueText,
        ),
        _buildDivider(),
        _buildInfoRow('login_email'.tr(context), player.email),
        _buildDivider(),
        // The plaintext temp password now lives in the isolated
        // users/{uid}/credentials/current subcollection (see
        // firestore.rules), not on the bulk-loaded UserModel, so it's
        // fetched on demand instead of read off `player` directly.
        FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          future: FirebaseFirestore.instance
              .collection('users')
              .doc(player.uid)
              .collection('credentials')
              .doc('current')
              .get(),
          builder: (context, snap) {
            final pw = snap.data?.data()?['password'] as String?;
            return _buildInfoRow(
              'password'.tr(context),
              (pw != null && pw.isNotEmpty) ? pw : '........',
            );
          },
        ),
        _buildDivider(),
        _buildInfoRow(
          'account_status'.tr(context),
          player.isSubscriptionExpired
              ? 'coach_expired'.tr(context)
              : (player.isActive
                    ? 'active'.tr(context)
                    : 'suspended'.tr(context)),
          valueColor: player.isSubscriptionExpired || !player.isActive
              ? Colors.red
              : Colors.green,
        ),
        _buildDivider(),
        _buildInfoRow(
          'last_login'.tr(context),
          _formatLastLogin(player.lastLogin),
        ),
        _buildDivider(),
        _buildInfoRow(
          'device'.tr(context),
          (player.deviceInfo == null || player.deviceInfo!.isEmpty)
              ? '—'
              : player.deviceInfo!,
        ),
        _buildDivider(),
        _buildInfoRow(
          'app_version'.tr(context),
          (player.appVersion == null || player.appVersion!.isEmpty)
              ? '—'
              : 'NEXUS v${player.appVersion}',
        ),
        _buildDivider(),
        _buildResetPasswordRow(context, player),
      ],
    );
  }

  // Was previously a purely decorative row with no onTap handler at all —
  // looked like a working "reset password" action but did nothing when
  // tapped. Wired up to actually call updatePlayerPassword, mirroring the
  // admin panel's auto-generate reset flow (admin_players_view.dart's
  // _resetPlayerPassword): generates a fresh password, marks it temporary
  // (player must set their own on next login), shows it to the coach so
  // they can share it, and refreshes the coach's player list so the
  // password field above reflects it immediately.
  Future<void> _resetPlayerPassword(
    BuildContext context,
    UserModel player,
  ) async {
    if (_resettingPassword) return;
    setState(() => _resettingPassword = true);

    // Cryptographically secure random. The previous version derived all
    // characters deterministically from a single microsecond timestamp, so
    // anyone who knew roughly when the reset happened (~1M candidates per
    // second) could reconstruct the whole password. Random.secure() draws
    // from the platform CSPRNG — no timestamp correlation, each character
    // independently unpredictable.
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    final rnd = Random.secure();
    final newPw = List.generate(
      10,
      (_) => chars[rnd.nextInt(chars.length)],
    ).join();

    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('updatePlayerPassword')
          .call({
            'targetUid': player.uid,
            'newPassword': newPw,
            'temporary': true,
          });
      final authEmail =
          (result.data as Map?)?['authEmail'] as String? ?? player.email;
      // Auto-copy the new password so the coach can paste it straight to the
      // player, then show a PERSISTENT dialog with copy buttons (the old
      // SnackBar disappeared after 8s and couldn't be copied).
      await Clipboard.setData(ClipboardData(text: newPw));
      if (context.mounted) {
        await _showResetCredsDialog(context, newPw, authEmail);
      }
      ref.invalidate(coachMembersProvider);
    } on FirebaseFunctionsException catch (e) {
      // Named causes, not the exception.
      //
      // This used to interpolate the error object straight into the message,
      // so a coach whose player had no Auth account got a red box holding a
      // Dart stack trace — package paths, <asynchronous suspension>, the lot.
      // Nothing in it said what was wrong or what to do, and the part that
      // mattered (the cause) was the one part it did not contain.
      final msg = switch (e.code) {
        // The Firestore document outlived its Auth account — see
        // _authUpdateError in functions/index.js. Not something a coach can
        // fix from the app, so the message says who can.
        'data-loss' =>
          'حساب هذا اللاعب مفقود من نظام تسجيل الدخول، فما بقدر أعيّن له كلمة مرور. '
              'لازم يتصلّح من الإدارة — تواصل مع الدعم.',
        'permission-denied' => 'حساب هذا اللاعب معطّل.',
        'already-exists' => 'البريد الإلكتروني مستخدم بحساب آخر.',
        'invalid-argument' => 'كلمة المرور مرفوضة — لازم ٦ محارف على الأقل.',
        'unauthenticated' || 'not-found' =>
          'ما عندك صلاحية على هذا اللاعب، أو حسابه غير موجود.',
        _ => 'ما زبطت إعادة التعيين. جرّب كمان مرة، وإذا تكررت تواصل مع الدعم.',
      };
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg, style: TextStyle(fontSize: 14.sp)),
            backgroundColor: Hp.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _resettingPassword = false);
    }
  }

  /// Shows the freshly reset credentials with easy copy actions so the coach
  /// can hand them to the player. The password is already on the clipboard.
  Future<void> _showResetCredsDialog(
    BuildContext context,
    String newPw,
    String authEmail,
  ) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isAr ? 'تم إعادة تعيين كلمة المرور' : 'Password reset',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isAr
                  ? 'تم نسخ كلمة المرور تلقائياً — أعطها للاعب.'
                  : 'Password copied automatically — share it with the player.',
              style:
                  TextStyle(fontSize: 13.sp, color: Hp.muted),
            ),
            SizedBox(height: 1.5.h),
            _credRow(isAr ? 'الإيميل' : 'Email', authEmail),
            SizedBox(height: 1.h),
            _credRow(isAr ? 'كلمة المرور' : 'Password', newPw),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              final label = isAr ? 'الإيميل' : 'Email';
              final pwLabel = isAr ? 'كلمة المرور' : 'Password';
              await Clipboard.setData(
                ClipboardData(text: '$label: $authEmail\n$pwLabel: $newPw'),
              );
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text(isAr ? 'تم نسخ البيانات' : 'Copied')),
                );
              }
            },
            icon: const AppGlyph(PhosphorIconsDuotone.copy, size: 18),
            label: Text(isAr ? 'نسخ الكل' : 'Copy all'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(isAr ? 'تم' : 'Done'),
          ),
        ],
      ),
    );
  }

  Widget _credRow(String label, String value) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(2.w),
      ),
      child: Row(
        children: [
          Text(
            '$label: ',
            style: TextStyle(fontSize: 13.sp, color: Hp.muted),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Hp.ink,
              ),
            ),
          ),
          GestureDetector(
            onTap: () => Clipboard.setData(ClipboardData(text: value)),
            child: AppGlyph(PhosphorIconsDuotone.copy,
                size: 16.sp, color: Hp.blueText),
          ),
        ],
      ),
    );
  }

  Widget _buildResetPasswordRow(BuildContext context, UserModel player) {
    return InkWell(
      onTap: _resettingPassword
          ? null
          : () => _resetPlayerPassword(context, player),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 1.5.h),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                AppGlyph.emoji('🔑', size: 16.sp),
                SizedBox(width: 2.w),
                Text(
                  'coach_reset_password'.tr(context),
                  style: TextStyle(
                    fontSize: 14.sp,
                    color: Hp.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            _resettingPassword
                ? SizedBox(
                    width: 14.sp,
                    height: 14.sp,
                    child: const CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    'coach_send_email'.tr(context),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.blueText,
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _buildDivider() {
    return const Divider(color: Hp.line, height: 1, thickness: 1);
  }

  Widget _buildTrainingTab(UserModel player, BuildContext context) {
    // Suggestions from the player's own sessions first — they are about the
    // plan below, and waiting on the coach's decision.
    return Column(
      children: [
        // Health check (and the clear that lets the automatic plan run) and
        // the latest weekly check-in — before suggestions, as they can stop
        // the plan altogether.
        PlayerHealthPanel(playerId: player.uid),
        PlanSuggestionsPanel(playerId: player.uid, coachView: true),
        _CoachPlanTab(player: player),
      ],
    );
  }

  Widget _buildBodyTab(UserModel player, BuildContext context) {
    final metricsAsync = ref.watch(
      playerHealthMetricsStreamProvider(player.uid),
    );

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
      child: metricsAsync.when(
        data: (data) {
          if (data == null) {
            return Container(
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4.w),
                border: Border.all(color: Hp.line, width: 0.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const AppGlyph(
                        PhosphorIconsDuotone.watch,
                        color: Hp.muted,
                        size: 18,
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        'ضربات القلب والنوم',
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 1.5.h),
                  Text(
                    'اللاعب لسا ما ربط ساعته أو ما فتح تطبيقه بعد لآخر مرة — رح تظهر البيانات هون أول ما يزامن.',
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: Hp.muted,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            );
          }

          final heartRate = data['heartRateBpm'] as num?;
          final sleepMinutes = data['sleepMinutes'] as num?;
          final sleepQuality = data['sleepQuality'] as String?;
          final updatedAt = data['updatedAt'];
          final bedtime = data['bedtime'];
          final wakeTime = data['wakeTime'];
          // Today's running totals, stamped with the day they belong to.
          final steps = (data['stepsToday'] as num?)?.toInt() ?? 0;
          final activeKcal = (data['activeKcalToday'] as num?)?.toInt() ?? 0;
          final activityDay = data['activityDay'] as String?;
          final now = DateTime.now();
          final todayKey =
              '${now.year}-${now.month.toString().padLeft(2, '0')}-'
              '${now.day.toString().padLeft(2, '0')}';
          // A count from an earlier day is labelled with that day, never
          // passed off as today's.
          String activityLabel(String what) {
            if (activityDay == null || activityDay == todayKey) {
              return '$what اليوم';
            }
            final d = DateTime.tryParse(activityDay);
            return d == null ? what : '$what ${DateFormat('d MMM').format(d)}';
          }

          String? lastSynced;
          if (updatedAt != null) {
            final dt = (updatedAt as dynamic).toDate() as DateTime;
            lastSynced = DateFormat('d MMM, h:mm a').format(dt);
          }

          final qualityLabel =
              {
                'excellent': 'ممتاز',
                'good': 'جيد',
                'poor': 'قليل',
              }[sleepQuality] ??
              sleepQuality;
          final qualityColor =
              {
                'excellent': Hp.good,
                'good': Hp.orange,
                'poor': Hp.danger,
              }[sleepQuality] ??
              Hp.muted;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (lastSynced != null)
                Padding(
                  padding: EdgeInsets.only(bottom: 1.5.h),
                  child: Text(
                    'آخر مزامنة: $lastSynced',
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      color: Hp.muted,
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: EdgeInsets.all(3.5.w),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: AlignmentDirectional.topStart,
                          end: AlignmentDirectional.bottomEnd,
                          colors: [Hp.danger, Hp.danger],
                        ),
                        borderRadius: BorderRadius.circular(4.w),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const AppGlyph(
                            PhosphorIconsDuotone.heart,
                            color: Colors.white,
                            size: 16,
                          ),
                          SizedBox(height: 1.h),
                          Text(
                            heartRate != null ? '${heartRate.toInt()}' : '--',
                            style: TextStyle(
                              fontSize: 24.sp,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: -1,
                            ),
                          ),
                          Text(
                            'bpm',
                            style: TextStyle(
                              fontSize: 10.sp,
                              color: Colors.white.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Container(
                      padding: EdgeInsets.all(3.5.w),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4.w),
                        border: Border.all(
                          color: Hp.line,
                          width: 0.5,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const AppGlyph(
                            PhosphorIconsDuotone.moon,
                            color: Hp.orange,
                            size: 16,
                          ),
                          SizedBox(height: 1.h),
                          Text(
                            sleepMinutes != null
                                ? '${sleepMinutes.toInt() ~/ 60}h ${sleepMinutes.toInt() % 60}m'
                                : '--',
                            style: TextStyle(
                              fontSize: 20.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.ink,
                              letterSpacing: -0.5,
                            ),
                          ),
                          if (qualityLabel != null)
                            Text(
                              qualityLabel,
                              style: TextStyle(
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w700,
                                color: qualityColor,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (bedtime != null && wakeTime != null) ...[
                SizedBox(height: 1.5.h),
                Builder(
                  builder: (context) {
                    final bed = (bedtime as dynamic).toDate() as DateTime;
                    final wake = (wakeTime as dynamic).toDate() as DateTime;
                    return Text(
                      'النوم ${DateFormat('h:mm a').format(bed)} — الاستيقاظ ${DateFormat('h:mm a').format(wake)}',
                      style: TextStyle(
                        fontSize: 12.sp,
                        color: Hp.muted,
                      ),
                    );
                  },
                ),
              ],
              if (steps > 0 || activeKcal > 0) ...[
                SizedBox(height: 1.5.h),
                Row(
                  children: [
                    Expanded(
                      child: _healthStat(
                        icon: PhosphorIconsDuotone.personSimpleWalk,
                        color: Hp.blueText,
                        label: activityLabel('خطوات'),
                        value: steps > 0
                            ? NumberFormat.decimalPattern().format(steps)
                            : '--',
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: _healthStat(
                        icon: PhosphorIconsDuotone.fire,
                        color: Hp.orangeText,
                        label: activityLabel('سعرات الحركة'),
                        value: activeKcal > 0 ? '$activeKcal kcal' : '--',
                      ),
                    ),
                  ],
                ),
              ],
            ],
          );
        },
        loading: () => const SkeletonListPage(count: 5),
        error: (_, _) => Center(
          child: Text(
            'تعذر تحميل بيانات الصحة',
            style: TextStyle(fontSize: 14.sp, color: Colors.grey),
          ),
        ),
      ),
    );
  }

  Widget _healthStat({
    required DuoIcon icon,
    required Color color,
    required String label,
    required String value,
  }) {
    return Container(
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppGlyph(icon, color: color, size: 16),
          SizedBox(height: 1.h),
          Text(
            value,
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
              letterSpacing: -0.5,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.sp,
              fontWeight: FontWeight.w600,
              color: Hp.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryTab(UserModel player, BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
      child: Center(
        child: Text(
          'coach_activity_history_area'.tr(context),
          style: TextStyle(fontSize: 16.sp, color: Colors.grey),
        ),
      ),
    );
  }

  Widget _buildFinanceTab(UserModel player, BuildContext context) {
    final isExpired =
        player.subscriptionEnd != null &&
        player.subscriptionEnd!.isBefore(DateTime.now());

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 2.h),
          _buildSubscriptionCard(player, isExpired, context),
          if (isExpired) _buildRenewalAlert(player, context),
          SizedBox(height: 3.h),
          _buildFinancialSummary(player),
          SizedBox(height: 3.h),
          Text(
            'coach_payment_history'.tr(context),
            style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 2.h),
          _buildPaymentHistoryList(player, context),
          SizedBox(height: 10.h),
        ],
      ),
    );
  }

  Widget _buildSubscriptionCard(
    UserModel player,
    bool isExpired,
    BuildContext context,
  ) {
    return Container(
      padding: EdgeInsets.all(5.w),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          // Navy like every hero; red only when it has actually run out.
          colors: isExpired
              ? [Hp.danger, Hp.danger]
              : [Hp.hero, Hp.heroRaised],
        ),
        borderRadius: NxRadius.lgAll,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'coach_current_subscription'.tr(context),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontSize: 13.sp,
                ),
              ),
              AppGlyph(
                isExpired ? PhosphorIconsDuotone.warning : PhosphorIconsDuotone.checkCircle,
                color: Colors.white,
                size: 20.sp,
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          Text(
            player.subscriptionPlan ?? 'coach_custom_plan'.tr(context),
            style: TextStyle(
              color: Colors.white,
              fontSize: 22.sp,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 2.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'coach_expires_on'.tr(context),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 11.sp,
                    ),
                  ),
                  Text(
                    player.subscriptionEnd != null
                        ? DateFormat(
                            'MMM dd, yyyy',
                          ).format(player.subscriptionEnd!)
                        : 'never_label'.tr(context),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'coach_status'.tr(context),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 11.sp,
                    ),
                  ),
                  Text(
                    isExpired
                        ? 'expired_label'.tr(context)
                        : 'active_label'.tr(context),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRenewalAlert(UserModel player, BuildContext context) {
    return Container(
      margin: EdgeInsets.only(top: 2.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          AppGlyph(PhosphorIconsDuotone.info, color: Colors.red, size: 22.sp),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(
              'coach_subscription_expired_suspended'.tr(context),
              style: TextStyle(
                color: Colors.red[800],
                fontSize: 13.sp,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFinancialSummary(UserModel player) {
    final paymentsAsync = ref.watch(coachPaymentsProvider(player.uid));
    final payments = paymentsAsync.asData?.value ?? [];

    // Prefer the LIVE member record (coachMembersProvider is a realtime stream)
    // over the snapshot passed into this screen, so edits/deletions made from
    // the coach, admin, OR super-admin reflect here immediately.
    final members = ref.watch(coachMembersProvider).asData?.value ?? const [];
    final live = members.firstWhere(
      (m) => m.uid == player.uid,
      orElse: () => player,
    );

    // Totals come from the STORED fields — kept current by every add/delete/
    // edit — falling back to summing records only when a stored value is
    // missing (legacy docs).
    final double recordSum = payments.fold<double>(
      0.0,
      (sum, p) => sum + p.amount,
    );
    final double totalPaid = live.amountPaid ?? recordSum;
    final double totalAmount = (live.totalAmount ?? 0.0) > 0
        ? live.totalAmount!
        : totalPaid;
    final double remaining = (live.amountRemaining ?? (totalAmount - totalPaid))
        .clamp(0.0, double.infinity);

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildSummaryBox(
                'total_amount_label'.tr(context),
                '${totalAmount.toStringAsFixed(0)} JD',
                Hp.ink,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: _buildSummaryBox(
                'total_paid_label'.tr(context),
                '${totalPaid.toStringAsFixed(0)} JD',
                Colors.green,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: _buildSummaryBox(
                'remaining_label'.tr(context),
                '${remaining.toStringAsFixed(0)} JD',
                remaining > 0 ? Hp.orange : Colors.green,
              ),
            ),
          ],
        ),
        if (payments.isNotEmpty) ...[
          SizedBox(height: 1.h),
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: Text(
              'records_total_paid'.trP(context, {
                'count': payments.length,
                'total': totalPaid.toStringAsFixed(0),
              }),
              style: TextStyle(
                fontSize: 14.sp,
                color: Colors.grey[600],
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSummaryBox(String label, String amount, Color color) {
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: Hp.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12.sp,
              color: Colors.grey[600],
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            amount,
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentHistoryList(UserModel player, BuildContext context) {
    final paymentsAsync = ref.watch(coachPaymentsProvider(player.uid));
    return paymentsAsync.when(
      data: (payments) {
        final visiblePayments = payments.isEmpty
            ? _fallbackPaymentRecords(player, context)
            : payments;
        if (visiblePayments.isEmpty) {
          return Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 4.h),
              child: Text(
                'coach_no_payment_history'.tr(context),
                style: TextStyle(color: Colors.grey, fontSize: 14.sp),
              ),
            ),
          );
        }
        return ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: visiblePayments.length,
          itemBuilder: (context, index) {
            return _buildPaymentRecordCard(visiblePayments[index], player);
          },
        );
      },
      loading: () => const SkeletonListPage(count: 5),
      error: (e, st) => Center(child: Text('${'error_prefix'.tr(context)} $e')),
    );
  }

  List<PaymentRecord> _fallbackPaymentRecords(
    UserModel player,
    BuildContext context,
  ) {
    if (!player.isActive) return const [];

    final total = player.totalAmount ?? 0.0;
    final paid = player.amountPaid ?? 0.0;
    final remaining = player.amountRemaining ?? 0.0;

    final start = player.subscriptionStart ?? player.createdAt;
    final end = player.subscriptionEnd ?? start;
    return [
      PaymentRecord(
        id: 'current-finance',
        planName: player.subscriptionPlan ?? 'coach_custom_plan'.tr(context),
        amount: paid,
        totalAmount: total,
        discountAmount: player.discountAmount ?? 0.0,
        amountRemaining: remaining,
        paymentMethod: player.paymentMethod ?? 'pending_label'.tr(context),
        paymentDate: start,
        durationDays: end.difference(start).inDays,
        type: 'current_balance',
      ),
    ];
  }

  Future<void> _deletePaymentRecord(UserModel player, PaymentRecord p) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Hp.ink,
        title: Text(
          'delete_record'.tr(context),
          style: TextStyle(color: Colors.white, fontSize: 16.sp),
        ),
        content: Text(
          'delete_record_confirm_full'.tr(context),
          style: TextStyle(color: Colors.white70, fontSize: 13.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'cancel'.tr(context),
              style: const TextStyle(color: Colors.white54),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'delete_label'.tr(context),
              style: const TextStyle(color: Hp.danger),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(coachRepositoryProvider)
          .deletePaymentRecord(player.uid, p.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('error_with_detail'.trP(context, {'e': e})),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Widget _buildPaymentRecordCard(PaymentRecord p, UserModel player) {
    final isFallback = p.type == 'current_balance';

    return Container(
      margin: EdgeInsets.only(bottom: 2.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: Hp.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  p.planName,
                  style: TextStyle(
                    fontSize: 17.sp,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                isFallback
                    ? '-${p.amountRemaining.toStringAsFixed(0)} JD'
                    : '+${p.amount.toStringAsFixed(0)} JD',
                style: TextStyle(
                  fontSize: 19.sp,
                  fontWeight: FontWeight.bold,
                  color: isFallback ? Colors.red : Colors.green,
                ),
              ),
              // Taking a payment off the books is the owner's call — the
              // rules refuse a coach's delete (firestore.rules → payments).
              if (!isFallback &&
                  ref.watch(currentUserRoleProvider) != 'coach') ...[
                SizedBox(width: 2.w),
                GestureDetector(
                  onTap: () => _deletePaymentRecord(player, p),
                  child: AppGlyph(
                    PhosphorIconsDuotone.trash,
                    color: Colors.red.shade300,
                    size: 18.sp,
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: 0.6.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                DateFormat('MMM dd, yyyy').format(p.paymentDate),
                style: TextStyle(fontSize: 14.sp, color: Colors.grey[600]),
              ),
              Text(
                p.paymentMethod,
                style: TextStyle(fontSize: 14.sp, color: Colors.grey[600]),
              ),
            ],
          ),
          if (isFallback || p.totalAmount > 0 || p.amountRemaining > 0) ...[
            SizedBox(height: 1.2.h),
            Container(height: 1, color: Hp.fill),
            SizedBox(height: 1.2.h),
            Row(
              children: [
                Expanded(
                  child: _buildMiniFinanceValue(
                    'total_label'.tr(context),
                    p.totalAmount,
                    Hp.ink,
                  ),
                ),
                Expanded(
                  child: _buildMiniFinanceValue(
                    'paid_label'.tr(context),
                    p.amount,
                    Colors.green,
                  ),
                ),
                Expanded(
                  child: _buildMiniFinanceValue(
                    'remaining_label'.tr(context),
                    p.amountRemaining,
                    isFallback ? Colors.red : Hp.orange,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMiniFinanceValue(String label, double value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 13.sp, color: Colors.grey[600]),
        ),
        SizedBox(height: 0.3.h),
        Text(
          '${value.toStringAsFixed(0)} JD',
          style: TextStyle(
            fontSize: 15.sp,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildCard({
    required String title,
    required String icon,
    required Color iconBg,
    required Color iconColor,
    String? actionText,
    VoidCallback? onAction,
    required List<Widget> children,
  }) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: NxSpace.gutter, vertical: NxSpace.xs),
      padding: EdgeInsets.all(NxSpace.md),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10.w,
                height: 10.w,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Hp.fill, borderRadius: NxRadius.mdAll),
                child: AppGlyph.emoji(icon, size: 16.sp),
              ),
              SizedBox(width: NxSpace.sm),
              Expanded(child: Text(title, style: Hp.heading)),
              if (actionText != null && onAction != null)
                Pressable(
                  onTap: onAction,
                  child: Padding(
                    padding: EdgeInsets.all(NxSpace.xxs),
                    child: Text(actionText,
                        style: NxType.body.copyWith(fontWeight: NxType.emphasis, color: Hp.blueText)),
                  ),
                ),
            ],
          ),
          SizedBox(height: NxSpace.xs),
          ...children,
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: NxSpace.sm),
      child: Row(
        children: [
          Text(label, style: Hp.body.copyWith(color: Hp.muted)),
          SizedBox(width: NxSpace.sm),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: Hp.body.copyWith(fontWeight: NxType.emphasis, color: valueColor ?? Hp.ink),
            ),
          ),
        ],
      ),
    );
  }

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
