import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/localization/app_localizations.dart';

void main() {
  test('new dashboard stats keys resolve in ar and en', () {
    final ar = AppLocalizations(const Locale('ar'));
    final en = AppLocalizations(const Locale('en'));
    const keys = [
      'dash_connect',
      'dash_no_watch_yet',
      'dash_week_total',
      'dash_weight_change',
      'dash_hour_unit',
      'dash_calories_today',
      'dash_no_plan',
      'dash_updated',
      'dash_on_track',
      'dash_over',
    ];
    for (final k in keys) {
      expect(ar.get(k), isNot(k), reason: 'ar missing: $k');
      expect(en.get(k), isNot(k), reason: 'en missing: $k');
    }
    expect(ar.get('dash_connect'), 'ربط');
    expect(ar.get('dash_hour_unit'), 'ساعة');
    expect(ar.get('dash_no_watch_yet'), 'لم يُربط جهاز الساعة بعد');
  });
}
