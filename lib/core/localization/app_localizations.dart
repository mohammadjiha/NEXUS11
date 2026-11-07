import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

part 'app_localizations/ar_1.dart';
part 'app_localizations/ar_2.dart';
part 'app_localizations/ar_3.dart';
part 'app_localizations/en_1.dart';
part 'app_localizations/en_2.dart';
part 'app_localizations/en_3.dart';

/// Context-free translation helper for places where a BuildContext isn't
/// available (static builders, dialogs built outside the tree, etc.).
/// [code] is kept in sync with the app locale by NexusApp's build, and the
/// whole tree rebuilds on locale change, so values stay correct.
class L {
  static String code = 'en';
  static bool get isAr => code == 'ar';
  static String t(String en, String ar) => isAr ? ar : en;
}

class AppLocalizations {
  final Locale locale;
  AppLocalizations(this.locale);

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static final Map<String, Map<String, String>> _localizedValues = {
    'en': {..._enStrings1, ..._enStrings2, ..._enStrings3},
    'ar': {..._arStrings1, ..._arStrings2, ..._arStrings3},
  };

  String get(String key) {
    return _localizedValues[locale.languageCode]?[key] ?? key;
  }
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => ['en', 'ar'].contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) async {
    return AppLocalizations(locale);
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

extension LocalizationExt on String {
  String tr(BuildContext context) {
    return AppLocalizations.of(context).get(this);
  }

  /// For translated strings that need runtime values interpolated.
  /// Store the translation with `{name}`-style placeholders, e.g.
  /// 'deleted_player_success': 'Deleted {name} successfully.'
  /// then call: 'deleted_player_success'.trP(context, {'name': playerName})
  String trP(BuildContext context, Map<String, dynamic> params) {
    var value = AppLocalizations.of(context).get(this);
    params.forEach((key, val) {
      value = value.replaceAll('{$key}', '$val');
    });
    return value;
  }
}
