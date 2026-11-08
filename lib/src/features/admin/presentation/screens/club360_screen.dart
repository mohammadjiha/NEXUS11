import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../auth/data/auth_repository.dart';
import '../../data/admin_repository.dart';

part 'club360_screen/load.dart';
part 'club360_screen/plans.dart';

/// Club 360 — where the club gains or loses: money, members, renewals, how
/// the plans are used, what each coach does, and what members buy.
///
/// Every figure comes from the club360Stats callable for the chosen period,
/// next to the period before it of the same length.
class Club360Screen extends ConsumerStatefulWidget {
  const Club360Screen({super.key, this.gymId});

  /// Set when the Super Admin opens another gym's numbers; otherwise the
  /// signed-in admin's own gym.
  final String? gymId;

  @override
  ConsumerState<Club360Screen> createState() => _Club360ScreenState();
}

class _Club360ScreenState extends ConsumerState<Club360Screen> {
  // The admin area's own dark palette.
  static const _bg = Hp.ground;

  static const _card = Colors.white;

  static const _raised = Hp.fill;

  static const _muted = Hp.muted;

  static const _green = Hp.goodText;

  static const _red = Hp.danger;

  static const _amber = Hp.orangeText;

  static const _blue = Hp.blueText;

  static const _orange = Hp.orange;

  String _period = 'month';

  final Map<String, Future<Map<String, dynamic>>> _cache = {};

  static Map<String, dynamic> _deepMap(Object? v) =>
      Map<String, dynamic>.from((v as Map?) ?? const {});

  static num _n(Map<dynamic, dynamic> m, String k) => (m[k] as num?) ?? 0;

  static String _money(num v) {
    final d = v.toDouble();
    if (d >= 10000) return '${(d / 1000).toStringAsFixed(1)}k';
    return d % 1 == 0 ? d.toInt().toString() : d.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    final gymId = widget.gymId ?? ref.watch(currentGymIdProvider);
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Hp.ink),
        title: Text(
          'Club 360',
          style: TextStyle(
            color: Hp.ink,
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          if (gymId != null)
            IconButton(
              icon: const AppGlyph(PhosphorIconsDuotone.arrowClockwise),
              onPressed: () {
                _load(gymId, _period, force: true);
                setState(() {});
              },
            ),
        ],
      ),
      body: gymId == null
          ? _message(L.t('No gym selected', 'ما في نادي محدّد'))
          : Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(4.w, 0.6.h, 4.w, 1.2.h),
                  child: _periodPicker(),
                ),
                Expanded(
                  child: FutureBuilder<Map<String, dynamic>>(
                    future: _load(gymId, _period),
                    builder: (context, snap) {
                      if (snap.connectionState != ConnectionState.done) {
                        return const Center(
                          child: CircularProgressIndicator(color: _orange),
                        );
                      }
                      if (snap.hasError || snap.data == null) {
                        return _message(L.t(
                          'Could not load the numbers. Pull to try again.',
                          'تعذّر تحميل الأرقام. جرّب كمان مرة.',
                        ));
                      }
                      return RefreshIndicator(
                        color: _orange,
                        onRefresh: () async {
                          final f = _load(gymId, _period, force: true);
                          setState(() {});
                          await f;
                        },
                        child: _body(snap.data!),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  static const _actionKeys = [
    'messages', 'planEdits', 'nutritionEdits', 'sessions', 'notes', 'decisions',
  ];

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
