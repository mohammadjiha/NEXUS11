import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../profile/data/body_data.dart';
import '../../../profile/presentation/widgets/body_data_status.dart';
import '../../../user/models/user_model.dart';
import '../../data/coach_repository.dart';

/// «لاعبيني» — the coach's players, in the player's clean-athletic look.
///
/// UX changes, and why:
///   • The three count tiles (players / active / attention) and the four
///     filter chips were two rows saying the same thing — and only one of
///     them could be pressed. The counts now sit INSIDE the filter chips:
///     «بحاجة انتباه · 3» is both the number and the way to see those three.
///   • Search lives in the header, always in reach above the list.
///   • «إدارة اللاعبين» was a grey icon with no label at the top and a second
///     button at the very bottom. It is one labelled button in the header.
///   • Every row ends in a chevron and opens the player — the whole row is
///     the target.
///
/// Same data, same filters (all / active / attention / expired), same search
/// (name, email, phone), same five-at-a-time paging, same destinations.
class CoachPlayersView extends ConsumerStatefulWidget {
  const CoachPlayersView({super.key});

  @override
  ConsumerState<CoachPlayersView> createState() => _CoachPlayersViewState();
}

class _CoachPlayersViewState extends ConsumerState<CoachPlayersView> {
  String _searchQuery = '';

  /// How many rows are rendered — a page size, not a builder: the rows are
  /// one section of a scrolling page (see git history for the 239-player
  /// reasoning).
  static const _pageSize = 5;
  int _shown = _pageSize;
  String _selectedFilter = 'coach_all';

  @override
  Widget build(BuildContext context) {
    final playersAsync = ref.watch(coachMembersProvider);
    final players = playersAsync.asData?.value ?? const <UserModel>[];

    return ColoredBox(
      color: Hp.ground,
      child: Column(
        children: [
          _header(context, players.length),
          Expanded(
            child: playersAsync.when(
              loading: () => const SkeletonListPage(count: 5),
              error: (error, _) => Center(
                child: Padding(
                  padding: EdgeInsets.all(NxSpace.lg),
                  child: Text(
                    'error_prefix'.tr(context) + error.toString(),
                    textAlign: TextAlign.center,
                    style: Hp.caption.copyWith(color: Hp.danger),
                  ),
                ),
              ),
              data: (players) => _body(context, players),
            ),
          ),
        ],
      ),
    );
  }

  // ── Header: title, count, manage, search ──────────────────────────────────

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
          MediaQuery.paddingOf(context).top + NxSpace.sm,
          NxSpace.gutter,
          NxSpace.md,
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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(L.t('My players', 'لاعبيني'), style: NxType.display.copyWith(color: Hp.ink)),
                      Text(
                        L.t('$count players · tap one to open', '$count لاعب · اكبس على أي واحد لتفتحه'),
                        style: Hp.caption,
                      ),
                    ],
                  ),
                ),
                Pressable(
                  onTap: () => context.push('/members_management'),
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: NxSpace.sm, vertical: NxSpace.xs),
                    decoration: BoxDecoration(color: Hp.fill, borderRadius: NxRadius.pillAll),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      AppGlyph(PhosphorIconsDuotone.userGear, size: NxIconSize.sm, color: Hp.ink),
                      SizedBox(width: NxSpace.xxs),
                      Text(L.t('Manage', 'إدارة'),
                          style: NxType.caption.copyWith(fontWeight: NxType.strong, color: Hp.ink)),
                    ]),
                  ),
                ),
              ],
            ),
            SizedBox(height: NxSpace.sm),
            TextField(
              style: Hp.body,
              onChanged: (val) => setState(() {
                _searchQuery = val;
                // Back to the first page for a new search.
                _shown = _pageSize;
              }),
              decoration: InputDecoration(
                hintText: 'coach_search_players'.tr(context),
                hintStyle: Hp.body.copyWith(color: Hp.muted),
                prefixIcon: AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Hp.muted, size: NxIconSize.sm),
                filled: true,
                fillColor: Hp.fill,
                contentPadding: EdgeInsets.symmetric(vertical: NxSpace.sm),
                border: OutlineInputBorder(borderRadius: NxRadius.mdAll, borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(
                  borderRadius: NxRadius.mdAll,
                  borderSide: const BorderSide(color: Hp.orange, width: 1.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Body ──────────────────────────────────────────────────────────────────

  Widget _body(BuildContext context, List<UserModel> players) {
    if (players.isEmpty && _searchQuery.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(NxSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 20.w,
                height: 20.w,
                decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
                child: AppGlyph(PhosphorIconsDuotone.usersThree, size: NxIconSize.lg, color: Hp.muted),
              ),
              SizedBox(height: NxSpace.md),
              Text('coach_no_players_linked_yet'.tr(context), style: Hp.heading, textAlign: TextAlign.center),
              SizedBox(height: NxSpace.xxs),
              Text('coach_players_appear_here'.tr(context), textAlign: TextAlign.center, style: Hp.caption),
              SizedBox(height: NxSpace.lg),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Hp.orange,
                  foregroundColor: Hp.onOrange,
                  shape: RoundedRectangleBorder(borderRadius: NxRadius.mdAll),
                  padding: EdgeInsets.symmetric(horizontal: NxSpace.lg, vertical: NxSpace.sm),
                ),
                onPressed: () => context.push('/members_management'),
                icon: const AppGlyph(PhosphorIconsDuotone.userGear),
                label: Text('coach_manage_player_access'.tr(context),
                    style: NxType.body.copyWith(fontWeight: NxType.strong)),
              ),
            ],
          ),
        ),
      );
    }

    final counts = {
      'coach_all': players.length,
      'coach_active': players.where((p) => !_isExpired(p)).length,
      'coach_attention': players.where(_needsAttention).length,
      'coach_inactive': players.where(_isExpired).length,
    };

    // Same search, same filters.
    var filtered = players.where((p) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return _displayName(p).toLowerCase().contains(q) ||
          p.email.toLowerCase().contains(q) ||
          (p.phone?.toLowerCase() ?? '').contains(q);
    }).toList();
    if (_selectedFilter != 'coach_all') {
      filtered = filtered.where((p) {
        if (_selectedFilter == 'coach_attention') return _needsAttention(p);
        if (_selectedFilter == 'coach_inactive') return _isExpired(p);
        if (_selectedFilter == 'coach_active') return !_isExpired(p);
        return true;
      }).toList();
    }

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(0, NxSpace.md, 0, 14.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Filters, each with its count.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: NxSpace.gutter),
            child: Row(
              children: [
                for (final k in const ['coach_all', 'coach_attention', 'coach_active', 'coach_inactive'])
                  _filterChip(context, k, counts[k] ?? 0),
              ],
            ),
          ),
          SizedBox(height: NxSpace.md),

          Padding(
            padding: EdgeInsets.symmetric(horizontal: NxSpace.gutter),
            child: filtered.isEmpty
                ? Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(NxSpace.lg),
                    decoration: Hp.card,
                    child: Text('coach_no_players_match'.tr(context),
                        textAlign: TextAlign.center, style: Hp.caption),
                  )
                : Column(
                    children: [
                      Container(
                        decoration: Hp.card,
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (var i = 0; i < filtered.length && i < _shown; i++) ...[
                              if (i > 0) Divider(height: 1, thickness: 1, color: Hp.line, indent: 19.w),
                              _row(context, filtered[i]),
                            ],
                          ],
                        ),
                      ),
                      if (filtered.length > _shown) _showMoreRow(filtered.length - _shown),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(BuildContext context, String key, int count) {
    final selected = _selectedFilter == key;
    final warn = key == 'coach_attention' && count > 0;
    return Padding(
      padding: EdgeInsetsDirectional.only(end: NxSpace.xs),
      child: Pressable(
        onTap: () => setState(() {
          _selectedFilter = key;
          _shown = _pageSize;
        }),
        child: AnimatedContainer(
          duration: NxMotion.fast,
          padding: EdgeInsets.symmetric(horizontal: NxSpace.sm, vertical: NxSpace.xs),
          decoration: BoxDecoration(
            color: selected ? Hp.ink : Colors.white,
            borderRadius: NxRadius.pillAll,
            border: Border.all(color: selected ? Hp.ink : Hp.line),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(key.tr(context),
                style: NxType.caption.copyWith(
                  fontWeight: NxType.emphasis,
                  color: selected ? Colors.white : Hp.inkSoft,
                )),
            SizedBox(width: NxSpace.xxs * 1.5),
            Container(
              padding: EdgeInsets.symmetric(horizontal: NxSpace.xxs * 1.5, vertical: 1),
              decoration: BoxDecoration(
                color: selected
                    ? Colors.white.withValues(alpha: 0.18)
                    : (warn ? Hp.orangeBg : Hp.fill),
                borderRadius: NxRadius.pillAll,
              ),
              child: Text('$count',
                  style: NxType.caption.copyWith(
                    fontWeight: NxType.strong,
                    color: selected ? Colors.white : (warn ? Hp.orangeText : Hp.muted),
                  )),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _showMoreRow(int remaining) {
    final step = remaining < _pageSize ? remaining : _pageSize;
    return Padding(
      padding: EdgeInsets.only(top: NxSpace.sm),
      child: Pressable(
        onTap: () => setState(() => _shown += _pageSize),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(vertical: NxSpace.sm),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Colors.white, borderRadius: NxRadius.mdAll, border: Border.all(color: Hp.line)),
          child: Text(
            L.isAr ? 'عرض $step أكثر · باقي $remaining' : 'Show $step more · $remaining left',
            style: NxType.body.copyWith(fontWeight: NxType.emphasis, color: Hp.blueText),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, UserModel player) {
    final status = _status(player);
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
                  width: 12.w,
                  height: 12.w,
                  child: UserAvatar(
                    size: 12.w,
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
                    Text(_displayName(player), maxLines: 1, overflow: TextOverflow.ellipsis, style: Hp.heading),
                    SizedBox(height: NxSpace.xxs * 0.5),
                    Text(_meta(player, context), maxLines: 1, overflow: TextOverflow.ellipsis, style: Hp.caption),
                    // «بيانات ناقصة» / «ما أكّد من 45 يوم» — nothing when fine.
                    if (bodyDataStateOfModel(player) != BodyDataState.ok) ...[
                      SizedBox(height: NxSpace.xxs * 0.6),
                      BodyDataStatusPill(player: player),
                    ],
                  ],
                ),
              ),
              SizedBox(width: NxSpace.xs),
              Container(
                padding: EdgeInsets.symmetric(horizontal: NxSpace.xs, vertical: NxSpace.xxs * 0.6),
                decoration: BoxDecoration(color: status.bg, borderRadius: NxRadius.pillAll),
                child: Text(status.label,
                    style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: status.color)),
              ),
              SizedBox(width: NxSpace.xxs),
              AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, size: NxIconSize.xs * 0.8, color: Hp.faint),
            ],
          ),
        ),
      ),
    );
  }

  // ── Unchanged helpers ─────────────────────────────────────────────────────

  String _displayName(UserModel player) {
    final name = [
      player.firstName,
      player.lastName,
    ].where((part) => part != null && part.trim().isNotEmpty).join(' ');
    return name.trim().isEmpty ? player.email : name.trim();
  }

  String _initials(UserModel player) {
    final first = (player.firstName ?? player.email).trim();
    final last = (player.lastName ?? '').trim();
    final raw = '${first.isNotEmpty ? first[0] : 'P'}${last.isNotEmpty ? last[0] : ''}';
    return raw.toUpperCase();
  }

  String _meta(UserModel player, BuildContext context) {
    final goal = bodyGoalLabel(player.goal);
    final weight = player.weight == null ? '-' : '${player.weight!.toStringAsFixed(0)} ${L.t('kg', 'كغ')}';
    final height = player.height == null ? '-' : '${player.height!.toStringAsFixed(0)} ${L.t('cm', 'سم')}';
    final coach = player.assignedCoachName?.trim().isEmpty == false
        ? player.assignedCoachName!.trim()
        : 'coach'.tr(context);
    return '$goal · $weight · $height · $coach';
  }

  bool _isExpired(UserModel player) {
    final end = player.subscriptionEnd;
    return end != null && end.isBefore(DateTime.now());
  }

  bool _needsAttention(UserModel player) {
    final remaining = player.amountRemaining ?? 0;
    final end = player.subscriptionEnd;
    final expiring = end != null && end.difference(DateTime.now()).inDays <= 7;
    return remaining > 0 || expiring;
  }

  _PlayerStatus _status(UserModel player) {
    final remaining = player.amountRemaining ?? 0;
    final end = player.subscriptionEnd;
    if (remaining > 0) {
      return _PlayerStatus('coach_payment'.tr(context), Hp.danger, Hp.dangerBg);
    }
    if (end != null && end.isBefore(DateTime.now())) {
      return _PlayerStatus('coach_expired'.tr(context), Hp.danger, Hp.dangerBg);
    }
    if (end != null && end.difference(DateTime.now()).inDays <= 7) {
      return _PlayerStatus('coach_expiring'.tr(context), Hp.warn, Hp.warnBg);
    }
    return _PlayerStatus('coach_active'.tr(context), Hp.goodText, Hp.goodBg);
  }
}

class _PlayerStatus {
  final String label;
  final Color color;
  final Color bg;

  const _PlayerStatus(this.label, this.color, this.bg);
}
