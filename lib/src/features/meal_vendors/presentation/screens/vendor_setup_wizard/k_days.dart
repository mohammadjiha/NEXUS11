part of '../vendor_setup_wizard.dart';

const _kDays = [6, 7, 1, 2, 3, 4, 5]; // Sat → Fri, the Jordanian week

String _dayLabel(int d) => switch (d) {
      6 => L.t('Sat', 'سبت'),
      7 => L.t('Sun', 'أحد'),
      1 => L.t('Mon', 'اثنين'),
      2 => L.t('Tue', 'ثلاثاء'),
      3 => L.t('Wed', 'أربعاء'),
      4 => L.t('Thu', 'خميس'),
      _ => L.t('Fri', 'جمعة'),
    };

String cycleLabel(String c) => switch (c) {
      'weekly' => L.t('Weekly', 'أسبوعي'),
      'biweekly' => L.t('Every two weeks', 'كل أسبوعين'),
      'monthly' => L.t('Monthly', 'شهري'),
      _ => L.t('Agreed with NEXUS', 'حسب الاتفاق'),
    };

String methodLabel(String m) => switch (m) {
      'cash' => L.t('Cash', 'نقداً'),
      'bank' => L.t('Bank transfer', 'تحويل بنكي'),
      'cliq' => 'CliQ',
      _ => L.t('Agreed with NEXUS', 'حسب الاتفاق'),
    };
