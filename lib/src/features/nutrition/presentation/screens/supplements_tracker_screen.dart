import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';
import 'package:uuid/uuid.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../data/supplements_repository.dart';
import '../../domain/models/supplement_model.dart';
import '../../providers/supplements_provider.dart';

// Local aliases for the shared tokens, so the widget code below stays
// readable. Change a colour in NexusPalette, not here.
const _kInk = NexusPalette.ink;
const _kMuted = NexusPalette.muted;
const _kFill = NexusPalette.fill;
const _kGreen = NexusPalette.good;

class SupplementsTrackerScreen extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  const SupplementsTrackerScreen({super.key, required this.navigatorKey});

  @override
  ConsumerState<SupplementsTrackerScreen> createState() => _SupplementsTrackerScreenState();
}

class _SupplementsTrackerScreenState extends ConsumerState<SupplementsTrackerScreen> {
  late String _todayDateStr;

  @override
  void initState() {
    super.initState();
    _todayDateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(supplementsRepositoryProvider).setupDefaultSupplementsIfNeeded();
    });
  }

  void _showAddEditSheet({SupplementItem? item}) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(5.w))),
      builder: (ctx) => Theme(
        data: AppTheme.lightTheme,
        child: _AddSupplementSheet(
          initialItem: item,
          onSave: (newItem) async {
            await ref.read(supplementsRepositoryProvider).saveSupplement(newItem);
          },
          onDelete: item == null ? null : () async {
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
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        // Wider than the default 56, so the round button isn't clipped.
        leadingWidth: 16.w,
        leading: Padding(
          padding: EdgeInsetsDirectional.only(start: 4.w),
          child: _roundButton(
            // Carries matchTextDirection and flips in Arabic. The old
            // arrow_back_ios_new_rounded does NOT and pointed the wrong way.
            PhosphorIconsDuotone.arrowLeft,
            () => widget.navigatorKey.currentState!.pop(),
          ),
        ),
        title: Text(
          'supplements'.tr(context),
          style: TextStyle(
            color: _kInk,
            fontSize: 16.sp,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.5,
          ),
        ),
        centerTitle: true,
        actions: [
          _roundButton(PhosphorIconsDuotone.plus, () => _showAddEditSheet()),
          SizedBox(width: 4.w),
        ],
      ),
      body: routineAsync.when(
        loading: () => const SkeletonListPage(count: 5),
        error: (err, stack) =>
            Center(child: Text('error_with_detail'.trP(context, {'e': err}))),
        data: (routine) {
          if (routine.isEmpty) {
            return _buildEmptyState(context);
          }

          final log = historyAsync.asData?.value;
          final takenIds = log?.takenIds ?? [];

          final grouped = <SupplementTiming, List<SupplementItem>>{};
          for (var item in routine) {
            grouped.putIfAbsent(item.timing, () => []).add(item);
          }

          final takenNames = routine.where((s) => takenIds.contains(s.id)).map((s) => s.name).toList();
          final summaryText = takenNames.isEmpty
              ? 'no_supplements_taken_today'.tr(context)
              : '${'today_you_took'.tr(context)}: ${takenNames.join(', ')}';

          // How much of today is done — the banner never said this, and it's
          // the one number worth showing at the top of a checklist.
          final allDone = takenIds.isNotEmpty && takenNames.length == routine.length;

          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.only(bottom: 12.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Today's summary ──
                  // Was a blue "info" banner, which reads as a system notice
                  // rather than as this screen's own progress. It is now a
                  // card in the page's own language, and its icon and count
                  // change once the day is complete.
                  Container(
                    margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
                    padding: EdgeInsets.all(4.5.w),
                    decoration: BoxDecoration(
                      color: _kFill,
                      borderRadius: BorderRadius.circular(5.w),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 11.w,
                          height: 11.w,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: AppGlyph(
                            allDone
                                ? PhosphorIconsDuotone.checkCircle
                                : PhosphorIconsDuotone.pill,
                            color: allDone ? _kGreen : kBrandOrange,
                            size: 20.sp,
                          ),
                        ),
                        SizedBox(width: 3.5.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                L.t(
                                  '${takenNames.length} of ${routine.length} taken',
                                  '${takenNames.length} من ${routine.length} تم أخذها',
                                ),
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w900,
                                  color: allDone ? _kGreen : _kInk,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              SizedBox(height: 0.3.h),
                              Text(
                                summaryText,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5.sp,
                                  fontWeight: FontWeight.w600,
                                  color: _kMuted,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  ...SupplementTiming.values.map((timing) {
                    final items = grouped[timing];
                    if (items == null || items.isEmpty) return const SizedBox.shrink();

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSectionTitle(timing.translationKey.tr(context)),
                        _buildSuppList(items.map((item) {
                          return _buildSuppRow(item, takenIds.contains(item.id));
                        }).toList()),
                      ],
                    );
                  }),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Circular icon button on the page fill.
  Widget _roundButton(DuoIcon icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: const BoxDecoration(color: _kFill, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: AppGlyph(icon, size: 17.sp, color: _kInk),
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
            // Was a bare line of grey text floating in the middle of the
            // screen, with no hint that the + button is what fixes it.
            Container(
              width: 22.w,
              height: 22.w,
              decoration: BoxDecoration(
                color: _kFill,
                borderRadius: BorderRadius.circular(7.w),
              ),
              alignment: Alignment.center,
              child: AppGlyph(
                PhosphorIconsDuotone.pill,
                size: 32.sp,
                color: NexusPalette.faint,
              ),
            ),
            SizedBox(height: 3.h),
            Text(
              'no_supplements_added'.tr(context),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19.sp,
                fontWeight: FontWeight.w900,
                color: _kInk,
                letterSpacing: -0.5,
              ),
            ),
            SizedBox(height: 3.h),
            ElevatedButton(
              onPressed: () => _showAddEditSheet(),
              style: ElevatedButton.styleFrom(
                backgroundColor: kBrandOrange,
                elevation: 0,
                padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 1.8.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              child: Text(
                'add_supplement'.tr(context),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.2.h),
      child: Text(
        // Sentence case, not uppercase. The timings come from translation
        // files, and .toUpperCase() does nothing to Arabic — so the English
        // headings shouted while the Arabic ones didn't.
        title,
        style: TextStyle(
          fontSize: 16.sp,
          fontWeight: FontWeight.w900,
          color: _kInk,
          letterSpacing: -0.4,
        ),
      ),
    );
  }

  Widget _buildSuppList(List<Widget> children) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Column(
        children: children,
      ),
    );
  }

  Widget _buildSuppRow(SupplementItem item, bool isDone) {
    return GestureDetector(
      onTap: () {
        ref.read(supplementsRepositoryProvider).toggleSupplement(_todayDateStr, item.id, !isDone);
      },
      onLongPress: () => _showAddEditSheet(item: item),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: _kFill,
          borderRadius: BorderRadius.circular(5.w),
          // Only a TAKEN row carries an outline. Every row used to have one,
          // so ticking a supplement changed a hairline from grey to green and
          // was easy to miss.
          border: isDone ? Border.all(color: _kGreen, width: 1.6) : null,
        ),
        child: Row(
          children: [
            Container(
              width: 12.w,
              height: 12.w,
              decoration: BoxDecoration(
                // item.iconBgColor is stored PER SUPPLEMENT and defaults to a
                // pale blue; it's the user's own tint, so it stays. Only the
                // radius follows the new card language.
                color: Color(item.iconBgColor),
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              alignment: Alignment.center,
              // Also the user's own emoji, picked in the add sheet.
              child: Text(item.emoji, style: TextStyle(fontSize: 19.sp)),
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
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: isDone ? _kGreen : _kInk,
                      letterSpacing: -0.3,
                      height: 1.25,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    item.details,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: _kMuted,
                      height: 1.4,
                    ),
                  ),
                  if (item.reminderTime != null &&
                      item.reminderTime!.isNotEmpty) ...[
                    SizedBox(height: 0.8.h),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 2.4.w,
                        vertical: 0.4.h,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppGlyph(
                            PhosphorIconsDuotone.bellRinging,
                            size: 12.sp,
                            color: kBrandOrange,
                          ),
                          SizedBox(width: 1.2.w),
                          Text(
                            (() {
                              final parts = item.reminderTime!.split(':');
                              if (parts.length == 2) {
                                final h = int.tryParse(parts[0]) ?? 0;
                                final m = int.tryParse(parts[1]) ?? 0;
                                final timeOfDay = TimeOfDay(hour: h, minute: m);
                                return timeOfDay.format(context);
                              }
                              return item.reminderTime!;
                            })(),
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w800,
                              color: kBrandOrange,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(width: 3.w),
            // Round, matching the meal ticks on the coach-plan screen. It was
            // a rounded square here and a circle there, for the same action.
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 7.5.w,
              height: 7.5.w,
              decoration: BoxDecoration(
                color: isDone ? _kGreen : Colors.white,
                shape: BoxShape.circle,
                border: isDone
                    ? null
                    : Border.all(color: NexusPalette.line, width: 2),
              ),
              alignment: Alignment.center,
              child: isDone
                  ? AppGlyph(PhosphorIconsDuotone.check, color: Colors.white, size: 15.sp)
                  : null,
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
  final _emojiCtrl = TextEditingController();
  SupplementTiming _timing = SupplementTiming.morning;
  TimeOfDay? _reminderTime;

  final List<String> _presetEmojis = ['💊', '🌅', '🟡', '⚡', '☕', '🥛', '🌙', '💤', '🍃', '🥑', '💪', '🔥'];

  @override
  void initState() {
    super.initState();
    if (widget.initialItem != null) {
      _nameCtrl.text = widget.initialItem!.name;
      _detailsCtrl.text = widget.initialItem!.details;
      _emojiCtrl.text = widget.initialItem!.emoji;
      _timing = widget.initialItem!.timing;
      
      if (widget.initialItem!.reminderTime != null && widget.initialItem!.reminderTime!.isNotEmpty) {
        final parts = widget.initialItem!.reminderTime!.split(':');
        if (parts.length == 2) {
          final h = int.tryParse(parts[0]);
          final m = int.tryParse(parts[1]);
          if (h != null && m != null) {
            _reminderTime = TimeOfDay(hour: h, minute: m);
          }
        }
      }
    } else {
      _emojiCtrl.text = '💊';
    }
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
      emoji: _emojiCtrl.text.trim().isEmpty ? '💊' : _emojiCtrl.text.trim(),
      iconBgColor: widget.initialItem?.iconBgColor ?? 0xFFE8F5FF,
      reminderTime: formattedTime,
    );
    
    widget.onSave(item);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final inputBg = isDark ? const Color(0xFF000000) : _kFill;
    final textColor = isDark ? Colors.white : _kInk;
    const subTextColor = _kMuted;
    final cardBg = isDark ? const Color(0xFF2C2C2E) : _kFill;
    final borderColor = isDark ? const Color(0xFF38383A) : const Color(0xFFE5E5EA);
    // Renamed in spirit, not in name: the accent is the brand orange now, in
    // both themes. Every focus ring, chip outline and button in this sheet
    // used iOS system blue.
    const activeBlue = kBrandOrange;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            2.h,
        left: 5.w, right: 5.w, top: 3.h,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.initialItem == null ? 'add_supplement'.tr(context) : 'edit_supplement'.tr(context),
                  style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w800, color: textColor),
                ),
                if (widget.onDelete != null)
                  GestureDetector(
                    onTap: () {
                      widget.onDelete!();
                      Navigator.pop(context);
                    },
                    child: AppGlyph(PhosphorIconsDuotone.trash, color: NexusPalette.bad, size: 20.sp),
                  ),
              ],
            ),
            SizedBox(height: 3.h),

            TextField(
              controller: _nameCtrl,
              style: TextStyle(color: textColor, fontSize: 14.sp),
              decoration: InputDecoration(
                filled: true,
                fillColor: inputBg,
                labelText: 'supplement_name'.tr(context),
                labelStyle: TextStyle(color: subTextColor, fontSize: 12.5.sp),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.5.w),
                  borderSide: BorderSide(color: borderColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.5.w),
                  borderSide: const BorderSide(color: activeBlue, width: 1.5),
                ),
              ),
            ),
            SizedBox(height: 2.h),

            TextField(
              controller: _detailsCtrl,
              style: TextStyle(color: textColor, fontSize: 14.sp),
              decoration: InputDecoration(
                filled: true,
                fillColor: inputBg,
                labelText: 'dosage_details'.tr(context),
                labelStyle: TextStyle(color: subTextColor, fontSize: 12.5.sp),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.5.w),
                  borderSide: BorderSide(color: borderColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.5.w),
                  borderSide: const BorderSide(color: activeBlue, width: 1.5),
                ),
              ),
            ),
            SizedBox(height: 2.h),

            DropdownButtonFormField<SupplementTiming>(
              initialValue: _timing,
              isExpanded: true,
              dropdownColor: isDark ? const Color(0xFF1C1C1E) : Colors.white,
              style: TextStyle(color: textColor, fontSize: 14.sp),
              decoration: InputDecoration(
                filled: true,
                fillColor: inputBg,
                labelText: 'timing'.tr(context),
                labelStyle: TextStyle(color: subTextColor, fontSize: 12.5.sp),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.5.w),
                  borderSide: BorderSide(color: borderColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.5.w),
                  borderSide: const BorderSide(color: activeBlue, width: 1.5),
                ),
              ),
              items: SupplementTiming.values.map((t) => DropdownMenuItem(
                value: t,
                child: Text(t.translationKey.tr(context), style: TextStyle(color: textColor, fontSize: 14.sp)),
              )).toList(),
              onChanged: (val) {
                if (val != null) setState(() => _timing = val);
              },
            ),
            SizedBox(height: 2.h),

            // Reminder Time Section
            Text('reminder_time'.tr(context), style: TextStyle(fontSize: 12.5.sp, color: subTextColor)),
            SizedBox(height: 1.h),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
                    decoration: BoxDecoration(
                      border: Border.all(color: borderColor),
                      borderRadius: BorderRadius.circular(3.5.w),
                      color: inputBg,
                    ),
                    child: Text(
                      _reminderTime == null ? '-- : --' : _reminderTime!.format(context),
                      style: TextStyle(fontSize: 14.sp, color: _reminderTime == null ? subTextColor : textColor),
                    ),
                  ),
                ),
                SizedBox(width: 2.w),
                ElevatedButton(
                  onPressed: () async {
                    final time = await showTimePicker(
                      context: context,
                      initialTime: _reminderTime ?? TimeOfDay.now(),
                    );
                    if (time != null) {
                      setState(() => _reminderTime = time);
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: activeBlue,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(99)),
                    padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.5.h),
                  ),
                  child: Text('set_time'.tr(context), style: TextStyle(color: Colors.white, fontSize: 12.5.sp, fontWeight: FontWeight.bold)),
                ),
                if (_reminderTime != null) ...[
                  SizedBox(width: 2.w),
                  IconButton(
                    onPressed: () => setState(() => _reminderTime = null),
                    icon: AppGlyph(PhosphorIconsDuotone.x, color: NexusPalette.bad, size: 20.sp),
                    tooltip: 'clear'.tr(context),
                  ),
                ]
              ],
            ),
            SizedBox(height: 3.h),

            Text('select_or_type_emoji'.tr(context), style: TextStyle(fontSize: 12.5.sp, color: subTextColor)),
            SizedBox(height: 1.h),
            
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: _presetEmojis.map((e) {
                final isSelected = _emojiCtrl.text == e;
                return GestureDetector(
                  onTap: () => setState(() => _emojiCtrl.text = e),
                  child: Container(
                    padding: EdgeInsets.all(2.w),
                    decoration: BoxDecoration(
                      color: isSelected 
                          ? activeBlue.withValues(alpha: isDark ? 0.2 : 0.12) 
                          : cardBg,
                      borderRadius: BorderRadius.circular(3.w),
                      border: Border.all(
                        color: isSelected ? activeBlue : Colors.transparent,
                        width: 1.6,
                      ),
                    ),
                    child: Text(e, style: TextStyle(fontSize: 19.sp)),
                  ),
                );
              }).toList(),
            ),
            SizedBox(height: 2.h),

            TextField(
              controller: _emojiCtrl,
              style: TextStyle(color: textColor, fontSize: 14.sp),
              decoration: InputDecoration(
                filled: true,
                fillColor: inputBg,
                labelText: 'custom_emoji'.tr(context),
                labelStyle: TextStyle(color: subTextColor, fontSize: 12.5.sp),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.5.w),
                  borderSide: BorderSide(color: borderColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.5.w),
                  borderSide: const BorderSide(color: activeBlue, width: 1.5),
                ),
              ),
              onChanged: (val) => setState(() {}),
            ),
            SizedBox(height: 2.h),

            SizedBox(
              width: double.infinity,
              height: 6.h,
              child: ElevatedButton(
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: activeBlue,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99)),
                ),
                child: Text('save'.tr(context), style: TextStyle(color: Colors.white, fontSize: 14.sp, fontWeight: FontWeight.bold)),
              ),
            ),
            SizedBox(height: MediaQuery.of(context).padding.bottom + 4.h),
          ],
        ),
      ),
    );
  }
}

