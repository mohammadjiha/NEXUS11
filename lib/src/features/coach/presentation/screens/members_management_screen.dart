import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/features/payment/commission_history_screen.dart';
import 'package:nexus/src/features/payment/commission_payment_dialog.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../core/widgets/whatsapp_dues_button.dart';
import '../../../admin/data/admin_repository.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../profile/data/body_data.dart';
import '../../../user/models/user_model.dart';
import '../../data/coach_repository.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'members_management_screen/phone_accepted.dart';
part 'members_management_screen/valid_value.dart';
part 'members_management_screen/add_player_form.dart';

class MembersManagementScreen extends ConsumerStatefulWidget {
  const MembersManagementScreen({super.key});

  @override
  ConsumerState<MembersManagementScreen> createState() =>
      _MembersManagementScreenState();
}

class _MembersManagementScreenState
    extends ConsumerState<MembersManagementScreen> {
  final _searchCtrl = TextEditingController();

  /// Kept in state rather than read off the controller inside build, so one
  /// setState per keystroke is the only rebuild.
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Reduces a phone number to its national part, so a typed number and a
  /// stored one can be compared at all.
  ///
  /// Numbers are stored E.164 by normalizePhoneForStorage ("+962791234567"),
  /// but a coach types what they know: "0791234567", "079 123 4567",
  /// "791234". Stripping to digits is not enough — the local form keeps a
  /// leading 0 that E.164 replaces with the country code, so "0791234567"
  /// is not a substring of "962791234567" and the search silently finds
  /// nothing. Which reads as "this member isn't here", the one wrong answer
  /// a search can give.
  ///
  /// So both sides are cut down to "791234567": digits only, then the
  /// country code or the trunk 0, whichever is present, removed.
  static String _nationalDigits(String input) {
    var d = input.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.startsWith('00962')) return d.substring(5);
    if (d.startsWith('962')) return d.substring(3);
    if (d.startsWith('0')) return d.substring(1);
    return d;
  }

  /// Members matching [_query], by name or phone.
  ///
  /// Filtered here and not in Firestore on purpose. A coach has tens of
  /// members, already streamed and in memory; querying per keystroke would
  /// bill a read per letter and still could not do substring or two-field
  /// matching, which Firestore cannot express.
  List<UserModel> _filter(List<UserModel> members) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return members;
    final qPhone = _nationalDigits(q);

    return members.where((m) {
      final name = '${m.firstName ?? ''} ${m.lastName ?? ''}'.toLowerCase();
      if (name.contains(q)) return true;
      if (qPhone.isNotEmpty) {
        if (_nationalDigits(m.phone ?? '').contains(qPhone)) return true;
      }
      return false;
    }).toList();
  }

  Widget _searchField() {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 3.w, 4.w, 1.w),
      child: TextField(
        controller: _searchCtrl,
        onChanged: (v) => setState(() {
          _query = v;
          _visible = _pageSize;
        }),
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: 14.sp, color: Hp.ink),
        decoration: InputDecoration(
          hintText: 'search_player'.tr(context),
          hintStyle: TextStyle(fontSize: 14.sp, color: Hp.muted),
          prefixIcon: AppGlyph(PhosphorIconsDuotone.magnifyingGlass,
              size: 18.sp, color: Hp.muted),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  icon: AppGlyph(PhosphorIconsDuotone.x,
                      size: 16.sp, color: Hp.muted),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() {
                      _query = '';
                      _visible = _pageSize;
                    });
                    FocusScope.of(context).unfocus();
                  },
                ),
          filled: true,
          fillColor: Colors.white,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 1.6.h),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.5.w),
            borderSide: const BorderSide(color: Hp.line),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.5.w),
            borderSide: const BorderSide(color: Hp.line),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.5.w),
            borderSide: const BorderSide(color: Hp.blueText, width: 1.5),
          ),
        ),
      ),
    );
  }

  /// Which slice of the members the chips above the list show. Combined with
  /// the search, so «عليهم مبالغ» + a typed name narrows both ways.
  _MemberFilter _filterChip = _MemberFilter.all;

  /// The FAB shows its label only while the list is at rest or scrolling up.
  /// Scrolling down shrinks it to a round button so it stops covering the
  /// card under the coach's thumb.
  bool _fabExtended = true;

  /// Cards are handed to the list five at a time. With hundreds of members
  /// (one gym has 255) building every card up front made the screen hitch on
  /// open; now the first five show at once and the next five are added each
  /// time the coach reaches the bottom, behind a small spinner.
  ///
  /// Only the cards are paged, not the Firestore read: the filter-chip counts
  /// and the name/phone search need every member, and Firestore can neither
  /// substring-match a name nor normalise a phone number, so a paged query
  /// would make the counts and search silently wrong. One query of a few
  /// hundred small documents is cheap; building a few hundred cards is not.
  static const _pageSize = 5;
  int _visible = _pageSize;
  bool _loadingMore = false;

  /// Called when the spinner at the bottom of the list is built — that is,
  /// when the coach has scrolled to it, or when the cards so far don't fill
  /// the screen. The short pause is what lets the spinner be seen at all.
  void _loadMore() {
    if (_loadingMore) return;
    _loadingMore = true;
    Future.delayed(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() {
        _visible += _pageSize;
        _loadingMore = false;
      });
    });
  }

  bool _onScroll(UserScrollNotification n) {
    final extend = n.direction != ScrollDirection.reverse;
    if (extend != _fabExtended) setState(() => _fabExtended = extend);
    return false;
  }

  bool _matchesChip(UserModel m, [_MemberFilter? filter]) {
    final s = _MemberStatus.of(m);
    switch (filter ?? _filterChip) {
      case _MemberFilter.all:
        return true;
      case _MemberFilter.owes:
        return (m.amountRemaining ?? 0) > 0;
      case _MemberFilter.expiring:
        return s.kind == _StatusKind.expiring;
      case _MemberFilter.expired:
        return s.kind == _StatusKind.expired;
    }
  }

  Widget _filterChips(List<UserModel> members) {
    Widget chip(_MemberFilter f, String label, Color tone) {
      final selected = _filterChip == f;
      final n = members.where((m) => _matchesChip(m, f)).length;
      return Padding(
        padding: EdgeInsetsDirectional.only(end: NxSpace.xs),
        child: Material(
          color: selected ? Hp.ink : Colors.white,
          shape: StadiumBorder(
            side: BorderSide(color: selected ? Hp.ink : Hp.line),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => setState(() {
              _filterChip = f;
              _visible = _pageSize;
            }),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.9.h),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (f != _MemberFilter.all) ...[
                    Container(
                      width: 7,
                      height: 7,
                      decoration:
                          BoxDecoration(color: tone, shape: BoxShape.circle),
                    ),
                    SizedBox(width: 1.5.w),
                  ],
                  Text(
                    label,
                    style: NxType.caption.copyWith(
                      fontWeight: NxType.emphasis,
                      color: selected ? Colors.white : Hp.inkSoft,
                    ),
                  ),
                  SizedBox(width: 1.5.w),
                  Text(
                    '$n',
                    style: NxType.caption.copyWith(
                      fontWeight: NxType.strong,
                      color: selected ? Hp.orange : Hp.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 5.2.h,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
        children: [
          chip(_MemberFilter.all, L.t('All', 'الكل'), Hp.ink),
          chip(_MemberFilter.owes, L.t('Owe money', 'عليهم مبالغ'), Hp.warn),
          chip(_MemberFilter.expiring, L.t('Expiring soon', 'ينتهي قريباً'),
              Hp.orange),
          chip(_MemberFilter.expired, L.t('Expired', 'منتهي'), Hp.danger),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final membersAsync = ref.watch(coachMembersProvider);

    return Scaffold(
      backgroundColor: Hp.ground,
      // «إضافة لاعب» — was an unlabelled person+ icon in the app bar, and the
      // empty state told the coach to "tap +". A named button where thumbs are.
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Hp.orange,
        foregroundColor: Hp.onOrange,
        elevation: 2,
        isExtended: _fabExtended,
        onPressed: () => _showAddPlayerModal(context),
        icon: const AppGlyph(PhosphorIconsDuotone.userPlus),
        label: Text(L.t('Add player', 'إضافة لاعب'),
            style: NxType.body.copyWith(fontWeight: NxType.strong, color: Hp.onOrange)),
      ),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        leading: AppBackButton(onPressed: () => context.pop()),
        title: Text(
          'coach_members'.tr(context),
          style: Hp.title,
        ),
        actions: [
          // Invoice history — labelled, not a bare receipt glyph.
          TextButton.icon(
            icon: AppGlyph(PhosphorIconsDuotone.receipt, color: Hp.goodText, size: NxIconSize.sm),
            label: Text(L.t('Invoices', 'الفواتير'),
                style: NxType.caption.copyWith(fontWeight: NxType.strong, color: Hp.goodText)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => CommissionHistoryScreen(
                  title: 'invoice_history_title'.tr(context),
                ),
              ),
            ),
          ),
          SizedBox(width: 2.w),
        ],
      ),
      body: membersAsync.when(
        data: (members) {
          if (members.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppGlyph(
                    PhosphorIconsDuotone.users,
                    size: 40.sp,
                    color: Hp.faint,
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    'coach_no_members_yet'.tr(context),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                      color: Hp.muted,
                    ),
                  ),
                  SizedBox(height: 1.h),
                  Text(
                    L.t('Tap «Add player» below to add your first one.',
                        'اكبس «إضافة لاعب» تحت لتضيف أول لاعب.'),
                    style: Hp.caption,
                  ),
                ],
              ),
            );
          }

          final searched = _filter(members);
          final shown = searched.where((m) => _matchesChip(m)).toList();
          final narrowed =
              _query.trim().isNotEmpty || _filterChip != _MemberFilter.all;

          return Column(
            children: [
              _searchField(),
              _filterChips(searched),
              // While searching or filtering, say how many matched. Without
              // it a short list is ambiguous: the coach cannot tell a
              // filtered list from a gym that only has two members.
              if (narrowed && shown.isNotEmpty)
                Padding(
                  padding: EdgeInsets.fromLTRB(5.w, 0.5.h, 5.w, 0),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      L.isAr
                          ? '${shown.length} من ${members.length}'
                          : '${shown.length} of ${members.length}',
                      style: TextStyle(
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.muted,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: shown.isEmpty
                    // Searched/filtered and found nothing. Distinct from the
                    // no-members-at-all state above, which tells the coach to
                    // add a player — useless advice when they do have members
                    // and simply mistyped a name.
                    ? Center(
                        child: Padding(
                          padding: EdgeInsets.all(8.w),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AppGlyph(PhosphorIconsDuotone.magnifyingGlass,
                                  size: 34.sp, color: Hp.faint),
                              SizedBox(height: 2.h),
                              Text(
                                _query.trim().isNotEmpty
                                    ? (L.isAr
                                        ? 'ما في عضو يطابق «${_query.trim()}»'
                                        : 'No member matches "${_query.trim()}"')
                                    : L.t('No members in this list',
                                        'ما في أعضاء بهاي القائمة'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Hp.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : NotificationListener<UserScrollNotification>(
                        onNotification: _onScroll,
                        // Paged five at a time (see _visible) and built lazily.
                        child: ListView.builder(
                          // The keyboard covers most of a phone screen, so
                          // the results the coach just searched for are
                          // behind it. Dragging the list puts it away.
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          // Bottom room so the last card clears the FAB.
                          padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 12.h),
                          itemCount: min(_visible, shown.length) +
                              (_visible < shown.length ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index < min(_visible, shown.length)) {
                              return _buildMemberCard(shown[index], context);
                            }
                            WidgetsBinding.instance
                                .addPostFrameCallback((_) => _loadMore());
                            return Padding(
                              padding: EdgeInsets.symmetric(vertical: 2.h),
                              child: const Center(
                                child: SizedBox.square(
                                  dimension: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Hp.orange,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          );
        },
        loading: () => const SkeletonListPage(count: 5),
        error: (err, stack) =>
            Center(child: Text('${'error_prefix'.tr(context)}$err')),
      ),
    );
  }

  /// One member, in two lines: who and how long they have left, then where
  /// their money stands. The three actions that used to be three full-width
  /// buttons on every card live behind ⋮, and tapping the card edits the
  /// player — so the list reads as a list, three or four cards to a screen
  /// instead of two.
  Widget _buildMemberCard(UserModel member, BuildContext context) {
    final status = _MemberStatus.of(member);
    final owes = member.amountRemaining ?? 0.0;
    final total = member.totalAmount ?? 0.0;
    final paid = member.amountPaid ?? 0.0;
    final name = '${member.firstName ?? ''} ${member.lastName ?? ''}'.trim();
    final jd = 'coach_jd'.tr(context);

    final bool noData = total <= 0;
    final double pct = noData ? 0.0 : (paid / total).clamp(0.0, 1.0);
    final Color barColor = noData
        ? Hp.line
        : owes <= 0
            ? Hp.good
            : paid <= 0
                ? Hp.danger
                : Hp.orange;

    final String statusText = switch (status.kind) {
      _StatusKind.expired => 'coach_expired'.tr(context),
      _StatusKind.expiring when status.daysLeft == 0 =>
        L.t('Ends today', 'ينتهي اليوم'),
      _StatusKind.expiring => L.isAr
          ? 'ينتهي خلال ${status.daysLeft} ${'coach_days'.tr(context)}'
          : 'Ends in ${status.daysLeft} days',
      _StatusKind.active => L.isAr
          ? '${'coach_active_status'.tr(context)} · باقي ${status.daysLeft} ${'coach_days'.tr(context)}'
          : 'Active · ${status.daysLeft} days left',
    };

    return Container(
      margin: EdgeInsets.only(bottom: NxSpace.xs),
      decoration: Hp.card,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: NxRadius.lgAll,
          onTap: () => _showAddPlayerModal(context, member),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
                NxSpace.sm, NxSpace.sm, NxSpace.xxs, NxSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // Their own photo or chosen avatar, with the status
                    // colour kept as a ring so it reads at a glance.
                    UserAvatar(
                      size: 11.w,
                      photoUrl: member.photoUrl,
                      avatarId: member.avatarId,
                      initials: (member.firstName ?? '').trim().isEmpty
                          ? ''
                          : member.firstName!.trim()[0].toUpperCase(),
                      borderColor: status.color,
                      borderWidth: 2,
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Hp.heading,
                          ),
                          SizedBox(height: 0.3.h),
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: status.color,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              SizedBox(width: 1.5.w),
                              Flexible(
                                child: Text(
                                  statusText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NxType.caption.copyWith(
                                    fontWeight: NxType.emphasis,
                                    color: status.textColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    _actionsMenu(context, member, owes),
                  ],
                ),
                SizedBox(height: 0.8.h),
                Padding(
                  padding: EdgeInsetsDirectional.only(end: NxSpace.xs),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              noData
                                  ? L.t('No amount set', 'ما في مبلغ محدد')
                                  : '${'coach_paid'.tr(context)} ${paid.toStringAsFixed(0)} / ${total.toStringAsFixed(0)} $jd',
                              style: NxType.caption.copyWith(color: Hp.muted),
                            ),
                            SizedBox(height: 0.6.h),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: pct,
                                backgroundColor: Hp.fill,
                                valueColor: AlwaysStoppedAnimation(barColor),
                                minHeight: 4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: 3.w),
                      if (owes > 0) ...[
                        // Paired with the "owes" pill rather than placed on
                        // its own: the amount and the way to ask for it
                        // should be one glance, not two.
                        WhatsAppDuesButton(
                          phone: member.phone,
                          playerName: name,
                          amountDue: owes,
                          compact: true,
                        ),
                        SizedBox(width: 1.5.w),
                        _pill(
                          '${'coach_owes'.tr(context)} ${owes.toStringAsFixed(0)} $jd',
                          fg: Hp.danger,
                          bg: Hp.dangerBg,
                        ),
                      ] else if (!noData)
                        _pill(
                          'coach_fully_paid'.tr(context),
                          fg: Hp.goodText,
                          bg: Hp.goodBg,
                          icon: PhosphorIconsDuotone.check,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill(String text,
      {required Color fg, required Color bg, DuoIcon? icon}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.6.h),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AppGlyph(icon, size: 14, color: fg),
            SizedBox(width: 1.w),
          ],
          Text(
            text,
            style: NxType.caption.copyWith(fontWeight: NxType.strong, color: fg),
          ),
        ],
      ),
    );
  }

  Widget _actionsMenu(BuildContext context, UserModel member, double owes) {
    PopupMenuItem<String> item(String value, DuoIcon icon, String label) {
      return PopupMenuItem<String>(
        value: value,
        child: Row(
          children: [
            AppGlyph(icon, size: 20, color: Hp.inkSoft),
            SizedBox(width: 3.w),
            Text(label, style: Hp.body),
          ],
        ),
      );
    }

    return PopupMenuButton<String>(
      tooltip: L.t('Actions', 'إجراءات'),
      icon: const AppGlyph(PhosphorIconsDuotone.dotsThreeVertical, color: Hp.muted),
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: NxRadius.mdAll),
      onSelected: (value) {
        switch (value) {
          case 'remind_pay':
            _sendAlert(
              context,
              member.uid,
              'coach_payment_reminder'.tr(context),
              '${'coach_pay_outstanding_balance'.tr(context)} $owes ${'coach_jd'.tr(context)}',
              type: 'payment_reminder',
            );
          case 'alert_expire':
            _sendAlert(
              context,
              member.uid,
              'coach_subscription_alert'.tr(context),
              'coach_sub_expiring_soon_renew'.tr(context),
              type: 'subscription_alert',
            );
          case 'edit':
            _showAddPlayerModal(context, member);
        }
      },
      itemBuilder: (_) => [
        item('remind_pay', PhosphorIconsDuotone.money,
            'coach_remind_pay'.tr(context)),
        item('alert_expire', PhosphorIconsDuotone.bellRinging,
            'coach_alert_expire'.tr(context)),
        const PopupMenuDivider(),
        item('edit', PhosphorIconsDuotone.notePencil, 'coach_edit_player'.tr(context)),
      ],
    );
  }

  void _sendAlert(
    BuildContext context,
    String uid,
    String title,
    String body, {
    String type = 'general',
  }) async {
    try {
      await ref
          .read(coachRepositoryProvider)
          .sendAlert(uid, title, body, type: type);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('coach_alert_sent'.tr(context)),
            backgroundColor: Hp.good,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${'error_prefix'.tr(context)}$e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showAddPlayerModal(BuildContext context, [UserModel? player]) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom +
                MediaQuery.of(ctx).viewPadding.bottom),
        child: AddPlayerForm(player: player),
      ),
    );
  }
}
