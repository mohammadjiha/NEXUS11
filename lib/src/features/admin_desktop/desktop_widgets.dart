import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/home_palette.dart';
import '../../core/utils/subscription_dates.dart';
import '../user/models/user_model.dart';

/// Building blocks of the desktop admin pages: fixed pixel sizes (no Sizer),
/// cards, stat tiles, tables and the player status rules shared by the
/// overview and the players table.

String money(num v) {
  final f = NumberFormat('#,##0.##', 'en');
  return '${f.format(v)} ${L.t('JD', 'د.أ')}';
}

String dmy(DateTime? d) =>
    d == null ? '—' : DateFormat('dd/MM/yyyy', 'en').format(d.toLocal());

DateTime? expenseDate(Map<String, dynamic> e) {
  final d = e['date'];
  if (d is Timestamp) return d.toDate();
  if (d is DateTime) return d;
  return null;
}

double expenseAmount(Map<String, dynamic> e) =>
    (e['amount'] as num?)?.toDouble() ?? 0;

String playerName(UserModel p) {
  final n = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
  return n.isEmpty ? (p.email.isEmpty ? '—' : p.email) : n;
}

// ── Player status ─────────────────────────────────────────────────────────────

enum PlayerStatus { active, expiring, expired, frozen, suspended, noPlan }

/// Same thresholds as the phone app's players filter: «expiring» is 0–7 days
/// left, «expired» is past the (end-of-day) subscription end.
PlayerStatus statusOf(UserModel p, [DateTime? now]) {
  final n = now ?? DateTime.now();
  if (!p.isActive) return PlayerStatus.suspended;
  if (isFreezeActive(
    isFrozen: p.isFrozen,
    frozenAt: p.frozenAt,
    freezeDays: p.freezeDays,
    now: n,
  )) {
    return PlayerStatus.frozen;
  }
  final end = validEnd(p);
  if (end == null) return PlayerStatus.noPlan;
  if (isSubscriptionOver(end, n)) return PlayerStatus.expired;
  if (daysLeft(p, n)! <= 7) return PlayerStatus.expiring;
  return PlayerStatus.active;
}

/// The subscription end, or null when there is none or it is a typo such as
/// the year 0226 — a mistyped year would otherwise read as «ended 657,000
/// days ago».
DateTime? validEnd(UserModel p) {
  final end = p.subscriptionEnd;
  if (end == null || end.year < 2000 || end.year > 2100) return null;
  return end;
}

/// Whether the player has an end date that cannot be right (see [validEnd]).
bool hasBadEnd(UserModel p) => p.subscriptionEnd != null && validEnd(p) == null;

int? daysLeft(UserModel p, [DateTime? now]) {
  final end = validEnd(p);
  if (end == null) return null;
  final n = now ?? DateTime.now();
  return effectiveSubscriptionEnd(end).difference(n).inDays;
}

String statusLabel(PlayerStatus s) => switch (s) {
  PlayerStatus.active => L.t('Active', 'فعّال'),
  PlayerStatus.expiring => L.t('Expiring', 'قرب ينتهي'),
  PlayerStatus.expired => L.t('Expired', 'منتهي'),
  PlayerStatus.frozen => L.t('Frozen', 'مجمّد'),
  PlayerStatus.suspended => L.t('Suspended', 'موقوف'),
  PlayerStatus.noPlan => L.t('No plan', 'بدون اشتراك'),
};

(Color, Color) statusColors(PlayerStatus s) => switch (s) {
  PlayerStatus.active => (Hp.goodText, Hp.goodBg),
  PlayerStatus.expiring => (Hp.warn, Hp.warnBg),
  PlayerStatus.expired => (Hp.danger, Hp.dangerBg),
  PlayerStatus.frozen => (Hp.blueText, Hp.blueBg),
  PlayerStatus.suspended => (Hp.muted, Hp.fill),
  PlayerStatus.noPlan => (Hp.muted, Hp.fill),
};

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final PlayerStatus status;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = statusColors(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        statusLabel(status),
        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

// ── Page scaffolding ──────────────────────────────────────────────────────────

/// A page: title row (with optional actions) over scrollable content.
class DesktopPage extends StatelessWidget {
  const DesktopPage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    required this.children,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(32, 28, 32, 40),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      style: const TextStyle(fontSize: 14, color: Hp.muted),
                    ),
                  ],
                ],
              ),
            ),
            for (final a in actions) ...[const SizedBox(width: 10), a],
          ],
        ),
        const SizedBox(height: 24),
        ...children,
      ],
    );
  }
}

class DesktopCard extends StatelessWidget {
  const DesktopCard({
    super.key,
    this.title,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Hp.line),
      ),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    title!,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 14),
          ],
          child,
        ],
      ),
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color = Hp.ink,
    this.background = Hp.orangeBg,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final Color background;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Hp.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Hp.line),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: Hp.muted),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        value,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lays stat tiles out in as many columns as fit (min tile width 220).
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        const gap = 14.0;
        final cols = (c.maxWidth / 220).floor().clamp(1, 4);
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final t in children) SizedBox(width: w, child: t)],
        );
      },
    );
  }
}

/// A simple full-width table: header row + rows, each row optionally
/// clickable. Columns are given flex weights.
class DesktopTable extends StatelessWidget {
  const DesktopTable({
    super.key,
    required this.columns,
    required this.rows,
    this.onRowTap,
    this.emptyText,
    this.sortColumn,
    this.sortAscending = true,
    this.onSort,
  });

  final List<(String, int)> columns;
  final List<List<Widget>> rows;
  final void Function(int index)? onRowTap;
  final String? emptyText;

  /// The column the rows are sorted by, shown with an arrow in its header.
  final int? sortColumn;
  final bool sortAscending;

  /// Called with a column index when its header is clicked; null makes the
  /// headers plain labels.
  final void Function(int column)? onSort;

  @override
  Widget build(BuildContext context) {
    Widget row(List<Widget> cells, {bool header = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          for (var i = 0; i < columns.length; i++)
            Expanded(
              flex: columns[i].$2,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: cells[i],
                ),
              ),
            ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: Hp.fill,
            borderRadius: BorderRadius.circular(10),
          ),
          child: row([
            for (var i = 0; i < columns.length; i++) _header(i),
          ], header: true),
        ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.all(28),
            child: Text(
              emptyText ?? L.t('Nothing here yet.', 'ما في إشي لسا.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Hp.muted),
            ),
          ),
        for (var r = 0; r < rows.length; r++)
          InkWell(
            onTap: onRowTap == null ? null : () => onRowTap!(r),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Hp.line)),
              ),
              child: row(rows[r]),
            ),
          ),
      ],
    );
  }
}

extension on DesktopTable {
  Widget _header(int i) {
    final sorted = sortColumn == i;
    final label = Text(
      columns[i].$1,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: sorted ? Hp.ink : Hp.muted,
      ),
    );
    if (onSort == null || columns[i].$1.isEmpty) return label;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => onSort!(i),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: label),
          const SizedBox(width: 4),
          Icon(
            sorted
                ? (sortAscending ? Icons.arrow_upward : Icons.arrow_downward)
                : Icons.unfold_more,
            size: 14,
            color: sorted ? Hp.ink : Hp.muted,
          ),
        ],
      ),
    );
  }
}

Text cellText(String s, {bool bold = false, Color? color}) => Text(
  s,
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
  style: TextStyle(
    fontSize: 14,
    fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
    color: color ?? Hp.ink,
  ),
);

class LoadingBox extends StatelessWidget {
  const LoadingBox({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(48),
    child: Center(child: CircularProgressIndicator(color: Hp.orange)),
  );
}

class ErrorBox extends StatelessWidget {
  const ErrorBox(this.error, {super.key});
  final Object error;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: Text(
      '${L.t('Could not load', 'تعذّر التحميل')}: $error',
      style: const TextStyle(color: Hp.danger),
    ),
  );
}

/// A card that opens a tool: icon, title and one line on what it shows.
class DesktopAction {
  const DesktopAction(
    this.icon,
    this.fg,
    this.bg,
    this.title,
    this.sub,
    this.onTap,
  );
  final IconData icon;
  final Color fg;
  final Color bg;
  final String title;
  final String sub;
  final VoidCallback onTap;
}

class DesktopActionCard extends StatelessWidget {
  const DesktopActionCard(this.a, {super.key});
  final DesktopAction a;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Hp.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: a.onTap,
        child: Container(
          height: 92,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Hp.line),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: a.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(a.icon, color: a.fg, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      a.sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: Hp.muted),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Hp.muted),
            ],
          ),
        ),
      ),
    );
  }
}
