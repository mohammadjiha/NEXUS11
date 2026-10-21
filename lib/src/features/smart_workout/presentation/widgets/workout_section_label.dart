import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';

/// A group title on the workout tab («خطتك», «أدوات الصالة») — the cards
/// under it read as one group instead of a stack of equals.
class WorkoutSectionLabel extends StatelessWidget {
  const WorkoutSectionLabel(this.title, {super.key, this.trailing});

  final String title;

  /// A quiet number at the end ("19 / 96").
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 1.2.h, 5.w, 1.2.h),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16.5.sp,
                fontWeight: FontWeight.w900,
                color: Ax.ink,
                letterSpacing: -0.3,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w800,
                color: Ax.muted,
              ),
            ),
        ],
      ),
    );
  }
}
