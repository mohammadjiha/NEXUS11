import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/core/providers/shared_preferences_provider.dart';

final localeProvider = NotifierProvider<LocaleNotifier, Locale>(
  LocaleNotifier.new,
);

class LocaleNotifier extends Notifier<Locale> {
  static const _localeKey = 'app_locale';

  @override
  Locale build() {
    final prefs = ref.read(sharedPreferencesProvider);
    final savedCode = prefs.getString(_localeKey);
    // Default to Arabic: this is an Arabic-first gym app (the UI is written
    // with direction-aware widgets and RTL support), and defaulting to English
    // left many localized `.tr` strings showing English. Users can still switch
    // via setLocale.
    return savedCode != null ? Locale(savedCode) : const Locale('ar');
  }

  Future<void> setLocale(Locale locale) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_localeKey, locale.languageCode);
    state = locale;
  }
}
