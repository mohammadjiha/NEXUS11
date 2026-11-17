import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../achievements/presentation/achievements_section.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../buddy/presentation/buddy_card.dart';
import '../../../smart_workout/presentation/widgets/plan_questionnaire_widgets.dart'
    show PlanQuestionnaireProfileSection;
import '../../../spotter/spot_chat_screen.dart' show SpotRecordCard;
import '../../../trial/presentation/trial_profile_card.dart';
import '../../data/avatar_catalog.dart';
import '../../data/profile_photo_service.dart';
import '../../providers/body_metrics_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/inbody_ai_service.dart';
import 'avatar_picker_screen.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'profile_screen/top_bar.dart';
part 'profile_screen/stats_tab.dart';
part 'profile_screen/profile_section.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The top of the page is the navy arc (same navy as the home header),
      // so the status bar icons are light.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: SingleChildScrollView(
          child: Column(
            children: [
              _buildHeroSection(context, ref),
              SizedBox(height: NxSpace.lg),
              _buildSegmentTabs(ref),
              SizedBox(height: NxSpace.md),
              _buildTabContent(context, ref),
              SizedBox(height: 12.h), // padding for bottom nav
            ],
          ),
        ),
      ),
    );
  }

  void _showUpdateMetricsBottomSheet(BuildContext context, WidgetRef ref) {
    final currentMetrics = ref.read(bodyMetricsProvider).value ?? const BodyMetrics();
    final weightCtrl = TextEditingController(
      text: currentMetrics.weight.toString(),
    );
    final heightCtrl = TextEditingController(
      text: currentMetrics.height.toString(),
    );
    final fatCtrl = TextEditingController(
      text: currentMetrics.bodyFat.toString(),
    );
    final muscleCtrl = TextEditingController(
      text: currentMetrics.muscleMass.toString(),
    );
    final waistCtrl = TextEditingController(
      text: currentMetrics.waist.toString(),
    );

    // New Fields
    final fatFreeMassCtrl = TextEditingController(
      text: currentMetrics.fatFreeMass.toString(),
    );
    final waterCtrl = TextEditingController(
      text: currentMetrics.water.toString(),
    );
    final bmrCtrl = TextEditingController(text: currentMetrics.bmr.toString());
    final visceralFatCtrl = TextEditingController(
      text: currentMetrics.visceralFat.toString(),
    );
    final metabolicAgeCtrl = TextEditingController(
      text: currentMetrics.metabolicAge.toString(),
    );
    bool isAnalyzing = false;
    String errorMsg = '';

    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            Future<void> handlePickAndScan() async {
              setState(() {
                isAnalyzing = true;
                errorMsg = '';
              });

              try {
                final result = await FilePicker.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: [
                    'jpg',
                    'jpeg',
                    'png',
                    'webp',
                    'pdf',
                    'doc',
                    'docx',
                  ],
                  withData: true,
                );

                final image = result?.files.single;
                if (image != null) {
                  final bytes = image.bytes;
                  if (bytes == null || bytes.isEmpty) {
                    throw Exception('Selected file is empty or cannot be read');
                  }

                  final aiService = ref.read(inbodyAiServiceProvider);
                  final mime = aiService.mimeTypeFor(image.name);

                  final data = await aiService.parseInBodyFile(
                    fileBytes: bytes,
                    mimeType: mime,
                  );

                  setState(() {
                    weightCtrl.text = data['weight'].toString();
                    heightCtrl.text = data['height'].toString();
                    fatCtrl.text = data['bodyFat'].toString();
                    muscleCtrl.text = data['muscleMass'].toString();
                    fatFreeMassCtrl.text = data['fatFreeMass'].toString();
                    waterCtrl.text = data['water'].toString();
                    bmrCtrl.text = data['bmr'].toString();
                    visceralFatCtrl.text = data['visceralFat'].toString();
                    metabolicAgeCtrl.text = data['metabolicAge'].toString();
                  });

                  await ref
                      .read(bodyMetricsProvider.notifier)
                      .updateMetrics(
                        weight: _toDouble(data['weight']),
                        height: _toDouble(data['height']),
                        bodyFat: _toDouble(data['bodyFat']),
                        muscleMass: _toDouble(data['muscleMass']),
                        fatFreeMass: _toDouble(data['fatFreeMass']),
                        water: _toDouble(data['water']),
                        bmr: _toDouble(data['bmr']),
                        visceralFat: _toDouble(data['visceralFat']),
                        metabolicAge: _toDouble(data['metabolicAge']),
                      );
                }
              } catch (e) {
                setState(() => errorMsg = e.toString());
              } finally {
                setState(() => isAnalyzing = false);
              }
            }

            return Container(
              height: 90.h,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
              ),
              padding: EdgeInsets.fromLTRB(
                5.w,
                2.h,
                5.w,
                MediaQuery.of(ctx).viewInsets.bottom +
                    MediaQuery.of(ctx).viewPadding.bottom +
                    2.h,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 12.w,
                      height: 0.6.h,
                      decoration: BoxDecoration(
                        color: Hp.line,
                        borderRadius: BorderRadius.circular(1.w),
                      ),
                    ),
                  ),
                  SizedBox(height: 3.h),
                  Text(
                    'update_body_metrics'.tr(context),
                    style: TextStyle(
                      fontSize: 19.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(height: 3.h),

                  // InBody Scan Button
                  GestureDetector(
                    onTap: isAnalyzing ? null : handlePickAndScan,
                    child: Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(vertical: 2.h),
                      decoration: BoxDecoration(
                        // Was a blue-to-violet gradient — a colour pair that
                        // appears nowhere else in the app.
                        color: Hp.orange,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: isAnalyzing
                          ? const Center(
                              child: CircularProgressIndicator(
                                color: Hp.onOrange,
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AppGlyph(
                                  PhosphorIconsDuotone.scan,
                                  color: Hp.onOrange,
                                  size: 18.sp,
                                ),
                                SizedBox(width: 2.w),
                                Text(
                                  'scan_inbody_file_ai'.tr(context),
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w800,
                                    color: Hp.onOrange,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                  SizedBox(height: 1.h),
                  Center(
                    child: Text(
                      'extracts_scan_file_desc'.tr(context),
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: Hp.muted,
                      ),
                    ),
                  ),
                  if (errorMsg.isNotEmpty) ...[
                    SizedBox(height: 1.h),
                    Text(
                      errorMsg,
                      style: TextStyle(
                        color: Colors.red,
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  SizedBox(height: 3.h),

                  // Manual Inputs
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _buildInput('Weight (kg)', weightCtrl),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildInput('Height (cm)', heightCtrl),
                              ),
                            ],
                          ),
                          SizedBox(height: 2.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildInput('Body Fat (%)', fatCtrl),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildInput('Muscle (kg)', muscleCtrl),
                              ),
                            ],
                          ),
                          SizedBox(height: 2.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildInput(
                                  'Fat Free (kg)',
                                  fatFreeMassCtrl,
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildInput('Water (kg)', waterCtrl),
                              ),
                            ],
                          ),
                          SizedBox(height: 2.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildInput('BMR (kcal)', bmrCtrl),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildInput(
                                  'Visceral Fat',
                                  visceralFatCtrl,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 2.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildInput(
                                  'Metabolic Age',
                                  metabolicAgeCtrl,
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildInput('Waist (cm)', waistCtrl),
                              ),
                            ],
                          ),
                          SizedBox(height: 4.h),
                        ],
                      ),
                    ),
                  ),

                  // Save Button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final weight = double.tryParse(weightCtrl.text.trim());
                        final height = double.tryParse(heightCtrl.text.trim());
                        final bodyFat = double.tryParse(fatCtrl.text.trim());
                        final muscleMass = double.tryParse(
                          muscleCtrl.text.trim(),
                        );

                        if (weight == null ||
                            weight <= 0 ||
                            height == null ||
                            height <= 0 ||
                            bodyFat == null ||
                            bodyFat <= 0 ||
                            muscleMass == null ||
                            muscleMass <= 0) {
                          setState(() {
                            errorMsg =
                                'Please fill weight, height, body fat, and muscle mass.';
                          });
                          return;
                        }

                        final newMetrics = ref.read(
                          bodyMetricsProvider.notifier,
                        );
                        await newMetrics.updateMetrics(
                          weight: weight,
                          height: height,
                          bodyFat: bodyFat,
                          muscleMass: muscleMass,
                          waist: double.tryParse(waistCtrl.text.trim()),
                          bmr: double.tryParse(bmrCtrl.text.trim()),
                          visceralFat: double.tryParse(visceralFatCtrl.text),
                          fatFreeMass: double.tryParse(
                            fatFreeMassCtrl.text.trim(),
                          ),
                          water: double.tryParse(waterCtrl.text.trim()),
                          metabolicAge: double.tryParse(
                            metabolicAgeCtrl.text.trim(),
                          ),
                        );
                        if (context.mounted) context.pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.ink,
                        padding: EdgeInsets.symmetric(vertical: 1.8.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        elevation: 0,
                      ),
                      child: Text(
                        'save_changes'.tr(context),
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
