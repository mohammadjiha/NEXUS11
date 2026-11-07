import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../gym/models/exercise_model.dart';
import '../../../machines/data/machines_repository.dart';
import '../../../machines/models/machine_models.dart';
import '../../../machines/presentation/gym_machines_screen.dart'
    show machineTypeName;
import '../../../machines/services/machine_matching.dart';
import '../../../smart_workout/models/routine_model.dart';
import '../../../smart_workout/presentation/screens/gym_training_screen.dart'
    show pickLibraryExercises;
import '../../../smart_workout/presentation/widgets/exercise_video_sheet.dart';
import '../../../smart_workout/presentation/widgets/machine_info_sheet.dart';
import '../../../smart_workout/providers/coach_plan_provider.dart';
import '../../../smart_workout/providers/gym_training_provider.dart';
import '../../../smart_workout/providers/split_setup_provider.dart' show WorkoutDay;
import '../../../smart_workout/services/workout_plan_engine.dart';
import '../../../user/models/user_model.dart';
import '../../providers/coach_monitoring_provider.dart';

part 'coach_workout_builder_screen/is_ar.dart';
part 'coach_workout_builder_screen/exercise_row.dart';
part 'coach_workout_builder_screen/exercise_picker_sheet.dart';

/// Lets a coach author the workout a player will see on a given weekday.
/// Starts from the player's auto-generated routine (or the existing coach
/// routine) and the coach edits it, then saves it to the player's coach plan.
class CoachWorkoutBuilderScreen extends ConsumerStatefulWidget {
  final UserModel? player; // null in template mode
  final String dayName; // 'MON'..'SUN'

  // Template mode: seed the editor from [initialRoutine] and persist via
  // [onSaveRoutine] (which updates the template + propagates to assigned
  // players) instead of reading/writing one specific player's coach plan.
  final RoutineModel? initialRoutine;
  final Future<void> Function(RoutineModel routine)? onSaveRoutine;
  final String? titleText;

  const CoachWorkoutBuilderScreen({
    super.key,
    required this.player,
    required this.dayName,
  })  : initialRoutine = null,
        onSaveRoutine = null,
        titleText = null;

  /// Template mode — edit a template's day and save via [onSaveRoutine].
  const CoachWorkoutBuilderScreen.forTemplate({
    super.key,
    required this.dayName,
    required this.initialRoutine,
    required this.onSaveRoutine,
    required this.titleText,
  }) : player = null;

  @override
  ConsumerState<CoachWorkoutBuilderScreen> createState() =>
      _CoachWorkoutBuilderScreenState();
}

class _CoachWorkoutBuilderScreenState
    extends ConsumerState<CoachWorkoutBuilderScreen> {
  List<RoutineExercise>? _exercises; // null until seeded

  final _nameCtrl = TextEditingController();

  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(weightUnitProvider); // redraw when kg|lb flips
    // Kept loaded for the machine check on save (NEXUS Scan).
    ref.watch(gymMachinesProvider);
    ref.watch(machineTypesProvider);
    ref.watch(gymAlternativesProvider);
    _seedIfNeeded();
    if (_exercises == null) {
      return const Scaffold(
        backgroundColor: Hp.ground,
        body: Center(
          child: CircularProgressIndicator(color: Hp.ink),
        ),
      );
    }
    final list = _exercises ?? [];
    final name = widget.player != null
        ? '${widget.player!.firstName ?? ''} ${widget.player!.lastName ?? ''}'
            .trim()
        : '';

    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(
          widget.titleText ??
              '${_isAr ? 'خطة' : 'Plan'}: $name · ${widget.dayName}',
          style: Hp.title,
        ),
        iconTheme: const IconThemeData(color: Hp.ink),
        actions: const [
          Center(child: WeightUnitToggle()),
          SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.all(NxSpace.gutter),
        children: [
          Text(
            _isAr ? '1 · اسم التمرين (يشوفه اللاعب)' : '1 · Workout name (player sees this)',
            style: Hp.heading,
          ),
          SizedBox(height: 1.h),
          TextField(
            controller: _nameCtrl,
            style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              hintText: _isAr ? 'مثال: Push Day A' : 'e.g. Push Day A',
              hintStyle: TextStyle(
                  fontSize: 14.sp, color: Hp.faint),
              filled: true,
              fillColor: Colors.white,
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
              border: OutlineInputBorder(
                borderRadius: NxRadius.mdAll,
                borderSide: const BorderSide(color: Hp.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: NxRadius.mdAll,
                borderSide: const BorderSide(color: Hp.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: NxRadius.mdAll,
                borderSide: const BorderSide(color: Hp.orange, width: 1.5),
              ),
            ),
          ),
          SizedBox(height: NxSpace.lg),
          // Step 2 — what the list below is, and how to reorder it.
          Row(
            children: [
              Expanded(
                child: Text(
                  _isAr ? '2 · التمارين (${list.length})' : '2 · Exercises (${list.length})',
                  style: Hp.heading,
                ),
              ),
              if (list.length > 1)
                Text(
                  _isAr ? 'اسحب ⠿ لتغيير الترتيب' : 'Drag ⠿ to reorder',
                  style: Hp.caption,
                ),
            ],
          ),
          SizedBox(height: NxSpace.xs),
          if (list.isEmpty)
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(NxSpace.lg),
              margin: EdgeInsets.only(bottom: NxSpace.xs),
              decoration: Hp.card,
              child: Text(
                _isAr
                    ? 'لسا ما في تمارين. اكبس «أضف تمرين» تحت واختار من المكتبة.'
                    : 'No exercises yet. Tap «Add exercise» below and pick from the library.',
                textAlign: TextAlign.center,
                style: Hp.caption,
              ),
            ),
          // Drag to reorder. The order of this list IS the order the player
          // trains in, so it has to be changeable without deleting and
          // re-adding — which was the only way before.
          //
          // Nested inside the outer ListView with shrinkWrap + no physics:
          // the page already scrolls, and this section is one part of it,
          // sitting between the name field and the add button. Giving it its
          // own scroll area would mean two scrollers fighting over the same
          // drag.
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: list.length,
            onReorderItem: _reorder,
            itemBuilder: (context, i) => _exerciseRow(i, list[i]),
          ),
          SizedBox(height: 1.h),
          GestureDetector(
            onTap: _addExercise,
            child: Container(
              padding: EdgeInsets.symmetric(vertical: NxSpace.md),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Hp.orangeBg,
                borderRadius: NxRadius.mdAll,
                border: Border.all(color: Hp.orange.withValues(alpha: 0.45), width: 1.5),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppGlyph(PhosphorIconsDuotone.plus, color: Hp.orangeText, size: NxIconSize.md),
                  SizedBox(width: NxSpace.xxs),
                  Text(
                    _isAr ? 'أضف تمرين' : 'Add exercise',
                    style: NxType.body.copyWith(fontWeight: NxType.strong, color: Hp.orangeText),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 2.h),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 3.h),
        child: ElevatedButton(
          onPressed: _saving ? null : _save,
          style: ElevatedButton.styleFrom(
            backgroundColor: Hp.orange,
            disabledBackgroundColor: Hp.fill,
            elevation: 0,
            padding: EdgeInsets.symmetric(vertical: 2.h),
            shape: RoundedRectangleBorder(borderRadius: NxRadius.mdAll),
          ),
          child: _saving
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(color: Hp.ink, strokeWidth: 2))
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AppGlyph(PhosphorIconsDuotone.check, color: Hp.onOrange, size: NxIconSize.md),
                    SizedBox(width: NxSpace.xxs),
                    Text(
                      _isAr ? 'حفظ الخطة' : 'Save plan',
                      style: NxType.body.copyWith(fontWeight: NxType.strong, color: Hp.onOrange),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
