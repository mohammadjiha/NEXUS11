import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';
import 'package:uuid/uuid.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../data/supplements_repository.dart';
import '../../domain/models/supplement_model.dart';
import '../../providers/supplements_provider.dart';

/// The icons a supplement can wear, keyed by the emoji the document stores.
///
/// Supplements are saved with an `emoji` field, and older documents (and the
/// five defaults) carry emojis like 🐟 or 🥛. The screen now draws a Phosphor
/// icon for each instead of the emoji itself, and the add sheet offers these
/// icons as its picker — the key stays an emoji so nothing in Firestore has to
/// change and old supplements keep their look.
const List<(String, DuoIcon)> _kSuppIcons = [
  ('💊', PhosphorIconsDuotone.pill),
  ('🐟', PhosphorIconsDuotone.fish),
  ('🌅', PhosphorIconsDuotone.sunHorizon),
  ('🟡', PhosphorIconsDuotone.sun),
  ('⚡', PhosphorIconsDuotone.lightning),
  ('🥛', PhosphorIconsDuotone.jar),
  ('☕', PhosphorIconsDuotone.coffee),
  ('🍃', PhosphorIconsDuotone.leaf),
  ('🥑', PhosphorIconsDuotone.avocado),
  ('🍊', PhosphorIconsDuotone.orangeSlice),
  ('🧪', PhosphorIconsDuotone.flask),
  ('💧', PhosphorIconsDuotone.drop),
  ('❤', PhosphorIconsDuotone.heart),
  ('🧠', PhosphorIconsDuotone.brain),
  ('🦴', PhosphorIconsDuotone.bone),
  ('💪', PhosphorIconsDuotone.barbell),
  ('🔥', PhosphorIconsDuotone.fire),
  ('🌙', PhosphorIconsDuotone.moonStars),
  ('💤', PhosphorIconsDuotone.bed),
];

DuoIcon _iconFor(String emoji) {
  final key = emoji.replaceAll('️', '').trim();
  for (final (e, icon) in _kSuppIcons) {
    if (e == key) return icon;
  }
  // A user-typed emoji from before the picker: the shared map may know it,
  // otherwise it's a pill.
  return AppGlyphs.of(key)?.icon ?? PhosphorIconsDuotone.pill;
}

/// Section titles for this screen only. The shared translation keys these
/// used to read ('morning_upper', 'pre_workout_today'…) shouted in English
/// and said "(TODAY — PUSH DAY)" whatever day it was.
String _timingLabel(SupplementTiming t) => switch (t) {
      SupplementTiming.morning => L.t('Morning', 'الصباح'),
      SupplementTiming.preWorkout => L.t('Pre-workout', 'قبل التمرين'),
      SupplementTiming.postWorkout => L.t('Post-workout', 'بعد التمرين'),
      SupplementTiming.beforeSleep => L.t('Before sleep', 'قبل النوم'),
      SupplementTiming.anytime => L.t('Anytime', 'أي وقت'),
    };

DuoIcon _timingIcon(SupplementTiming t) => switch (t) {
      SupplementTiming.morning => PhosphorIconsDuotone.sunHorizon,
      SupplementTiming.preWorkout => PhosphorIconsDuotone.lightning,
      SupplementTiming.postWorkout => PhosphorIconsDuotone.barbell,
      SupplementTiming.beforeSleep => PhosphorIconsDuotone.moonStars,
      SupplementTiming.anytime => PhosphorIconsDuotone.clock,
    };

class SupplementsTrackerScreen extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  const SupplementsTrackerScreen({super.key, required this.navigatorKey});

  @override
  ConsumerState<SupplementsTrackerScreen> createState() => _SupplementsTrackerScreenState();
}

class _SupplementsTrackerScreenState extends ConsumerState<SupplementsTrackerScreen> {
  late String _todayDateStr;

  /// Ticks the player made that Firestore hasn't confirmed yet. The row shows
  /// these straight away instead of waiting for the log stream to come back.
  final Map<String, bool> _pending = {};

  @override
  void initState() {
    super.initState();
    _todayDateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(supplementsRepositoryProvider).setupDefaultSupplementsIfNeeded();
    });
  }

  Future<void> _toggle(SupplementItem item, bool taken) async {
    unawaited(HapticFeedback.selectionClick());
    setState(() => _pending[item.id] = taken);
    try {
      await ref
          .read(supplementsRepositoryProvider)
          .toggleSupplement(_todayDateStr, item.id, taken);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('error_with_detail'.trP(context, {'e': e}))),
        );
      }
    } finally {
      if (mounted) setState(() => _pending.remove(item.id));
    }
  }

  void _showAddEditSheet({SupplementItem? item}) {
    showModalBottomSheet(
      useSafeArea: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Hp.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(6.w))),
      builder: (ctx) => Theme(
        data: AppTheme.lightTheme,
        child: _AddSupplementSheet(
          initialItem: item,
          onSave: (newItem) async {
            await ref.read(supplementsRepositoryProvider).saveSupplement(newItem);
          },
          onDelete: item == null
              ? null
              : () async {
                  await ref.read(supplementsRepositoryProvider).deleteSupplement(item.id);
                },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final routineAsync = ref.watch(supplementsRoutineProvider);
    final historyAsync = ref.watch(supplementDailyLogProvider(_todayDateStr));

    return Scaffold(
      backgroundColor: Hp.ground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 0),
              child: Row(
                children: [
                  _chip(
                    label: MaterialLocalizations.of(context).backButtonTooltip,
                    onTap: () => widget.navigatorKey.currentState!.pop(),
                    // AppGlyph mirrors arrowLeft in Arabic on its own.
                    icon: PhosphorIconsDuotone.arrowLeft,
                  ),
                  Expanded(
                    child: Text(
                      'supplements'.tr(context),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  _chip(
                    label: 'add_supplement'.tr(context),
                    onTap: () => _showAddEditSheet(),
                    icon: PhosphorIconsDuotone.plus,
                  ),
                ],
              ),
            ),
            Expanded(
              // Skip the skeleton on a reload: once the list has been drawn,
              // a stream restarting must not blank it out again.
              child: routineAsync.when(
                skipLoadingOnReload: true,
                loading: () => const SkeletonListPage(count: 5),
                error: (err, stack) =>
                    Center(child: Text('error_with_detail'.trP(context, {'e': err}))),
                data: (routine) {
                  if (routine.isEmpty) return _buildEmptyState(context);

                  final logged = historyAsync.asData?.value.takenIds ?? const <String>[];
                  bool isTaken(String id) => _pending[id] ?? logged.contains(id);

                  final grouped = <SupplementTiming, List<SupplementItem>>{};
                  for (final item in routine) {
                    grouped.putIfAbsent(item.timing, () => []).add(item);
                  }
                  final takenCount = routine.where((s) => isTaken(s.id)).length;

                  return ListView(
                    padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 14.h),
                    children: [
                      _buildSummary(takenCount, routine.length),
                      for (final timing in SupplementTiming.values)
                        if (grouped[timing]?.isNotEmpty ?? false) ...[
                          _buildSectionTitle(
                            timing,
                            grouped[timing]!.where((s) => isTaken(s.id)).length,
                            grouped[timing]!.length,
                          ),
                          for (final item in grouped[timing]!)
                            _buildSuppRow(item, isTaken(item.id)),
                        ],
                      SizedBox(height: 1.h),
                      // Long-press to edit was invisible; say so once.
                      Text(
                        L.t('Press and hold a supplement to edit it',
                            'اضغط مطولاً على المكمل لتعديله'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11.5.sp, color: Hp.muted, fontWeight: FontWeight.w600),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A round header button, as on the health dashboard.
  Widget _chip({required String label, required VoidCallback onTap, required DuoIcon icon}) =>
      Semantics(
        button: true,
        label: label,
        child: SizedBox(
          width: 12.w,
          height: 12.w,
          child: Material(
            color: Hp.surface,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Center(child: AppGlyph(icon, size: 16.sp, color: Hp.ink)),
            ),
          ),
        ),
      );

  /// Today's progress, navy like the home header.
  Widget _buildSummary(int taken, int total) {
    final allDone = total > 0 && taken == total;
    final progress = total == 0 ? 0.0 : taken / total;
    final accent = allDone ? Hp.goodOnHero : Hp.onHeroAccent;

    return Container(
      padding: EdgeInsets.all(5.w),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.circular(6.w),
        boxShadow: Hp.heroShadow,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 17.w,
            height: 17.w,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: progress),
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) => CircularProgressIndicator(
                      value: v,
                      strokeWidth: 5,
                      strokeCap: StrokeCap.round,
                      backgroundColor: Hp.heroRaised,
                      color: accent,
                    ),
                  ),
                ),
                AppGlyph(
                  allDone ? PhosphorIconsDuotone.checkCircle : PhosphorIconsDuotone.pill,
                  size: 20.sp,
                  color: accent,
                ),
              ],
            ),
          ),
          SizedBox(width: 4.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  L.t('Today', 'اليوم'),
                  style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.onHeroMuted),
                ),
                SizedBox(height: 0.3.h),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: '$taken',
                      style: TextStyle(fontSize: 24.sp, fontWeight: FontWeight.w900, color: Colors.white),
                    ),
                    TextSpan(
                      text: ' / $total',
                      style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: Hp.onHeroMuted),
                    ),
                  ]),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  allDone
                      ? L.t('All done for today', 'أخذت كل مكملات اليوم')
                      : taken == 0
                          ? 'no_supplements_taken_today'.tr(context)
                          : L.t('${total - taken} left today', 'باقي ${total - taken} اليوم'),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w600,
                    color: allDone ? Hp.goodOnHero : Hp.onHeroMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(SupplementTiming timing, int taken, int total) {
    return Padding(
      padding: EdgeInsets.fromLTRB(1.w, 3.h, 1.w, 1.2.h),
      child: Row(
        children: [
          AppGlyph(_timingIcon(timing), size: 16.sp, color: Hp.orange),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(
              _timingLabel(timing),
              style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: Hp.ink, letterSpacing: -0.3),
            ),
          ),
          Text(
            '$taken/$total',
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w800,
              color: taken == total ? Hp.goodText : Hp.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSuppRow(SupplementItem item, bool isDone) {
    final reminder = item.reminderTime;
    String? reminderLabel;
    if (reminder != null && reminder.isNotEmpty) {
      final parts = reminder.split(':');
      reminderLabel = parts.length == 2
          ? TimeOfDay(hour: int.tryParse(parts[0]) ?? 0, minute: int.tryParse(parts[1]) ?? 0)
              .format(context)
          : reminder;
    }

    return Padding(
      padding: EdgeInsets.only(bottom: 1.2.h),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: Hp.surface,
          borderRadius: BorderRadius.circular(5.w),
          boxShadow: Hp.cardShadow,
          border: Border.all(color: isDone ? Hp.good.withValues(alpha: 0.55) : Colors.transparent, width: 1.4),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(5.w),
            onTap: () => _toggle(item, !isDone),
            onLongPress: () => _showAddEditSheet(item: item),
            child: Padding(
              padding: EdgeInsets.all(3.6.w),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 12.w,
                    height: 12.w,
                    decoration: BoxDecoration(
                      color: isDone ? Hp.goodBg : Hp.orangeBg,
                      borderRadius: BorderRadius.circular(3.5.w),
                    ),
                    alignment: Alignment.center,
                    child: AppGlyph(
                      _iconFor(item.emoji),
                      size: 19.sp,
                      color: isDone ? Hp.good : Hp.orange,
                    ),
                  ),
                  SizedBox(width: 3.5.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w800,
                            color: Hp.ink,
                            letterSpacing: -0.3,
                            height: 1.25,
                          ),
                        ),
                        if (item.details.isNotEmpty) ...[
                          SizedBox(height: 0.3.h),
                          Text(
                            item.details,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w600, color: Hp.muted, height: 1.35),
                          ),
                        ],
                        if (reminderLabel != null) ...[
                          SizedBox(height: 0.8.h),
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: 2.4.w, vertical: 0.4.h),
                            decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(99)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppGlyph(PhosphorIconsDuotone.bellRinging, size: 12.sp, color: Hp.orange),
                                SizedBox(width: 1.2.w),
                                Text(
                                  reminderLabel,
                                  style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w800, color: Hp.inkSoft),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(width: 3.w),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 7.5.w,
                    height: 7.5.w,
                    decoration: BoxDecoration(
                      color: isDone ? Hp.good : Hp.surface,
                      shape: BoxShape.circle,
                      border: isDone ? null : Border.all(color: Hp.faint, width: 2),
                    ),
                    alignment: Alignment.center,
                    child: isDone
                        ? AppGlyph(PhosphorIconsDuotone.check, color: Colors.white, size: 14.sp)
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(9.w),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 22.w,
              height: 22.w,
              decoration: BoxDecoration(color: Hp.orangeBg, borderRadius: BorderRadius.circular(7.w)),
              alignment: Alignment.center,
              child: AppGlyph(PhosphorIconsDuotone.pill, size: 32.sp, color: Hp.orange),
            ),
            SizedBox(height: 3.h),
            Text(
              'no_supplements_added'.tr(context),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink, letterSpacing: -0.5),
            ),
            SizedBox(height: 3.h),
            ElevatedButton(
              onPressed: () => _showAddEditSheet(),
              style: ElevatedButton.styleFrom(
                backgroundColor: Hp.orange,
                foregroundColor: Hp.onOrange,
                elevation: 0,
                padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 1.8.h),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
              ),
              child: Text(
                'add_supplement'.tr(context),
                style: TextStyle(color: Hp.onOrange, fontSize: 14.sp, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddSupplementSheet extends StatefulWidget {
  final SupplementItem? initialItem;
  final Function(SupplementItem) onSave;
  final Function()? onDelete;

  const _AddSupplementSheet({this.initialItem, required this.onSave, this.onDelete});

  @override
  State<_AddSupplementSheet> createState() => _AddSupplementSheetState();
}

class _AddSupplementSheetState extends State<_AddSupplementSheet> {
  final _nameCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();
  SupplementTiming _timing = SupplementTiming.morning;
  TimeOfDay? _reminderTime;

  /// The stored key (an emoji, see [_kSuppIcons]). A user-typed emoji from
  /// before is kept as is until another icon is picked.
  String _iconKey = '💊';

  @override
  void initState() {
    super.initState();
    final item = widget.initialItem;
    if (item != null) {
      _nameCtrl.text = item.name;
      _detailsCtrl.text = item.details;
      _iconKey = item.emoji.isEmpty ? '💊' : item.emoji;
      _timing = item.timing;

      final parts = item.reminderTime?.split(':');
      if (parts != null && parts.length == 2) {
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h != null && m != null) _reminderTime = TimeOfDay(hour: h, minute: m);
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }

  void _save() {
    if (_nameCtrl.text.trim().isEmpty) return;

    final formattedTime = _reminderTime != null
        ? '${_reminderTime!.hour.toString().padLeft(2, '0')}:${_reminderTime!.minute.toString().padLeft(2, '0')}'
        : null;

    final item = SupplementItem(
      id: widget.initialItem?.id ?? const Uuid().v4(),
      name: _nameCtrl.text.trim(),
      details: _detailsCtrl.text.trim(),
      timing: _timing,
      emoji: _iconKey,
      iconBgColor: widget.initialItem?.iconBgColor ?? 0xFFEEF0FF,
      reminderTime: formattedTime,
    );

    widget.onSave(item);
    Navigator.pop(context);
  }

  InputDecoration _field(String label) => InputDecoration(
        filled: true,
        fillColor: Hp.fill,
        labelText: label,
        labelStyle: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3.5.w),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3.5.w),
          borderSide: const BorderSide(color: Hp.orange, width: 1.5),
        ),
      );

  Widget _label(String text) => Padding(
        padding: EdgeInsets.only(bottom: 1.h),
        child: Text(text, style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.muted)),
      );

  @override
  Widget build(BuildContext context) {
    final selectedIcon = _iconFor(_iconKey);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).viewPadding.bottom + 2.h,
        left: 5.w,
        right: 5.w,
        top: 1.5.h,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 10.w,
                height: 4,
                decoration: BoxDecoration(color: Hp.line, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            SizedBox(height: 2.h),
            Row(
              children: [
                Container(
                  width: 12.w,
                  height: 12.w,
                  decoration: BoxDecoration(color: Hp.orangeBg, borderRadius: BorderRadius.circular(3.5.w)),
                  alignment: Alignment.center,
                  child: AppGlyph(selectedIcon, size: 19.sp, color: Hp.orange),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text(
                    widget.initialItem == null ? 'add_supplement'.tr(context) : 'edit_supplement'.tr(context),
                    style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                  ),
                ),
                if (widget.onDelete != null)
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                    onPressed: () {
                      widget.onDelete!();
                      Navigator.pop(context);
                    },
                    style: IconButton.styleFrom(backgroundColor: Hp.dangerBg),
                    icon: AppGlyph(PhosphorIconsDuotone.trash, color: Hp.danger, size: 18.sp),
                  ),
              ],
            ),
            SizedBox(height: 2.5.h),

            TextField(
              controller: _nameCtrl,
              style: TextStyle(color: Hp.ink, fontSize: 14.sp),
              decoration: _field('supplement_name'.tr(context)),
            ),
            SizedBox(height: 1.5.h),
            TextField(
              controller: _detailsCtrl,
              style: TextStyle(color: Hp.ink, fontSize: 14.sp),
              decoration: _field('dosage_details'.tr(context)),
            ),
            SizedBox(height: 2.5.h),

            _label('timing'.tr(context)),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: [
                for (final t in SupplementTiming.values)
                  _choice(
                    selected: _timing == t,
                    onTap: () => setState(() => _timing = t),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppGlyph(_timingIcon(t), size: 14.sp, color: _timing == t ? Hp.onOrange : Hp.orange),
                        SizedBox(width: 1.5.w),
                        Text(
                          _timingLabel(t),
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w700,
                            color: _timing == t ? Hp.onOrange : Hp.ink,
                          ),
                        ),
                      ],
                    ),
                    padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
                  ),
              ],
            ),
            SizedBox(height: 2.5.h),

            _label('reminder_time'.tr(context)),
            Row(
              children: [
                Expanded(
                  child: Material(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(3.5.w),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(3.5.w),
                      onTap: () async {
                        final time = await showTimePicker(
                          context: context,
                          initialTime: _reminderTime ?? TimeOfDay.now(),
                        );
                        if (time != null) setState(() => _reminderTime = time);
                      },
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.7.h),
                        child: Row(
                          children: [
                            AppGlyph(PhosphorIconsDuotone.bellRinging, size: 16.sp, color: Hp.orange),
                            SizedBox(width: 2.5.w),
                            Expanded(
                              child: Text(
                                _reminderTime == null ? 'set_time'.tr(context) : _reminderTime!.format(context),
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w700,
                                  color: _reminderTime == null ? Hp.muted : Hp.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (_reminderTime != null) ...[
                  SizedBox(width: 2.w),
                  IconButton(
                    onPressed: () => setState(() => _reminderTime = null),
                    style: IconButton.styleFrom(backgroundColor: Hp.fill),
                    icon: AppGlyph(PhosphorIconsDuotone.x, color: Hp.muted, size: 16.sp),
                    tooltip: 'clear'.tr(context),
                  ),
                ],
              ],
            ),
            SizedBox(height: 2.5.h),

            _label(L.t('Icon', 'الأيقونة')),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: [
                for (final (key, icon) in _kSuppIcons)
                  _choice(
                    selected: _iconKey == key,
                    onTap: () => setState(() => _iconKey = key),
                    padding: EdgeInsets.all(2.6.w),
                    child: AppGlyph(icon, size: 18.sp, color: _iconKey == key ? Hp.onOrange : Hp.orange),
                  ),
              ],
            ),
            SizedBox(height: 3.h),

            SizedBox(
              width: double.infinity,
              height: 6.h,
              child: ElevatedButton(
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.orange,
                  foregroundColor: Hp.onOrange,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
                ),
                child: Text(
                  'save'.tr(context),
                  style: TextStyle(color: Hp.onOrange, fontSize: 14.sp, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            SizedBox(height: 2.h),
          ],
        ),
      ),
    );
  }

  Widget _choice({
    required bool selected,
    required VoidCallback onTap,
    required Widget child,
    required EdgeInsets padding,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: padding,
        decoration: BoxDecoration(
          color: selected ? Hp.orange : Hp.fill,
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: child,
      ),
    );
  }
}
