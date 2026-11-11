import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/utils/intl_formatter.dart';
import '../../../../core/utils/report_error.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../../profile/providers/body_metrics_provider.dart';
import '../../../smart_workout/models/routine_model.dart';
import '../../../smart_workout/providers/coach_plan_provider.dart';
import '../../../smart_workout/providers/split_setup_provider.dart';
import '../../../smart_workout/providers/workout_history_provider.dart';
import '../../../user/models/user_model.dart';
import '../../data/coach_repository.dart';
import '../../providers/coach_monitoring_provider.dart';

part 'coach_monitoring_screen/topbar.dart';
part 'coach_monitoring_screen/workout_day_scroller.dart';
part 'coach_monitoring_screen/nut_hero.dart';
part 'coach_monitoring_screen/et_set.dart';

class CoachMonitoringScreen extends ConsumerStatefulWidget {
  final UserModel? player;

  const CoachMonitoringScreen({super.key, this.player});

  @override
  ConsumerState<CoachMonitoringScreen> createState() =>
      _CoachMonitoringScreenState();
}

class _CoachMonitoringScreenState extends ConsumerState<CoachMonitoringScreen> {
  int _currentTab = 0;
  final Set<TextEditingController> _sendingFeedback = {};

  String _fbTypeSelected = '💬 General';

  String _wfTypeSelected = '✅ Good form';

  String _nfTypeSelected = '🍗 Add protein';

  DateTime _selectedWorkoutDate = DateTime.now();

  final TextEditingController _feedbackController = TextEditingController();

  final TextEditingController _workoutFeedbackController =
      TextEditingController();

  final TextEditingController _nutritionFeedbackController =
      TextEditingController();

  @override
  void dispose() {
    _feedbackController.dispose();
    _workoutFeedbackController.dispose();
    _nutritionFeedbackController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(weightUnitProvider); // redraw when kg|lb flips
    final player = widget.player;
    if (player == null) {
      return Scaffold(
        body: Center(child: Text('player_not_found'.tr(context))),
      );
    }

    final historyAsync = ref.watch(playerWorkoutHistoryProvider(player.uid));
    final metricsAsync = ref.watch(playerBodyMetricsProvider(player.uid));
    final routinesAsync = ref.watch(playerRoutineProvider(player.uid));
    final nutritionAsync = ref.watch(
      playerNutritionHistoryProvider(player.uid),
    );
    final planAsync = ref.watch(playerGeneratedPlanProvider(player.uid));
    final splitAsync = ref.watch(playerSplitSetupProvider(player.uid));

    return Scaffold(
      backgroundColor: Hp.ground,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopbar(player, context),
            _buildTabs(),
            // firestore.rules (canReadPlayerHealth): the training log holds
            // pain and illness answers, so only the player's assigned coach
            // and the club's owner/admin read it. Say so, instead of an
            // empty history that looks like no training.
            if (historyAsync.error.toString().contains('permission-denied'))
              Container(
                width: double.infinity,
                margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
                padding: EdgeInsets.all(3.w),
                decoration: BoxDecoration(
                  color: Hp.warnBg,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: Text(
                  L.t(
                    "This player isn't assigned to you. Their training log and pain answers are visible to their own coach and the club's management only.",
                    'هذا اللاعب مش مسند إلك. سجل تمارينه وإجابات الألم بيشوفها كوتشه المسؤول وإدارة النادي بس.',
                  ),
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.ink,
                    height: 1.4,
                  ),
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.only(bottom: 10.h),
                child: _buildCurrentTab(
                  player,
                  historyAsync,
                  metricsAsync,
                  routinesAsync,
                  nutritionAsync,
                  planAsync,
                  splitAsync,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
