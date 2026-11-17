part of '../supplements_tracker_screen.dart';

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

class _AddSupplementSheet extends StatefulWidget {
  final SupplementItem? initialItem;
  final void Function(SupplementItem) onSave;
  final void Function()? onDelete;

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
