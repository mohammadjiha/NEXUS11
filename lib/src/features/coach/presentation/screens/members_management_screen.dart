import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/features/payment/commission_history_screen.dart';
import 'package:nexus/src/features/payment/commission_payment_dialog.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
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
        style: TextStyle(fontSize: 14.sp, color: const Color(0xFF0B1B3F)),
        decoration: InputDecoration(
          hintText: 'search_player'.tr(context),
          hintStyle: TextStyle(fontSize: 14.sp, color: const Color(0xFF5B6B8C)),
          prefixIcon: Icon(Icons.search_rounded,
              size: 18.sp, color: const Color(0xFF5B6B8C)),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  icon: Icon(Icons.close_rounded,
                      size: 16.sp, color: const Color(0xFF5B6B8C)),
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
            borderSide: const BorderSide(color: Color(0xFFE3E9F3)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.5.w),
            borderSide: const BorderSide(color: Color(0xFFE3E9F3)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.5.w),
            borderSide: const BorderSide(color: Color(0xFF1F5AE6), width: 1.5),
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
          color: selected ? Ax.ink : Colors.white,
          shape: StadiumBorder(
            side: BorderSide(color: selected ? Ax.ink : Ax.line),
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
                      color: selected ? Colors.white : Ax.inkSoft,
                    ),
                  ),
                  SizedBox(width: 1.5.w),
                  Text(
                    '$n',
                    style: NxType.caption.copyWith(
                      fontWeight: NxType.strong,
                      color: selected ? Ax.orange : Ax.muted,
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
          chip(_MemberFilter.all, L.t('All', 'الكل'), Ax.ink),
          chip(_MemberFilter.owes, L.t('Owe money', 'عليهم مبالغ'), Ax.warn),
          chip(_MemberFilter.expiring, L.t('Expiring soon', 'ينتهي قريباً'),
              Ax.orange),
          chip(_MemberFilter.expired, L.t('Expired', 'منتهي'), Ax.danger),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final membersAsync = ref.watch(coachMembersProvider);

    return Scaffold(
      backgroundColor: Ax.ground,
      // «إضافة لاعب» — was an unlabelled person+ icon in the app bar, and the
      // empty state told the coach to "tap +". A named button where thumbs are.
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Ax.orange,
        foregroundColor: Ax.onOrange,
        elevation: 2,
        isExtended: _fabExtended,
        onPressed: () => _showAddPlayerModal(context),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text(L.t('Add player', 'إضافة لاعب'),
            style: NxType.body.copyWith(fontWeight: NxType.strong, color: Ax.onOrange)),
      ),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        leading: AppBackButton(onPressed: () => context.pop()),
        title: Text(
          'coach_members'.tr(context),
          style: Ax.title,
        ),
        actions: [
          // Invoice history — labelled, not a bare receipt glyph.
          TextButton.icon(
            icon: Icon(Icons.receipt_long, color: Ax.goodText, size: NxIconSize.sm),
            label: Text(L.t('Invoices', 'الفواتير'),
                style: NxType.caption.copyWith(fontWeight: NxType.strong, color: Ax.goodText)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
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
                  Icon(
                    Icons.group_outlined,
                    size: 40.sp,
                    color: const Color(0xFFB9C4D8),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    'coach_no_members_yet'.tr(context),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF5B6B8C),
                    ),
                  ),
                  SizedBox(height: 1.h),
                  Text(
                    L.t('Tap «Add player» below to add your first one.',
                        'اكبس «إضافة لاعب» تحت لتضيف أول لاعب.'),
                    style: Ax.caption,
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
                        color: const Color(0xFF5B6B8C),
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
                              Icon(Icons.search_off_rounded,
                                  size: 34.sp, color: const Color(0xFFB9C4D8)),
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
                                  color: const Color(0xFF5B6B8C),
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
                                    color: Ax.orange,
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
        ? Ax.line
        : owes <= 0
            ? Ax.good
            : paid <= 0
                ? Ax.danger
                : Ax.orange;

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
      decoration: Ax.card,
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
                            style: Ax.heading,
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
                              style: NxType.caption.copyWith(color: Ax.muted),
                            ),
                            SizedBox(height: 0.6.h),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: pct,
                                backgroundColor: Ax.fill,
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
                          fg: Ax.danger,
                          bg: Ax.dangerBg,
                        ),
                      ] else if (!noData)
                        _pill(
                          'coach_fully_paid'.tr(context),
                          fg: Ax.goodText,
                          bg: Ax.goodBg,
                          icon: Icons.check_rounded,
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
      {required Color fg, required Color bg, IconData? icon}) {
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
            Icon(icon, size: 14, color: fg),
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
    PopupMenuItem<String> item(String value, IconData icon, String label) {
      return PopupMenuItem<String>(
        value: value,
        child: Row(
          children: [
            Icon(icon, size: 20, color: Ax.inkSoft),
            SizedBox(width: 3.w),
            Text(label, style: Ax.body),
          ],
        ),
      );
    }

    return PopupMenuButton<String>(
      tooltip: L.t('Actions', 'إجراءات'),
      icon: const Icon(Icons.more_vert_rounded, color: Ax.muted),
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
        item('remind_pay', Icons.payments_outlined,
            'coach_remind_pay'.tr(context)),
        item('alert_expire', Icons.notifications_active_outlined,
            'coach_alert_expire'.tr(context)),
        const PopupMenuDivider(),
        item('edit', Icons.edit_note_rounded, 'coach_edit_player'.tr(context)),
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
            backgroundColor: const Color(0xFF12A150),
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
    showModalBottomSheet(useSafeArea: true, 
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

class AddPlayerForm extends ConsumerStatefulWidget {
  final UserModel? player;

  const AddPlayerForm({super.key, this.player});

  @override
  ConsumerState<AddPlayerForm> createState() => _AddPlayerFormState();
}

class _AddPlayerFormState extends ConsumerState<AddPlayerForm> {
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  // Pre-filled with a UNIQUE, securely-generated password per new player —
  // NOT a shared constant. The old default ('Nexus2026!') meant most coaches
  // never changed it, so a large share of player accounts across every gym
  // shared one password that was also sitting in the source code — anyone who
  // knew a new player's email could log into their account. The coach can
  // still edit this field freely; it's just a safe default instead of a
  // known one.
  final _passwordCtrl = TextEditingController(text: _generateInitialPassword());

  // Cryptographically secure default. Avoids ambiguous characters (0/O, 1/l/I)
  // so it stays easy to read aloud / type when the coach hands it to the player.
  static String _generateInitialPassword() {
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    final rnd = Random.secure();
    return List.generate(10, (_) => chars[rnd.nextInt(chars.length)]).join();
  }
  final _phoneCtrl = TextEditingController();
  final _coachNameCtrl = TextEditingController();
  // Filled from the current coach's own gym in initState (new player) or from
  // the player record (editing) — no hardcoded gym default.
  final _gymCodeCtrl = TextEditingController();
  final _weightCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _bodyFatCtrl = TextEditingController();
  final _muscleMassCtrl = TextEditingController();
  final _durationCtrl = TextEditingController(text: '1');
  final _planCtrl = TextEditingController(text: 'Standard');
  final _totalCtrl = TextEditingController();

  // ── Plan picker ───────────────────────────────────────────────────────────
  Map<String, dynamic>? _selectedPlan;
  bool _useCustomPlan = false;
  bool _planPrefillDone = false;
  DateTime? _endDate;
  final _discountCtrl = TextEditingController(text: '0');
  final _paidCtrl = TextEditingController();
  DateTime? _birthDate;
  DateTime _startDate = DateTime.now();
  String _goal = 'build_muscle';
  String _gender = 'male';
  String _fitnessLevel = 'beginner';
  String _trainingMode = 'gym_only';
  String _paymentMethod = 'cash';
  bool _isLoading = false;
  bool _obscurePassword = true;
  String _errorText = '';
  final bool _syncingPhoneText = false;
  String? _phoneError;

  /// The coach's number entry no longer goes through an SMS code.
  ///
  /// It used to: the coach typed the player's phone, an OTP was sent to that
  /// phone, and the coach had to enter the code before the player could be
  /// saved. That is backwards — the phone belongs to the *player*, who is not
  /// in the room, so the coach was left waiting on someone else's SMS to
  /// finish their own data entry.
  ///
  /// The number is now accepted on format alone here, and checked for being
  /// already taken at save time ([_ensurePhoneCanBeUsed]). The player still
  /// proves ownership of the number themselves, through the 2FA screen, the
  /// first time they sign in — that flow is untouched.
  bool get _phoneAccepted =>
      _phoneCtrl.text.trim().isEmpty || _isValidPhoneFormat(_phoneCtrl.text);

  bool get _isEditing => widget.player != null;
  bool get _canRegister =>
      _firstNameCtrl.text.trim().isNotEmpty &&
      _emailCtrl.text.trim().isNotEmpty &&
      (_isEditing || _passwordCtrl.text.length >= 6) &&
      _phoneAccepted &&
      _birthDate != null;

  @override
  void initState() {
    super.initState();
    final player = widget.player;
    _phoneCtrl.addListener(_resetPhoneVerification);
    if (player == null) {
      // New player: default the gym code to the CURRENT coach's own gym
      // instead of a hardcoded '1001' (which only ever matched a single gym
      // and silently mis-tagged players in every other gym). Falls back to
      // blank if the coach model isn't loaded yet — the coach can still type
      // it, and addPlayer() re-resolves/validates the gym server-side anyway.
      final coach = ref.read(currentUserModelProvider).value;
      _gymCodeCtrl.text = coach?.gymCode ?? coach?.gymId ?? '';
      // The coach adding this player IS the responsible coach, so prefill
      // their own name automatically instead of making them type it.
      _coachNameCtrl.text = [
        coach?.firstName?.trim(),
        coach?.lastName?.trim(),
      ].where((p) => p != null && p.isNotEmpty).join(' ');
      return;
    }

    _firstNameCtrl.text = player.firstName ?? '';
    _lastNameCtrl.text = player.lastName ?? '';
    _emailCtrl.text = player.email;
    _passwordCtrl.clear();
    _phoneCtrl.text = player.phone ?? '';
    _coachNameCtrl.text = player.assignedCoachName ?? '';
    _gymCodeCtrl.text = player.gymCode ?? player.gymId ?? '1001';
    _weightCtrl.text = _numberText(player.weight);
    _heightCtrl.text = _numberText(player.height);
    _bodyFatCtrl.text = _numberText(player.bodyFat);
    _muscleMassCtrl.text = _numberText(player.muscleMass);
    _birthDate = player.dateOfBirth;
    _startDate = player.subscriptionStart ?? DateTime.now();
    _durationCtrl.text = _durationMonths(player).toString();
    _planCtrl.text = player.subscriptionPlan ?? 'Standard';
    _totalCtrl.text = _numberText(player.totalAmount);
    _discountCtrl.text = _numberText(player.discountAmount);
    _paidCtrl.text = _numberText(player.amountPaid);
    // Whatever an older screen saved lands on one of the five goals.
    final g = canonicalBodyGoal(player.goal);
    _goal = g.isEmpty ? 'build_muscle' : g;
    // Case-blind: the player's own sheet saves 'Intermediate' / 'Male', and
    // an exact match fell back to 'beginner' / 'male' — so a coach saving
    // this form for any other reason reset the player's level.
    final gd = canonicalGender(player.gender);
    _gender = gd.isEmpty ? 'male' : gd;
    final lv = canonicalBodyLevel(player.fitnessLevel);
    _fitnessLevel = lv.isEmpty ? 'beginner' : lv;
    _trainingMode = _validValue(player.trainingMode, const {
      'gym_only',
      'home_only',
      'hybrid',
    }, 'gym_only');
    _paymentMethod = _validValue(player.paymentMethod, const {
      'cash',
      'zain_cash',
      'cliq',
      'card',
      'bank_transfer',
    }, 'cash');
  }

  @override
  void dispose() {
    _phoneCtrl.removeListener(_resetPhoneVerification);
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _phoneCtrl.dispose();
    _coachNameCtrl.dispose();
    _gymCodeCtrl.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    _bodyFatCtrl.dispose();
    _muscleMassCtrl.dispose();
    _durationCtrl.dispose();
    _planCtrl.dispose();
    _totalCtrl.dispose();
    _discountCtrl.dispose();
    _paidCtrl.dispose();
    super.dispose();
  }

  /// Clears any stale "number already taken" message as soon as the coach
  /// edits the field, and refreshes the save button's enabled state.
  void _resetPhoneVerification() {
    if (_syncingPhoneText) return;
    if (_phoneError == null) {
      setState(() {}); // _canRegister reads the controller directly.
      return;
    }
    setState(() => _phoneError = null);
  }



  bool _isValidPhoneFormat(String raw) {
    final normalized = normalizePhone(raw);
    return RegExp(r'^\+9627[789]\d{7}$').hasMatch(normalized);
  }

  Future<bool> _ensurePhoneCanBeUsed(String normalized) async {
    final key = phoneKey(normalized);
    final ownPhone = phoneKey(normalizePhone(widget.player?.phone ?? ''));
    // Editing this same player's own number is always fine.
    if (key == ownPhone) return true;
    try {
      final recoveryDoc = await FirebaseFirestore.instance
          .collection('accountRecovery')
          .doc(key)
          .get();
      return !recoveryDoc.exists;
    } on FirebaseException catch (e) {
      // permission-denied ⇒ the number already has a recovery record owned by
      // another gym (the scoped accountRecovery rule blocks reading it), so
      // it's taken — treat as unusable rather than surfacing a raw error.
      if (e.code == 'permission-denied') return false;
      rethrow;
    }
  }

  // ── Plan picker ───────────────────────────────────────────────────────────
  Widget _buildPlanPicker() {
    final gymId = ref.watch(currentUserModelProvider).asData?.value?.gymId ?? '';
    final plansAsync = ref.watch(subscriptionPlansProvider(gymId));
    final plans = plansAsync.asData?.value ?? [];

    // ── Edit mode: pre-select the player's CURRENT plan once plans load ──
    // Without this, _selectedPlan stays null on every edit, _submit() bails
    // out at the "choose a plan" check with a SnackBar hidden behind the
    // bottom sheet — so pressing save silently did nothing and no page ever
    // updated. Matching by name keeps the player's saved amounts untouched;
    // if the saved plan no longer exists we fall back to "custom" with the
    // player's existing end date so the form is always submittable as-is.
    if (_isEditing && !_planPrefillDone && plansAsync.asData != null) {
      _planPrefillDone = true;
      final currentName = widget.player?.subscriptionPlan?.trim() ?? '';
      Map<String, dynamic>? match;
      if (currentName.isNotEmpty) {
        for (final plan in plans) {
          if ((plan['name'] as String? ?? '').trim() == currentName) {
            match = plan;
            break;
          }
        }
      }
      final matched = match;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          if (matched != null) {
            _selectedPlan = matched;
            _useCustomPlan = false;
          } else {
            _selectedPlan = null;
            _useCustomPlan = true;
          }
          _endDate = widget.player?.subscriptionEnd ??
              _startDate.add(
                Duration(days: (matched?['durationDays'] as int?) ?? 30),
              );
        });
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 2.w,
          runSpacing: 1.h,
          children: [
            ...plans.map((plan) {
              final isSelected = !_useCustomPlan &&
                  _selectedPlan != null &&
                  _selectedPlan!['id'] == plan['id'];
              final name  = plan['name'] as String? ?? '';
              final days  = plan['durationDays'] as int? ?? 30;
              final price = (plan['price'] as num?)?.toDouble() ?? 0.0;
              return GestureDetector(
                onTap: () => setState(() {
                  _selectedPlan  = plan;
                  _useCustomPlan = false;
                  _planCtrl.text = name;
                  _durationCtrl.text = (days / 30).round().clamp(1, 999).toString();
                  _totalCtrl.text = price.toStringAsFixed(0);
                  _endDate = _startDate.add(Duration(days: days));
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFF1F5AE6)
                        : Colors.grey.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF1F5AE6)
                          : Colors.grey.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(name,
                          style: TextStyle(
                              color: isSelected ? Colors.white : const Color(0xFF0B1B3F),
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w700)),
                      Text(
                        '$days يوم · ${price.toStringAsFixed(0)} JD',
                        style: TextStyle(
                            color: isSelected ? Colors.white70 : Colors.grey,
                            fontSize: 12.sp),
                      ),
                    ],
                  ),
                ),
              );
            }),
            // Custom option
            GestureDetector(
              onTap: () => setState(() {
                _useCustomPlan = true;
                _selectedPlan  = null;
                _planCtrl.text = '';
                _durationCtrl.text = '1';
                _totalCtrl.text = '';
                _endDate = null;
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                decoration: BoxDecoration(
                  color: _useCustomPlan
                      ? const Color(0xFF0B1B3F)
                      : Colors.grey.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _useCustomPlan
                        ? const Color(0xFF0B1B3F)
                        : Colors.grey.withValues(alpha: 0.2),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.edit_rounded,
                        color: _useCustomPlan ? Colors.white : Colors.grey,
                        size: 15.sp),
                    SizedBox(width: 1.w),
                    Text('custom_label'.tr(context),
                        style: TextStyle(
                            color: _useCustomPlan ? Colors.white : Colors.grey,
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ],
        ),

        if (plansAsync.isLoading) ...[
          SizedBox(height: 1.h),
          const Center(child: SizedBox(width: 16, height: 16,
              child: CircularProgressIndicator(strokeWidth: 2))),
        ],

        // Custom plan name field
        if (_useCustomPlan) ...[
          SizedBox(height: 1.2.h),
          TextField(
            controller: _planCtrl,
            decoration: _inputDec('coach_subscription_plan'.tr(context)),
          ),
        ],

        // ── End date display ────────────────────────────────────────────
        SizedBox(height: 1.2.h),
        if (_selectedPlan != null && !_useCustomPlan && _endDate != null) ...[
          Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
            decoration: BoxDecoration(
              color: Colors.green.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.event_available_rounded,
                    color: Colors.green, size: 22),
                SizedBox(width: 2.w),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('subscription_end_date'.tr(context),
                        style: TextStyle(fontSize: 13.sp, color: Colors.grey)),
                    Text(
                      DateFormat('dd MMM yyyy').format(_endDate!),
                      style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.green.shade700),
                    ),
                  ],
                ),
                const Spacer(),
                Text('automatic_label'.tr(context),
                    style: TextStyle(fontSize: 13.sp, color: Colors.grey)),
              ],
            ),
          ),
        ] else if (_useCustomPlan) ...[
          GestureDetector(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _endDate ?? _startDate.add(const Duration(days: 30)),
                firstDate: _startDate,
                lastDate: DateTime(2100),
              );
              if (picked != null) setState(() => _endDate = picked);
            },
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: _endDate != null
                    ? const Color(0xFF1F5AE6).withValues(alpha: 0.07)
                    : Colors.grey.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(2.5.w),
                border: Border.all(
                  color: _endDate != null
                      ? const Color(0xFF1F5AE6).withValues(alpha: 0.4)
                      : Colors.grey.withValues(alpha: 0.2),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.calendar_month_rounded,
                      color: _endDate != null ? const Color(0xFF1F5AE6) : Colors.grey,
                      size: 22),
                  SizedBox(width: 2.w),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('subscription_end_date_required'.tr(context),
                          style: TextStyle(fontSize: 13.sp, color: Colors.grey)),
                      Text(
                        _endDate != null
                            ? DateFormat('dd MMM yyyy').format(_endDate!)
                            : 'choose_subscription_end_date'.tr(context),
                        style: TextStyle(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w700,
                            color: _endDate != null
                                ? const Color(0xFF1F5AE6)
                                : Colors.grey),
                      ),
                    ],
                  ),
                  const Spacer(),
                  const Icon(Icons.arrow_forward_ios_rounded,
                      color: Colors.grey, size: 12),
                ],
              ),
            ),
          ),
        ],

        // Plan summary card
        if (_selectedPlan != null && !_useCustomPlan) ...[
          SizedBox(height: 1.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
            decoration: BoxDecoration(
              color: const Color(0xFF1F5AE6).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(color: const Color(0xFF1F5AE6).withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                const Icon(Icons.card_membership_rounded,
                    color: Color(0xFF1F5AE6), size: 22),
                SizedBox(width: 2.w),
                Expanded(
                  child: Text(
                    '${_selectedPlan!['name']} · '
                    '${_selectedPlan!['durationDays']} ${'day_unit'.tr(context)} · '
                    '${(_selectedPlan!['price'] as num?)?.toStringAsFixed(0) ?? '0'} JD',
                    style: TextStyle(
                        color: const Color(0xFF1F5AE6),
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600),
                  ),
                ),
                Text('auto_fill_checked'.tr(context),
                    style: TextStyle(color: Colors.green, fontSize: 13.sp)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  void _submit(BuildContext context) async {
    final weight = double.tryParse(_weightCtrl.text.trim());
    final height = double.tryParse(_heightCtrl.text.trim());
    final bodyFat = double.tryParse(_bodyFatCtrl.text.trim());
    final muscleMass = double.tryParse(_muscleMassCtrl.text.trim());
    final durationMonths = int.tryParse(_durationCtrl.text.trim());
    final totalAmount = double.tryParse(_totalCtrl.text.trim()) ?? 0.0;
    final discountAmount = double.tryParse(_discountCtrl.text.trim()) ?? 0.0;
    final amountPaid = double.tryParse(_paidCtrl.text.trim()) ?? 0.0;

    // Inline errors — a SnackBar renders BEHIND the modal bottom sheet, so
    // these validation failures used to be completely invisible: pressing
    // save just did nothing.
    if (_selectedPlan == null && !_useCustomPlan) {
      setState(() => _errorText = 'choose_plan_or_custom'.tr(context));
      return;
    }

    if (_useCustomPlan && _endDate == null) {
      setState(() => _errorText = 'choose_subscription_end_date'.tr(context));
      return;
    }

    if (_firstNameCtrl.text.trim().isEmpty ||
        _emailCtrl.text.trim().isEmpty ||
        (!_isEditing && _passwordCtrl.text.length < 6) ||
        !_phoneAccepted ||
        _birthDate == null ||
        weight == null ||
        weight <= 0 ||
        height == null ||
        height <= 0 ||
        bodyFat == null ||
        bodyFat <= 0 ||
        muscleMass == null ||
        muscleMass <= 0 ||
        durationMonths == null ||
        durationMonths <= 0) {
      setState(() => _errorText = 'coach_please_fill_required'.tr(context));
      return;
    }

    // The number is no longer proved by SMS, but it still has to be free.
    // This check used to run as part of sending the OTP; without it two
    // players could end up sharing a number, which breaks account recovery
    // (accountRecovery is keyed by phone) for both of them.
    final normalizedPhone = normalizePhone(_phoneCtrl.text);
    if (_phoneCtrl.text.trim().isNotEmpty) {
      final free = await _ensurePhoneCanBeUsed(normalizedPhone);
      if (!mounted) return;
      if (!free) {
        setState(() {
          _phoneError = 'phone_already_registered'.tr(context);
          _errorText = 'phone_already_registered'.tr(context);
        });
        return;
      }
    }

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() { _isLoading = true; _errorText = ''; });
    try {
      final successMessage = _isEditing
          ? 'coach_player_updated'.tr(context)
          : '${'coach_player_registered_login'.tr(context)} ${_emailCtrl.text.trim()} / ${_passwordCtrl.text}';
      final input = AddPlayerInput(
        firstName: _firstNameCtrl.text.trim(),
        lastName: _lastNameCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        password: _isEditing ? 'unchanged-password' : _passwordCtrl.text,
        phone: normalizedPhone,
        dateOfBirth: _birthDate!,
        assignedCoachName: _coachNameCtrl.text.trim(),
        weight: weight,
        height: height,
        bodyFat: bodyFat,
        muscleMass: muscleMass,
        goal: _goal,
        gender: _gender,
        fitnessLevel: _fitnessLevel,
        trainingMode: _trainingMode,
        subscriptionPlan: _planCtrl.text.trim().isEmpty
            ? 'Standard'
            : _planCtrl.text.trim(),
        subscriptionStart: _startDate,
        durationMonths: durationMonths ?? 1,
        subscriptionEnd: _endDate,
        totalAmount: totalAmount,
        discountAmount: discountAmount,
        amountPaid: amountPaid,
        paymentMethod: _paymentMethod,
        gymCode: _gymCodeCtrl.text.trim(),
      );
      if (_isEditing) {
        await ref
            .read(coachRepositoryProvider)
            .updatePlayer(playerUid: widget.player!.uid, input: input);
      } else {
        // ── Commission payment required before adding player ──────────────
        if (!mounted) return;
        final gymId = ref.read(currentUserModelProvider).asData?.value?.gymId ?? '';
        final paid = await showCommissionPaymentDialog(
          context: context,
          monthlyPrice: durationMonths > 0
              ? (totalAmount - discountAmount) / durationMonths
              : totalAmount - discountAmount,
          months: durationMonths,
          gymId: gymId,
          playerName: '${input.firstName} ${input.lastName}',
          operationType: 'add_player',
        );
        if (!paid) {
          if (mounted) setState(() => _isLoading = false);
          return;
        }
        // ─────────────────────────────────────────────────────────────────
        await ref.read(coachRepositoryProvider).addPlayer(input);
      }
      if (mounted) {
        // Visible success confirmation (✓) shown ON TOP of the sheet before
        // it closes, so the coach always gets clear feedback that the save
        // actually went through.
        await _showSaveSuccessCheck();
        navigator.pop();
        messenger.showSnackBar(
          SnackBar(
            content: Text(successMessage),
            backgroundColor: const Color(0xFF12A150),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = '$e'.replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Brief animated ✓ overlay confirming the save succeeded.
  Future<void> _showSaveSuccessCheck() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black26,
      builder: (ctx) {
        Future.delayed(const Duration(milliseconds: 900), () {
          if (ctx.mounted && Navigator.of(ctx).canPop()) {
            Navigator.of(ctx).pop();
          }
        });
        return Center(
          child: Material(
            color: Colors.transparent,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.6, end: 1.0),
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutBack,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 24,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF12A150),
                  size: 64,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final lightTextTheme = ThemeData.light().textTheme.apply(
      bodyColor: const Color(0xFF0B1B3F),
      displayColor: const Color(0xFF0B1B3F),
    );
    return Theme(
      data: Theme.of(context).copyWith(
        brightness: Brightness.light,
        textTheme: lightTextTheme,
        inputDecorationTheme: const InputDecorationTheme(),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(5.w, 1.5.h, 5.w, 2.h),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFEEF2F8),
                      fixedSize: Size(10.w, 10.w),
                    ),
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: Color(0xFF0B1B3F),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      _isEditing
                          ? 'coach_edit_player'.tr(context)
                          : 'coach_register_new_player'.tr(context),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFF0B1B3F),
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  SizedBox(width: 10.w, height: 10.w),
                ],
              ),
              SizedBox(height: 2.h),
              _section('coach_account'.tr(context)),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _firstNameCtrl,
                      decoration: _inputDec('coach_first_name_req'.tr(context)),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: TextField(
                      controller: _lastNameCtrl,
                      decoration: _inputDec('coach_last_name'.tr(context)),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.2.h),
              TextField(
                controller: _emailCtrl,
                decoration: _inputDec(
                  _isEditing
                      ? 'coach_login_email_no_change'.tr(context)
                      : 'coach_email_req'.tr(context),
                ),
                enabled: !_isEditing,
                keyboardType: TextInputType.emailAddress,
              ),
              SizedBox(height: 1.2.h),
              if (!_isEditing) ...[
                TextField(
                  controller: _passwordCtrl,
                  // Masked by default so the auto-generated password isn't
                  // shoulder-surfable on screen; the coach can reveal it with
                  // the eye toggle when they need to read it to the player.
                  obscureText: _obscurePassword,
                  decoration:
                      _inputDec('coach_login_password_req'.tr(context)).copyWith(
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_off_rounded
                            : Icons.visibility_rounded,
                        color: const Color(0xFF5B6B8C),
                      ),
                      onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                ),
                SizedBox(height: 1.2.h),
              ],
              TextField(
                controller: _phoneCtrl,
                style: _fieldStyle(),
                decoration: _inputDec('coach_phone_req'.tr(context)).copyWith(
                  suffixIcon: _phoneCtrl.text.trim().isNotEmpty &&
                          _isValidPhoneFormat(_phoneCtrl.text)
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: Color(0xFF12A150),
                        )
                      : null,
                  errorText: _phoneError,
                ),
                keyboardType: TextInputType.phone,
              ),
              SizedBox(height: 1.h),
              SizedBox(height: 1.2.h),
              _dateTile(
                label: 'coach_birth_date_req'.tr(context),
                value: _birthDate,
                onPick: (date) => setState(() => _birthDate = date),
              ),
              SizedBox(height: 2.h),
              _section('coach_responsible_coach'.tr(context)),
              Row(
                children: [
                  Expanded(
                    // Auto-filled with the logged-in coach's own name — the
                    // coach is the responsible coach, so this is read-only
                    // rather than a free-text field they have to type.
                    child: TextField(
                      controller: _coachNameCtrl,
                      readOnly: true,
                      decoration: _inputDec(
                        'coach_coach_name_resp_person'.tr(context),
                      ).copyWith(
                        suffixIcon: const Icon(
                          Icons.person_rounded,
                          color: Color(0xFF5B6B8C),
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: TextField(
                      controller: _gymCodeCtrl,
                      decoration: _inputDec('coach_gym_code_req'.tr(context)),
                      keyboardType: TextInputType.text,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 2.h),
              _section('coach_body_metrics'.tr(context)),
              Row(
                children: [
                  Expanded(
                    child: _numberField(
                      _weightCtrl,
                      'coach_weight_kg_req'.tr(context),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _numberField(
                      _heightCtrl,
                      'coach_height_cm_req'.tr(context),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.2.h),
              Row(
                children: [
                  Expanded(
                    child: _numberField(
                      _bodyFatCtrl,
                      'coach_body_fat_req'.tr(context),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _numberField(
                      _muscleMassCtrl,
                      'coach_muscle_kg_req'.tr(context),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 2.h),
              _section('coach_goal_training'.tr(context)),
              Row(
                children: [
                  Expanded(
                    child: _dropdown(
                      'coach_goal'.tr(context),
                      _goal,
                      // The five goals — the same list the player and the
                      // admin choose from (body_data.dart).
                      {for (final g in kBodyGoals) g: bodyGoalLabel(g)},
                      (value) => setState(() => _goal = value),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _dropdown(
                      'coach_gender'.tr(context),
                      _gender,
                      {
                        'male': 'coach_male'.tr(context),
                        'female': 'coach_female'.tr(context),
                      },
                      (value) => setState(() => _gender = value),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.2.h),
              Row(
                children: [
                  Expanded(
                    child: _dropdown(
                      'coach_level'.tr(context),
                      _fitnessLevel,
                      {
                        'beginner': 'coach_beginner'.tr(context),
                        'intermediate': 'coach_intermediate'.tr(context),
                        'advanced': 'coach_advanced'.tr(context),
                      },
                      (value) => setState(() => _fitnessLevel = value),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _dropdown(
                      'coach_training_mode'.tr(context),
                      _trainingMode,
                      {
                        'gym_only': 'coach_gym_only'.tr(context),
                        'home_only': 'coach_home_only'.tr(context),
                        'hybrid': 'coach_hybrid'.tr(context),
                      },
                      (value) => setState(() => _trainingMode = value),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 2.h),
              _section('coach_subscription_payment'.tr(context)),
              _buildPlanPicker(),
              SizedBox(height: 1.2.h),
              _dateTile(
                label: 'coach_start_date'.tr(context),
                value: _startDate,
                onPick: (date) {
                  setState(() => _startDate = date);
                  // Recalc end date if a plan is selected
                  if (_selectedPlan != null && !_useCustomPlan) {
                    final days = _selectedPlan!['durationDays'] as int? ?? 30;
                    setState(() => _endDate = date.add(Duration(days: days)));
                  }
                },
              ),
              SizedBox(height: 1.2.h),
              Row(
                children: [
                  Expanded(
                    child: _numberField(
                      _durationCtrl,
                      'coach_duration_months_req'.tr(context),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _numberField(
                      _totalCtrl,
                      'coach_total_amount'.tr(context),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.2.h),
              Row(
                children: [
                  Expanded(
                    child: _numberField(
                      _discountCtrl,
                      'coach_discount'.tr(context),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _numberField(
                      _paidCtrl,
                      'coach_paid_now'.tr(context),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.2.h),
              _dropdown(
                'coach_payment_method'.tr(context),
                _paymentMethod,
                {
                  'cash': 'coach_cash'.tr(context),
                  'zain_cash': 'coach_zain_cash'.tr(context),
                  'cliq': 'coach_cliq'.tr(context),
                  'card': 'coach_card'.tr(context),
                  'bank_transfer': 'coach_bank_transfer'.tr(context),
                },
                (value) => setState(() => _paymentMethod = value),
              ),
              SizedBox(height: 3.h),
              // Inline error message (shows inside the sheet, not behind it)
              if (_errorText.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(
                      horizontal: 4.w, vertical: 1.2.h),
                  margin: EdgeInsets.only(bottom: 1.5.h),
                  decoration: BoxDecoration(
                    color: const Color(0xFFB42318).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(3.w),
                    border: Border.all(
                        color: const Color(0xFFB42318).withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline_rounded,
                          color: Color(0xFFB42318), size: 18),
                      SizedBox(width: 2.w),
                      Expanded(
                        child: Text(
                          _errorText,
                          style: TextStyle(
                              color: const Color(0xFFB42318),
                              fontSize: 11.sp,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isLoading || !_canRegister
                      ? null
                      : () => _submit(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Ax.orange,
                    disabledBackgroundColor: Ax.fill,
                    elevation: 0,
                    padding: EdgeInsets.symmetric(vertical: 2.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: NxRadius.mdAll,
                    ),
                  ),
                  child: _isLoading
                      ? SizedBox(
                          width: 4.w,
                          height: 4.w,
                          child: const CircularProgressIndicator(
                            color: Ax.ink,
                            strokeWidth: 2,
                          ),
                        )
                      : Text(
                          _isEditing
                              ? 'coach_save_player'.tr(context)
                              : 'coach_register_player'.tr(context),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w800,
                            color: Ax.onOrange,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(String title) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 11.sp,
          fontWeight: FontWeight.w900,
          color: const Color(0xFF5B6B8C),
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _numberField(TextEditingController controller, String hint) {
    return TextField(
      controller: controller,
      decoration: _inputDec(hint),
      style: _fieldStyle(),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
    );
  }

  Widget _dropdown(
    String label,
    String value,
    Map<String, String> options,
    ValueChanged<String> onChanged,
  ) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: _inputDec(label),
      style: _fieldStyle(),
      dropdownColor: Colors.white,
      items: options.entries
          .map(
            (entry) => DropdownMenuItem(
              value: entry.key,
              child: Text(
                entry.value,
                style: _fieldStyle(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      selectedItemBuilder: (context) => options.values
          .map(
            (label) => Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                label,
                style: _fieldStyle(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: (value) {
        if (value != null) onChanged(value);
      },
    );
  }

  Widget _dateTile({
    required String label,
    required DateTime? value,
    required ValueChanged<DateTime> onPick,
  }) {
    return InkWell(
      onTap: () async {
        final selected = await showDatePicker(
          context: context,
          initialDate: value ?? DateTime.now(),
          firstDate: DateTime(1940),
          lastDate: DateTime(DateTime.now().year + 10),
        );
        if (selected != null) onPick(selected);
      },
      child: InputDecorator(
        decoration: _inputDec(label),
        child: Text(
          value == null ? 'coach_select_date'.tr(context) : _dateText(value),
          style: TextStyle(fontSize: 14.sp, color: const Color(0xFF0B1B3F)),
        ),
      ),
    );
  }

  String _dateText(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  String _numberText(num? value) {
    if (value == null) return '';
    if (value == 0) return '';
    if (value % 1 == 0) return value.toInt().toString();
    return value.toString();
  }

  int _durationMonths(UserModel player) {
    final start = player.subscriptionStart;
    final end = player.subscriptionEnd;
    if (start == null || end == null || !end.isAfter(start)) return 1;
    final months = (end.year - start.year) * 12 + end.month - start.month;
    return months <= 0 ? 1 : months;
  }

  String _validValue(String? value, Set<String> values, String fallback) {
    if (value != null && values.contains(value)) return value;
    return fallback;
  }

  TextStyle _fieldStyle() {
    return TextStyle(
      color: const Color(0xFF0B1B3F),
      fontSize: 14.sp,
      fontWeight: FontWeight.w700,
    );
  }

  InputDecoration _inputDec(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: const Color(0xFF5B6B8C),
        fontSize: 14.sp,
        fontWeight: FontWeight.w600,
      ),
      filled: true,
      fillColor: Colors.white,
      contentPadding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.w),
        borderSide: const BorderSide(color: Color(0xFFB9C4D8)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.w),
        borderSide: const BorderSide(color: Color(0xFFB9C4D8)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.w),
        borderSide: const BorderSide(color: Color(0xFF1F5AE6), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3.w),
        borderSide: const BorderSide(color: Color(0xFFB42318)),
      ),
    );
  }
}

enum _MemberFilter { all, owes, expiring, expired }

enum _StatusKind { active, expiring, expired }

/// Where a member's subscription stands, and the colours that say so.
class _MemberStatus {
  const _MemberStatus(this.kind, this.daysLeft);

  factory _MemberStatus.of(UserModel m) {
    final now = DateTime.now();
    final daysLeft = (m.subscriptionEnd ?? now).difference(now).inDays;
    if (daysLeft < 0) return _MemberStatus(_StatusKind.expired, daysLeft);
    if (daysLeft <= 3) return _MemberStatus(_StatusKind.expiring, daysLeft);
    return _MemberStatus(_StatusKind.active, daysLeft);
  }

  final _StatusKind kind;
  final int daysLeft;

  Color get color => switch (kind) {
        _StatusKind.active => Ax.good,
        _StatusKind.expiring => Ax.orange,
        _StatusKind.expired => Ax.danger,
      };

  Color get textColor => switch (kind) {
        _StatusKind.active => Ax.goodText,
        _StatusKind.expiring => Ax.orangeText,
        _StatusKind.expired => Ax.danger,
      };
}
