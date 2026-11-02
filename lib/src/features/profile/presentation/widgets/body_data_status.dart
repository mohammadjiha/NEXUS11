import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../user/models/user_model.dart';
import '../../data/body_data.dart';

/// The state of a player's body data, from the users/{uid} copy the staff
/// screens already hold.
BodyDataState bodyDataStateOfModel(UserModel u) => bodyDataState(
      missing: missingBodyEssentials(
        weight: u.weight ?? 0,
        height: u.height ?? 0,
        goal: u.goal ?? '',
        gender: u.gender ?? '',
        hasBirth: u.dateOfBirth != null,
      ),
      confirmedAt: u.bodyConfirmedAt,
    );

/// A small pill for the coach / admin / super-admin player lists: «بيانات
/// ناقصة» in red, «ما أكّد من 45 يوم» in amber, nothing when it is fine.
class BodyDataStatusPill extends StatelessWidget {
  const BodyDataStatusPill({super.key, required this.player});

  final UserModel player;

  @override
  Widget build(BuildContext context) {
    final state = bodyDataStateOfModel(player);
    if (state == BodyDataState.ok) return const SizedBox.shrink();
    final missing = state == BodyDataState.missing;
    final at = player.bodyConfirmedAt;
    final text = missing
        ? L.t('Body data missing', 'بيانات ناقصة')
        : at == null
            ? L.t('Never confirmed', 'ما أكّد بياناته')
            : L.t('Not confirmed for ${DateTime.now().difference(at).inDays} days',
                'ما أكّد من ${DateTime.now().difference(at).inDays} يوم');
    final fg = missing ? Ax.danger : Ax.warn;
    final bg = missing ? Ax.dangerBg : Ax.warnBg;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.35.h),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppGlyph(missing ? PhosphorIconsDuotone.warningCircle : PhosphorIconsDuotone.clock,
              size: 11.5.sp, color: fg),
          SizedBox(width: 1.w),
          Text(text,
              style: TextStyle(fontSize: 11.5.sp, fontWeight: FontWeight.w800, color: fg)),
        ],
      ),
    );
  }
}

/// For a player's own page on the staff side: the goal and level in the
/// shared words, and when the numbers were last confirmed.
class BodyDataSummaryRow extends StatelessWidget {
  const BodyDataSummaryRow({super.key, required this.player, this.onDark = false});

  final UserModel player;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final state = bodyDataStateOfModel(player);
    final fg = onDark ? Colors.white : Ax.ink;
    final muted = onDark ? Ax.onHeroMuted : Ax.muted;
    final confirmed = bodyConfirmedText(player.bodyConfirmedAt);
    return Wrap(
      spacing: 2.w,
      runSpacing: 0.6.h,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '${bodyGoalLabel(player.goal)} · ${bodyLevelLabel(player.fitnessLevel)}',
          style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800, color: fg),
        ),
        Text('· $confirmed', style: TextStyle(fontSize: 12.5.sp, color: muted)),
        if (state != BodyDataState.ok) BodyDataStatusPill(player: player),
      ],
    );
  }
}
