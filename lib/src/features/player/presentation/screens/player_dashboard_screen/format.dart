part of '../player_dashboard_screen.dart';

/// «12,345» — thousands grouped with commas, as the cards always showed.
String _groupedInt(int n) {
  final s = n.abs().toString();
  final buf = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}
