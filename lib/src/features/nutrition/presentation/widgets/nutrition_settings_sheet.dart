import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/pressable.dart';

class NutritionSettingsSheet {
  static void show(
    BuildContext context,
    NavigatorState navigator, {
    String? playerUid,
    String? playerName,
    String? assignedCoachUid,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final currentPath = prefs.getString('nutrition_last_flow_path');

    if (!context.mounted) return;

    unawaited(showModalBottomSheet(
      useSafeArea: true,
      // On the ROOT navigator. The nutrition tab runs its own nested
      // navigator, and a sheet opened there was drawn UNDER the app's
      // floating tab bar — which covered its last option (the 12.h of
      // bottom padding below was a workaround for exactly that). Every pop
      // in this sheet uses the sheet's own context, so it closes the same.
      useRootNavigator: true,
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _buildSheet(
        ctx,
        currentPath,
        navigator,
        playerUid: playerUid,
        playerName: playerName,
        assignedCoachUid: assignedCoachUid,
      ),
    ));
  }

  static Widget _buildSheet(
    BuildContext context,
    String? currentPath,
    NavigatorState navigator, {
    String? playerUid,
    String? playerName,
    String? assignedCoachUid,
  }) {
    final hasPlanOption = currentPath == '/build_own' ||
        currentPath == '/templates' ||
        currentPath == '/ai_coach' ||
        currentPath == '/coach_plan';
    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(NxRadius.sheet),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          NxSpace.lg,
          NxSpace.sm,
          NxSpace.lg,
          NxSpace.lg,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          // Drag handle
          Center(
            child: Container(
              width: 12.w,
              height: 1.w,
              decoration: BoxDecoration(
                color: Hp.line,
                borderRadius: BorderRadius.circular(1.w),
              ),
            ),
          ),
          SizedBox(height: NxSpace.lg),
          // Start-aligned like every other sheet in the app, not centred.
          Text('plan_settings'.tr(context), style: Hp.display),
          SizedBox(height: NxSpace.xxs),
          Text('what_would_you_like_to_change'.tr(context), style: Hp.caption),
          SizedBox(height: NxSpace.lg),

          if (currentPath == '/build_own') ...[
            _buildOption(
              context,
              icon: PhosphorIconsDuotone.notePencil,
              title: 'edit_goal_macros'.tr(context),
              subtitle: 'edit_goal_macros_desc'.tr(context),
              color: Hp.blueText,
              onTap: () {
                Navigator.pop(context);
                navigator.pushNamedAndRemoveUntil('/build_own', (route) => route.settings.name == '/', arguments: true);
              },
            ),
          ] else if (currentPath == '/templates') ...[
            _buildOption(
              context,
              icon: PhosphorIconsDuotone.listBullets,
              title: 'change_template'.tr(context),
              subtitle: 'change_template_desc'.tr(context),
              color: Hp.blueText,
              onTap: () {
                Navigator.pop(context);
                navigator.popUntil((route) => route.settings.name == '/templates');
              },
            ),
          ] else if (currentPath == '/ai_coach' || currentPath == '/coach_plan') ...[
             _buildOption(
              context,
              icon: PhosphorIconsDuotone.arrowClockwise,
              title: 'request_new_plan'.tr(context),
              subtitle: 'request_new_plan_desc'.tr(context),
              color: Hp.blueText,
              onTap: () async {
                Navigator.pop(context);
                // Send notification to coach if player has one
                if (playerUid != null &&
                    assignedCoachUid != null &&
                    assignedCoachUid.isNotEmpty) {
                  try {
                    await FirebaseFirestore.instance
                        .collection('users')
                        .doc(assignedCoachUid)
                        .collection('notifications')
                        .add({
                      'type': 'nutrition_plan_request',
                      'title': '🍽️ New Nutrition Plan Request',
                      'body': '${playerName ?? 'A player'} is requesting a new nutrition plan.',
                      'senderId': playerUid,
                      'senderName': playerName ?? '',
                      'read': false,
                      'createdAt': FieldValue.serverTimestamp(),
                    });
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('request_sent_to_coach'.tr(context)),
                          backgroundColor: Hp.goodText,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  } catch (e, st) {
                    reportSilentError(e, st, 'nutrition.settings.requestPlan');
                  }
                }
              },
            ),
          ],
          
          // The divider only separates something from something. With no
          // plan option for the current path it used to sit under an empty
          // gap, above the one remaining (destructive) row.
          if (hasPlanOption) ...[
            SizedBox(height: NxSpace.md),
            Row(
              children: [
                const Expanded(child: Divider(height: 1, color: Hp.line)),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: NxSpace.xs),
                  child: Text(
                    L.t('Start over', 'البداية من جديد'),
                    style: Hp.caption,
                  ),
                ),
                const Expanded(child: Divider(height: 1, color: Hp.line)),
              ],
            ),
            SizedBox(height: NxSpace.md),
          ],

          _buildOption(
            context,
            icon: PhosphorIconsDuotone.warning,
            title: 'change_entire_strategy'.tr(context),
            subtitle: 'change_entire_strategy_desc'.tr(context),
            color: Hp.danger,
            isDestructive: true,
            onTap: () async {
              // Show confirmation dialog before deleting
              _showConfirmDelete(context, navigator);
            },
          ),
          SizedBox(height: 2.h),
        ],
          ),
        ),
      ),
    );
  }

  static Widget _buildOption(
    BuildContext context, {
    required DuoIcon icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
    bool isDestructive = false,
  }) {
    // The destructive row is quiet until it matters: an outline and red
    // words, not a filled pink block. A pink block was the loudest thing on
    // the sheet — for the one option a player should think twice about.
    final fg = isDestructive ? Hp.danger : Hp.ink;
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(NxSpace.md),
        decoration: BoxDecoration(
          color: isDestructive ? Colors.white : Hp.fill,
          borderRadius: NxRadius.lgAll,
          border: isDestructive
              ? Border.all(color: Hp.danger.withValues(alpha: 0.35))
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 11.w,
              height: 11.w,
              decoration: BoxDecoration(
                color: isDestructive ? Hp.dangerBg : Colors.white,
                shape: BoxShape.circle,
              ),
              child: AppGlyph(icon, color: color, size: NxIconSize.md),
            ),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Hp.heading.copyWith(color: fg)),
                  SizedBox(height: NxSpace.xxs * 0.5),
                  Text(
                    subtitle,
                    style: Hp.caption.copyWith(
                      color: isDestructive
                          ? Hp.danger.withValues(alpha: 0.85)
                          : Hp.muted,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: NxSpace.xs),
            AppGlyph(
              PhosphorIconsDuotone.caretRight, matchTextDirection: true,
              color: isDestructive ? Hp.danger : Hp.faint,
              size: NxIconSize.xs * 0.8,
            ),
          ],
        ),
      ),
    );
  }

  static void _showConfirmDelete(BuildContext context, NavigatorState navigator) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: NxRadius.lgAll),
        title: Row(
          children: [
            AppGlyph(PhosphorIconsDuotone.warning, color: Hp.danger, size: 20.sp),
            SizedBox(width: 2.w),
            Text('warning'.tr(context), style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: Hp.danger)),
          ],
        ),
        content: Text(
          'changing_strategy_warning'.tr(context),
          style: TextStyle(fontSize: 14.sp, color: Hp.muted, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('cancel'.tr(context), style: TextStyle(color: Hp.muted, fontSize: 14.sp)),
          ),
          TextButton(
            onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.remove('nutrition_last_flow_path');
              await prefs.remove('nutrition_active_template_json');
              await prefs.remove('nutrition_plan_start_date');
              await prefs.remove('custom_meal_plan');
              await prefs.remove('ai_coach_plan');
              
              // Find and remove all custom_meal_times_ keys
              final keys = prefs.getKeys().where((k) => k.startsWith('custom_meal_times_')).toList();
              for (String k in keys) {
                await prefs.remove(k);
              }
              
              if (!ctx.mounted) return;
              Navigator.pop(ctx); // pop dialog
              Navigator.pop(context); // pop bottom sheet
              navigator.popUntil((route) => route.settings.name == '/');
            },
            child: Text('change_strategy'.tr(context), style: TextStyle(color: Hp.danger, fontSize: 14.sp, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}
