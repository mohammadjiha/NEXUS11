import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/home_palette.dart';
import '../admin/data/admin_repository.dart';
import '../admin/presentation/views/admin_players_view.dart'
    show showAdminPlayerDetailSheet, showAddPlayerSheetForGym;
import '../user/models/user_model.dart';
import 'desktop_widgets.dart';

enum _Sort { name, end, owed }

/// «اللاعبين» on the desktop: one searchable, filterable, sortable table of
/// every player. A row opens the phone app's own player sheet, so editing,
/// renewing, freezing and payments work exactly as they do on the phone.
class DesktopPlayersPage extends ConsumerStatefulWidget {
  const DesktopPlayersPage({super.key, required this.user});

  final UserModel user;

  @override
  ConsumerState<DesktopPlayersPage> createState() => _DesktopPlayersPageState();
}

class _DesktopPlayersPageState extends ConsumerState<DesktopPlayersPage> {
  final _search = TextEditingController();
  PlayerStatus? _filter;
  _Sort _sort = _Sort.end;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gymId = widget.user.gymId ?? '';
    final async = ref.watch(adminPlayersProvider(gymId));

    return DesktopPage(
      title: L.t('Players', 'اللاعبين'),
      subtitle: async.asData == null
          ? null
          : L.t(
              '${async.asData!.value.length} players',
              '${async.asData!.value.length} لاعب',
            ),
      actions: [
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Hp.ink,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          ),
          onPressed: () => showAddPlayerSheetForGym(
            context,
            gymId: gymId,
            onAdded: () => ref.invalidate(adminPlayersProvider(gymId)),
          ),
          icon: const Icon(Icons.person_add_alt_1),
          label: Text(L.t('Add player', 'إضافة لاعب')),
        ),
      ],
      children: [
        async.when(
          loading: () => const LoadingBox(),
          error: (e, _) => ErrorBox(e),
          data: (players) => _table(players, gymId),
        ),
      ],
    );
  }

  Widget _table(List<UserModel> all, String gymId) {
    final now = DateTime.now();
    final q = _search.text.trim().toLowerCase();
    final counts = <PlayerStatus, int>{};
    for (final p in all) {
      counts.update(statusOf(p, now), (v) => v + 1, ifAbsent: () => 1);
    }

    final rows = all.where((p) {
      if (_filter != null && statusOf(p, now) != _filter) return false;
      if (q.isEmpty) return true;
      return playerName(p).toLowerCase().contains(q) ||
          (p.phone ?? '').contains(q) ||
          p.email.toLowerCase().contains(q) ||
          (p.subscriptionPlan ?? '').toLowerCase().contains(q);
    }).toList();

    switch (_sort) {
      case _Sort.name:
        rows.sort((a, b) => playerName(a).compareTo(playerName(b)));
      case _Sort.end:
        rows.sort((a, b) {
          final ea = a.subscriptionEnd, eb = b.subscriptionEnd;
          if (ea == null && eb == null) return 0;
          if (ea == null) return 1;
          if (eb == null) return -1;
          return ea.compareTo(eb);
        });
      case _Sort.owed:
        rows.sort(
          (a, b) => (b.amountRemaining ?? 0).compareTo(a.amountRemaining ?? 0),
        );
    }

    Widget chip(String label, PlayerStatus? s, int n) {
      final sel = _filter == s;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(
          label: Text('$label ($n)'),
          selected: sel,
          showCheckmark: false,
          selectedColor: Hp.ink,
          labelStyle: TextStyle(
            color: sel ? Colors.white : Hp.ink,
            fontWeight: FontWeight.w600,
          ),
          backgroundColor: Hp.surface,
          side: const BorderSide(color: Hp.line),
          onSelected: (_) => setState(() => _filter = s),
        ),
      );
    }

    return DesktopCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: L.t(
                      'Search by name, phone, email or plan',
                      'دوّر بالاسم أو الرقم أو الإيميل أو الاشتراك',
                    ),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              DropdownButton<_Sort>(
                value: _sort,
                underline: const SizedBox.shrink(),
                borderRadius: BorderRadius.circular(12),
                items: [
                  DropdownMenuItem(
                    value: _Sort.end,
                    child: Text(
                      L.t('Sort: ends first', 'ترتيب: الأقرب انتهاءً'),
                    ),
                  ),
                  DropdownMenuItem(
                    value: _Sort.name,
                    child: Text(L.t('Sort: name', 'ترتيب: الاسم')),
                  ),
                  DropdownMenuItem(
                    value: _Sort.owed,
                    child: Text(L.t('Sort: most owed', 'ترتيب: الأكثر ذمم')),
                  ),
                ],
                onChanged: (v) => setState(() => _sort = v ?? _sort),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                chip(L.t('All', 'الكل'), null, all.length),
                for (final s in PlayerStatus.values)
                  if ((counts[s] ?? 0) > 0)
                    chip(statusLabel(s), s, counts[s] ?? 0),
              ],
            ),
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
                  cellText(dmy(p.subscriptionEnd)),
                  cellText(_days(p, now), color: _daysColor(p, now)),
                  cellText(
                    (p.amountRemaining ?? 0) > 0
                        ? money(p.amountRemaining!)
                        : '—',
                    color: (p.amountRemaining ?? 0) > 0 ? Hp.danger : Hp.muted,
                  ),
                  StatusChip(statusOf(p, now)),
                ],
            ],
            onRowTap: (i) =>
                showAdminPlayerDetailSheet(context, ref, rows[i], gymId),
          ),
        ],
      ),
    );
  }

  String _days(UserModel p, DateTime now) {
    final d = daysLeft(p, now);
    if (d == null) return '—';
    if (d < 0) return L.t('${-d} d ago', 'من ${-d} يوم');
    return L.t('$d d', '$d يوم');
  }

  Color _daysColor(UserModel p, DateTime now) => switch (statusOf(p, now)) {
    PlayerStatus.expired => Hp.danger,
    PlayerStatus.expiring => Hp.warn,
    _ => Hp.ink,
  };
}
