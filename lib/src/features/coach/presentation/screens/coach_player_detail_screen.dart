import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:nexus/src/features/payment/commission_payment_dialog.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/utils/intl_formatter.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../core/widgets/whatsapp_dues_button.dart';
import '../../../admin/data/admin_repository.dart' hide PaymentRecord;
import '../../../auth/data/auth_repository.dart';
import '../../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../journey/journey_widgets.dart';
import '../../../nutrition/data/daily_meal_tracking_repository.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../profile/presentation/widgets/body_data_status.dart';
import '../../../progress_mirror/mirror_home_screen.dart';
import '../../../progress_report/progress_report_screen.dart';
import '../../../smart_workout/presentation/widgets/plan_suggestions_panel.dart';
import '../../../smart_workout/presentation/widgets/player_health_panel.dart';
import '../../../smart_workout/providers/coach_plan_provider.dart';
import '../../../smart_workout/providers/split_setup_provider.dart';
import '../../../smart_workout/providers/workout_history_provider.dart';
import '../../../user/models/user_model.dart';
import '../../../wearables/providers/wearables_provider.dart';
import '../../data/coach_repository.dart';
import '../../models/payment_record.dart';
import '../../providers/coach_monitoring_provider.dart';
import '../widgets/coach_player_workouts_panel.dart';
import 'coach_player_nutrition_detail_screen.dart';
import 'coach_workout_builder_screen.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'coach_player_detail_screen/coach_plan_tab.dart';
part 'coach_player_detail_screen/edit_plan_sheet.dart';
part 'coach_player_detail_screen/push_workout_template_sheet.dart';
part 'coach_player_detail_screen/renew_subscription_sheet.dart';
part 'coach_player_detail_screen/current_player.dart';
part 'coach_player_detail_screen/schedule_session_flow.dart';
part 'coach_player_detail_screen/body_tab.dart';
part 'coach_player_detail_screen/delete_payment_record.dart';
part 'coach_player_detail_screen/coach_plan_tab/content.dart';
part 'coach_player_detail_screen/coach_plan_tab/config_row.dart';
part 'coach_player_detail_screen/coach_plan_tab/coach_plan_tab.dart';

class CoachPlayerDetailScreen extends ConsumerStatefulWidget {
  final UserModel? player;
  final String? playerName;

  const CoachPlayerDetailScreen({super.key, this.player, this.playerName});

  @override
  ConsumerState<CoachPlayerDetailScreen> createState() =>
      _CoachPlayerDetailScreenState();
}

class _CoachPlayerDetailScreenState
    extends ConsumerState<CoachPlayerDetailScreen> {
  int _currentTab = 0;

  bool _resettingPassword = false;

  @override
  Widget build(BuildContext context) {
    final player = _currentPlayer();
    if (player == null) {
      return const Scaffold(
        backgroundColor: Hp.ground,
        body: Center(child: CircularProgressIndicator(color: Hp.orange)),
      );
    }

    // The header (who, status, the tab bar) stays put; only the tab's
    // content scrolls under it.
    return Scaffold(
      backgroundColor: Hp.ground,
      body: Column(
        children: [
          _buildTopbar(player),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.only(top: NxSpace.xs),
              child: _buildCurrentTab(player),
            ),
          ),
        ],
      ),
    );
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
