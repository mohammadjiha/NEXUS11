import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/widgets/app_icon.dart';
import '../../core/design/home_palette.dart';
import '../../core/units/weight_unit.dart';
import '../../core/widgets/app_snackbar.dart';
import '../../core/widgets/skeleton.dart';
import '../auth/data/auth_repository.dart';
import '../user/models/user_model.dart';
import 'gym_location_picker_screen.dart';
import 'spot_chat_screen.dart';
import 'spotter_service.dart';

part 'spotter_widgets/spot_availability_card.dart';
part 'spotter_widgets/spot_request_sheet_state.dart';

/// Opened from a notification: /spot_request?id=…
class SpotRequestScreen extends ConsumerWidget {
  const SpotRequestScreen({super.key, required this.requestId});
  final String requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final async = ref.watch(spotRequestProvider(requestId));
    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Hp.ink),
        title: Text(
          L.t('Spot request', 'طلب مساندة'),
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
          ),
        ),
      ),
      body: async.when(
        loading: () =>
            const SkeletonListPage(),
        error: (e, _) => Center(
          child: Text(
            L.t('Could not open this request.', 'ما قدرنا نفتح الطلب.'),
            style: Hp.caption,
          ),
        ),
        data: (r) => r == null
            ? Center(
                child: Text(
                  L.t('This request no longer exists.', 'الطلب مش موجود.'),
                  style: Hp.caption,
                ),
              )
            : ListView(
                padding: EdgeInsets.all(5.w),
                children: [
                  Container(
                    padding: EdgeInsets.all(4.5.w),
                    decoration: Hp.card,
                    child: SpotRequestBody(
                      request: r,
                      me: me,
                      onClose: () => Navigator.of(context).maybePop(),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
