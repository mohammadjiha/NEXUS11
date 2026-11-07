part of '../admin_overview_view.dart';

class _MonthStat {
  final DateTime month;
  final double amount;
  const _MonthStat({required this.month, required this.amount});
}

class _Alert {
  final DuoIcon icon;
  final String title;
  final String sub;
  final Color color;
  final Color bg;
  final int? navIndex; // null = no navigation (e.g. "all clear")
  const _Alert({
    required this.icon,
    required this.title,
    required this.sub,
    required this.color,
    required this.bg,
    this.navIndex,
  });
}
