import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/home_palette.dart';
import '../admin/data/admin_repository.dart';
import '../admin/presentation/screens/admin_dashboard_screen.dart'
    show adminBottomNavProvider;
import '../admin/presentation/views/admin_players_view.dart'
    show adminPlayerDetailSheet, addPlayerSheetForGym;
import '../user/models/user_model.dart';
import 'desktop_panel.dart';
import 'desktop_widgets.dart';

/// The status filter of the players table. A provider, not page state, so a
/// stat tile on the overview («Expired: 12») can open the table already
/// filtered to those players.
class DesktopPlayersFilter extends Notifier<PlayerStatus?> {
  @override
  PlayerStatus? build() => null;

  void set(PlayerStatus? status) => state = status;
}

final desktopPlayersFilterProvider =
    NotifierProvider<DesktopPlayersFilter, PlayerStatus?>(
      DesktopPlayersFilter.new,
    );

/// Opens a player's details (subscription, payments, freeze, password…) in
/// the desktop side panel.
void openPlayerPanel(
  BuildContext context,
  WidgetRef ref,
  UserModel player,
  String gymId,
) {
  showDesktopPanel(
    context,
    title: playerName(player),
    child: Consumer(
      builder: (_, ref, _) => adminPlayerDetailSheet(ref, player, gymId),
    ),
  );
}

/// Opens the add-player form in the desktop side panel.
void openAddPlayerPanel(BuildContext context, WidgetRef ref, String gymId) {
  showDesktopPanel(
    context,
    title: L.t('Add player', 'إضافة لاعب'),
    child: addPlayerSheetForGym(
      gymId: gymId,
      onAdded: () => ref.invalidate(adminPlayersProvider(gymId)),
    ),
  );
}

// Column indexes of the table, also the sort keys.
const _cName = 0, _cPhone = 1, _cPlan = 2, _cEnd = 3, _cDays = 4;
const _cOwed = 5, _cStatus = 6;

/// «اللاعبين» on the desktop: one searchable, filterable table of every
/// player, sorted by clicking a column header. A row opens the player's
/// details in a side panel. Ctrl+F jumps to the search, Ctrl+N adds a
/// player.
class DesktopPlayersPage extends ConsumerStatefulWidget {
  const DesktopPlayersPage({super.key, required this.user});

  final UserModel user;

  @override
  ConsumerState<DesktopPlayersPage> createState() => _DesktopPlayersPageState();
}

class _DesktopPlayersPageState extends ConsumerState<DesktopPlayersPage> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _pageFocus = FocusNode(debugLabel: 'players page');
  int _sortCol = _cEnd;
  bool _asc = true;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _pageFocus.dispose();
    super.dispose();
  }

  String get _gymId => widget.user.gymId ?? '';

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(adminPlayersProvider(_gymId));
    // Keyboard shortcuts work as soon as the page is opened from the sidebar.
    ref.listen(adminBottomNavProvider, (_, i) {
      if (i == 1) _pageFocus.requestFocus();
    });

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            openAddPlayerPanel(context, ref, _gymId),
      },
      child: Focus(
        focusNode: _pageFocus,
        child: DesktopPage(
          title: L.t('Players', 'اللاعبين'),
          subtitle: async.asData == null
              ? null
              : L.t(
                  '${async.asData!.value.length} players',
                  '${async.asData!.value.length} لاعب',
                ),
          actions: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Hp.ink,
                side: const BorderSide(color: Hp.line),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
              ),
              onPressed: () => ref.invalidate(adminPlayersProvider(_gymId)),
              icon: const Icon(Icons.refresh, size: 20),
              label: Text(L.t('Refresh', 'تحديث')),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Hp.ink,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
              ),
              onPressed: () => openAddPlayerPanel(context, ref, _gymId),
              icon: const Icon(Icons.person_add_alt_1),
              label: Text(L.t('Add player  (Ctrl+N)', 'إضافة لاعب  (Ctrl+N)')),
            ),
          ],
          children: [
            async.when(
              loading: () => const LoadingBox(),
              error: (e, _) => ErrorBox(e),
              data: _table,
            ),
          ],
        ),
      ),
    );
  }

  int _compare(UserModel a, UserModel b, DateTime now) {
    switch (_sortCol) {
      case _cName:
        return playerName(a).compareTo(playerName(b));
      case _cPhone:
        return (a.phone ?? '').compareTo(b.phone ?? '');
      case _cPlan:
        return (a.subscriptionPlan ?? '').compareTo(b.subscriptionPlan ?? '');
      case _cOwed:
        return (a.amountRemaining ?? 0).compareTo(b.amountRemaining ?? 0);
      case _cStatus:
        return statusOf(a, now).index.compareTo(statusOf(b, now).index);
      default: // end date and days left sort the same way
        final ea = validEnd(a), eb = validEnd(b);
        if (ea == null && eb == null) return 0;
        // Players without a date always go last, whichever the direction.
        if (ea == null) return _asc ? 1 : -1;
        if (eb == null) return _asc ? -1 : 1;
        return ea.compareTo(eb);
    }
  }

  void _onSort(int col) => setState(() {
    if (_sortCol == col) {
      _asc = !_asc;
    } else {
      _sortCol = col;
      // Money owed reads best largest first; everything else A→Z / soonest.
      _asc = col != _cOwed;
    }
  });

  Widget _table(List<UserModel> all) {
    final now = DateTime.now();
    final filter = ref.watch(desktopPlayersFilterProvider);
    final q = _search.text.trim().toLowerCase();
    final counts = <PlayerStatus, int>{};
    for (final p in all) {
      counts.update(statusOf(p, now), (v) => v + 1, ifAbsent: () => 1);
    }
    final badDates = all.where(hasBadEnd).length;

    final rows =
        all.where((p) {
            if (filter != null && statusOf(p, now) != filter) return false;
            if (q.isEmpty) return true;
            return playerName(p).toLowerCase().contains(q) ||
                (p.phone ?? '').contains(q) ||
                p.email.toLowerCase().contains(q) ||
                (p.subscriptionPlan ?? '').toLowerCase().contains(q);
          }).toList()
          ..sort((a, b) => _asc ? _compare(a, b, now) : _compare(b, a, now));

    Widget chip(String label, PlayerStatus? s, int n) {
      final sel = filter == s;
      final (fg, _) = s == null ? (Hp.ink, Hp.fill) : statusColors(s);
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(
          avatar: s == null
              ? null
              : CircleAvatar(
                  backgroundColor: sel ? Colors.white : fg,
                  radius: 4,
                ),
          label: Text('$label  $n'),
          selected: sel,
          showCheckmark: false,
          selectedColor: Hp.ink,
          labelStyle: TextStyle(
            color: sel ? Colors.white : Hp.ink,
            fontWeight: FontWeight.w700,
          ),
          backgroundColor: Hp.surface,
          side: BorderSide(color: sel ? Hp.ink : Hp.line),
          onSelected: (_) =>
              ref.read(desktopPlayersFilterProvider.notifier).set(s),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (badDates > 0) ...[
          _BadDatesBanner(count: badDates),
          const SizedBox(height: 16),
        ],
        DesktopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      focusNode: _searchFocus,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: L.t('Clear', 'مسح'),
                                icon: const Icon(Icons.close),
                                onPressed: () =>
                                    setState(() => _search.clear()),
                              ),
                        hintText: L.t(
                          'Search by name, phone, email or plan  (Ctrl+F)',
                          'دوّر بالاسم أو الرقم أو الإيميل أو الاشتراك  (Ctrl+F)',
                        ),
                        isDense: true,
                        filled: true,
                        fillColor: Hp.ground,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                runSpacing: 8,
                children: [
                  chip(L.t('All', 'الكل'), null, all.length),
                  for (final s in PlayerStatus.values)
                    if ((counts[s] ?? 0) > 0)
                      chip(statusLabel(s), s, counts[s] ?? 0),
                ],
              ),
              const SizedBox(height: 16),
              DesktopTable(
                columns: [
                  (L.t('Name', 'الاسم'), 4),
                  (L.t('Phone', 'الهاتف'), 3),
                  (L.t('Plan', 'الاشتراك'), 3),
                  (L.t('Ends', 'ينتهي'), 2),
                  (L.t('Days left', 'باقي'), 2),
                  (L.t('Owed', 'الباقي عليه'), 2),
                  (L.t('Status', 'الحالة'), 2),
                ],
                sortColumn: _sortCol == _cDays ? _cEnd : _sortCol,
                sortAscending: _asc,
                onSort: _onSort,
                emptyText: L.t('No players match.', 'ما في لاعبين بهالبحث.'),
                rows: [
                  for (final p in rows)
                    [
                      cellText(playerName(p), bold: true),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: cellText(p.phone ?? '—'),
                      ),
                      cellText(p.subscriptionPlan ?? '—'),
                      cellText(
                        dmy(p.subscriptionEnd),
                        color: hasBadEnd(p) ? Hp.danger : null,
                      ),
                      cellText(_days(p, now), color: _daysColor(p, now)),
                      cellText(
                        (p.amountRemaining ?? 0) > 0
                            ? money(p.amountRemaining!)
                            : '—',
                        color: (p.amountRemaining ?? 0) > 0
                            ? Hp.danger
                            : Hp.muted,
                      ),
                      StatusChip(statusOf(p, now)),
                    ],
                ],
                onRowTap: (i) => openPlayerPanel(context, ref, rows[i], _gymId),
              ),
              if (rows.isNotEmpty && rows.length != all.length) ...[
                const SizedBox(height: 12),
                Text(
                  L.t(
                    'Showing ${rows.length} of ${all.length}',
                    'معروض ${rows.length} من ${all.length}',
                  ),
                  style: const TextStyle(color: Hp.muted, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  String _days(UserModel p, DateTime now) {
    if (hasBadEnd(p)) return L.t('Wrong date', 'تاريخ غلط');
    final d = daysLeft(p, now);
    if (d == null) return '—';
    if (d < 0) return L.t('${-d} d ago', 'من ${-d} يوم');
    return L.t('$d d', '$d يوم');
  }

  Color _daysColor(UserModel p, DateTime now) {
    if (hasBadEnd(p)) return Hp.danger;
    return switch (statusOf(p, now)) {
      PlayerStatus.expired => Hp.danger,
      PlayerStatus.expiring => Hp.warn,
      _ => Hp.ink,
    };
  }
}

/// Says how many players have an end date that cannot be right (a mistyped
/// year), so the admin knows to fix them from the player's panel.
class _BadDatesBanner extends StatelessWidget {
  const _BadDatesBanner({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: Hp.dangerBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Hp.danger),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              L.t(
                '$count players have a subscription end date with a wrong year (like 0226). Open the player and fix the date.',
                '$count لاعب تاريخ انتهاء اشتراكهم سنته غلط (مثل 0226). افتح اللاعب وصلّح التاريخ.',
              ),
              style: const TextStyle(
                color: Hp.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
