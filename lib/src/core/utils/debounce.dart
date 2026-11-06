

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../constants/app_constants.dart';

/// One pending timer per State, without each State having to declare and
/// dispose a Timer field of its own.
final Expando<Timer> _pending = Expando<Timer>('debounceSetState');

/// Runs [apply] once typing pauses for [delay], instead of on every key.
///
/// Search boxes across the app used to call `setState` on each letter, which
/// re-filtered and rebuilt the whole list per keystroke — visible jank on a
/// list of a few hundred players or exercises on a low-end phone. Typical use:
///
/// ```dart
/// onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
/// ```
///
/// A newer call cancels the older one, and nothing runs once [state] has
/// left the tree, so no dispose step is needed.
void debounceSetState(
  State state,
  VoidCallback apply, {
  Duration delay = AppDurations.localFilterDebounce,
}) {
  _pending[state]?.cancel();
  _pending[state] = Timer(delay, () {
    _pending[state] = null;
    if (state.mounted) apply();
  });
}
