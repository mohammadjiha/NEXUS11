part of '../ai_coach_plan_screen.dart';

extension _AiCoachPlanScreenFoodItem on AiCoachPlanScreen {
  Widget _buildFoodItem({required AIPlanFood food, required Color color, required VoidCallback onToggle}) {
    final eaten = food.isEaten;
    final name = food.name;
    final macros = food.macros;
    final cal = '${food.calories}';
    return InkWell(
      onTap: onToggle,
      child: Container(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.5.h),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Hp.line, width: 0.5))),
      child: Opacity(
      opacity: eaten ? 0.55 : 1,
      child: Row(
        children: [
          _tickBox(checked: eaten, color: color, onTap: onToggle),
          SizedBox(width: 3.w),
          Text(food.emoji, style: TextStyle(fontSize: 22.sp)),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.ink,
                    decoration: eaten ? TextDecoration.lineThrough : null,
                    decorationColor: Hp.muted,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 0.2.h),
                Text(
                  macros,
                  style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(width: 2.w),
          Text(
            '$cal kcal',
            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
      ),
      ),
    );
  }
}
