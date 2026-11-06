import 'package:flutter/material.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';

/// Quick post-activity review sheet: 1-5 rating + free-text note.
/// Returns `{'rating': int, 'review': String}` or null if skipped.
/// The result is stored under aiTracking/* and fed into the next AI analysis
/// so the plan/meals adjust to what the player actually reported.
Future<Map<String, dynamic>?> showAiReviewSheet(
  BuildContext context, {
  required String title,
}) {
  const ink = Hp.ink;
  const gray = Hp.muted;
  const accent = Color(0xFF8E2DE2);

  int rating = 0;
  final controller = TextEditingController();

  return showModalBottomSheet<Map<String, dynamic>?>(useSafeArea: true, 
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
    ),
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          return Padding(
            padding: EdgeInsets.only(
              left: 5.w,
              right: 5.w,
              top: 3.h,
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom +
                  MediaQuery.of(sheetContext).viewPadding.bottom +
                  2.h,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 17.sp,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                SizedBox(height: 2.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(5, (i) {
                    final value = i + 1;
                    final selected = rating >= value;
                    return GestureDetector(
                      onTap: () => setSheetState(() => rating = value),
                      child: Container(
                        width: 13.w,
                        height: 13.w,
                        decoration: BoxDecoration(
                          color: selected
                              ? accent
                              : gray.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            '$value',
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w800,
                              color: selected ? Colors.white : gray,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                SizedBox(height: 0.8.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('ai_rating_bad'.tr(sheetContext),
                        style: TextStyle(fontSize: 11.5.sp, color: gray)),
                    Text('ai_rating_great'.tr(sheetContext),
                        style: TextStyle(fontSize: 11.5.sp, color: gray)),
                  ],
                ),
                SizedBox(height: 2.h),
                TextField(
                  controller: controller,
                  maxLines: 3,
                  maxLength: 300,
                  style: TextStyle(fontSize: 13.5.sp, color: ink),
                  decoration: InputDecoration(
                    hintText: 'ai_review_hint'.tr(sheetContext),
                    hintStyle: TextStyle(fontSize: 12.5.sp, color: gray),
                    filled: true,
                    fillColor: Hp.fill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(3.w),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                SizedBox(height: 1.5.h),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: gray,
                          side: BorderSide(
                              color: gray.withValues(alpha: 0.4)),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(3.w)),
                          padding: EdgeInsets.symmetric(vertical: 1.4.h),
                        ),
                        child: Text(
                          'ai_review_skip'.tr(sheetContext),
                          style: TextStyle(
                              fontSize: 13.sp, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(sheetContext, {
                          'rating': rating,
                          'review': controller.text.trim(),
                        }),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(3.w)),
                          padding: EdgeInsets.symmetric(vertical: 1.4.h),
                        ),
                        child: Text(
                          'ai_review_submit'.tr(sheetContext),
                          style: TextStyle(
                              fontSize: 13.sp, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );
}
