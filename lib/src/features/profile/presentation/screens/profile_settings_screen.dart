import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/logout_loader.dart';
import '../../../../core/widgets/spinning_dumbbell.dart';
import '../../../app_tour/tour_practice.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../smart_workout/data/training_repository.dart';
import '../../../smart_workout/presentation/widgets/excluded_exercises_sheet.dart';
import '../../../smart_workout/providers/exercise_prefs_provider.dart';
import '../../../user/data/user_repository.dart';
import '../../data/avatar_catalog.dart';
import '../../data/body_data.dart';
import '../../providers/ai_training_share_provider.dart';
import '../../providers/auto_reminders_provider.dart';
import '../../providers/body_metrics_provider.dart';
import '../../providers/daily_reminder_provider.dart';
import '../../providers/profile_provider.dart';

part 'profile_settings_screen/top_bar.dart';
part 'profile_settings_screen/group_title.dart';
part 'profile_settings_screen/open_url.dart';
part 'profile_settings_screen/allergies_sheet.dart';

class ProfileSettingsScreen extends ConsumerWidget {
  const ProfileSettingsScreen({super.key});

  // Inverted from what it was.
  //
  // The page used to be #F5F5F7 with WHITE cards; the redesign is a white page
  // with #F5F5F7 cards. Every card on this screen reads `_surface` and every
  // field reads `_bg`, so swapping the two constants flips the whole screen at
  // once instead of touching forty call sites.
  // The page is the player palette's ice ground and every card is white
  // with the shared soft shadow — the same layering as the other player
  // screens. Fields keep the inset fill.
  static const _bg = Hp.fill;

  static const _surface = Colors.white;

  static const _primary = Hp.ink;

  static const _secondary = Hp.muted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: Hp.ground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopBar(context),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    _buildMiniProfile(context, ref),
                    _buildSettingsList(context, ref),
                    SizedBox(height: 4.h),
                    Text(
                      'NEXUS v$kAppVersion',
                      style: TextStyle(
                        fontSize: 12.sp,
                        color: Hp.faint,
                      ),
                    ),
                    SizedBox(height: 6.h),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditProfileSheet(BuildContext context, WidgetRef ref) {
    final userModel = ref.read(currentUserModelProvider).asData?.value;
    final currentMetrics = ref.read(bodyMetricsProvider).value ?? const BodyMetrics();
    final firstNameCtrl = TextEditingController(
      text: userModel?.firstName ?? '',
    );
    final lastNameCtrl = TextEditingController(text: userModel?.lastName ?? '');
    final originalPhone = userModel?.phone ?? '';
    final phoneCtrl = TextEditingController(text: originalPhone);
    final otpCtrl = TextEditingController();
    final weightCtrl = TextEditingController(
      text: _metricText(currentMetrics.weight),
    );
    final heightCtrl = TextEditingController(
      text: _metricText(currentMetrics.height),
    );
    final bodyFatCtrl = TextEditingController(
      text: _metricText(currentMetrics.bodyFat),
    );
    final muscleCtrl = TextEditingController(
      text: _metricText(currentMetrics.muscleMass),
    );
    final birthDateCtrl = TextEditingController(
      text: currentMetrics.dateOfBirth,
    );
    final ageCtrl = TextEditingController(
      text: currentMetrics.age <= 0 ? '' : currentMetrics.age.toString(),
    );
    // The one goal list (body_data.dart) — whatever an older screen saved
    // ('muscle_gain', 'maintain', 'get_fit'…) lands on one of the five.
    final g0 = canonicalBodyGoal(currentMetrics.goal);
    String? selectedGoal = g0.isEmpty ? null : g0;
    String? selectedExperienceLevel = _normalizedChoice(
      currentMetrics.experienceLevel,
      _experienceOptions.keys,
    );
    String? selectedGender = _normalizedChoice(
      currentMetrics.gender,
      _genderOptions.keys,
    );
    String error = '';
    String? verificationId;
    String? otpError;
    bool otpSent = false;
    bool phoneVerified = true;
    bool sendingOtp = false;
    bool saving = false;
    bool verifyingOtp = false;

    bool phoneChanged() =>
        phoneKey(normalizePhone(phoneCtrl.text)) !=
        phoneKey(normalizePhone(originalPhone));

    Future<void> sendOtp(StateSetter setState) async {
      final normalizedPhone = normalizePhone(phoneCtrl.text);
      if (!_isValidPhoneFormat(normalizedPhone)) {
        setState(() => otpError = 'phone_invalid_format'.tr(context));
        return;
      }
      setState(() {
        sendingOtp = true;
        otpError = null;
      });
      await ref.read(authRepositoryProvider).verifyPhoneNumber(
        phoneNumber: normalizedPhone,
        verificationCompleted: (credential) async {
          await ref.read(authRepositoryProvider).updatePhoneNumber(
            credential,
          );
          setState(() {
            phoneVerified = true;
            sendingOtp = false;
            otpError = null;
          });
        },
        verificationFailed: (e) {
          setState(() {
            sendingOtp = false;
            otpError = e.message ?? 'auth_unexpected_error'.tr(context);
          });
        },
        codeSent: (id, _) {
          setState(() {
            verificationId = id;
            otpSent = true;
            sendingOtp = false;
          });
        },
        codeAutoRetrievalTimeout: (id) => verificationId = id,
      );
    }

    Future<void> verifyOtp(StateSetter setState) async {
      final id = verificationId;
      if (id == null || otpCtrl.text.trim().isEmpty) {
        setState(() => otpError = 'auth_required'.tr(context));
        return;
      }
      setState(() {
        verifyingOtp = true;
        otpError = null;
      });
      try {
        final credential = PhoneAuthProvider.credential(
          verificationId: id,
          smsCode: otpCtrl.text.trim(),
        );
        await ref.read(authRepositoryProvider).updatePhoneNumber(credential);
        setState(() {
          verifyingOtp = false;
          phoneVerified = true;
        });
      } on FirebaseAuthException catch (e) {
        setState(() {
          verifyingOtp = false;
          otpError = e.message ?? 'auth_unexpected_error'.tr(context);
        });
      }
    }

    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return Container(
              height: 88.h,
              padding: EdgeInsets.fromLTRB(
                5.w,
                2.h,
                5.w,
                MediaQuery.of(ctx).viewInsets.bottom +
                    MediaQuery.of(ctx).viewPadding.bottom +
                    2.h,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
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
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  SizedBox(height: 2.h),
                  // The avatar sits at the top of the form, the way the
                  // reference does — so the thing you're editing is visible
                  // while you edit it, instead of only on the screen behind.
                  Center(child: _sheetAvatar(context, ref)),
                  SizedBox(height: 1.5.h),
                  Center(
                    child: Text(
                      'edit_profile'.tr(context),
                      style: TextStyle(
                        fontSize: 21.sp,
                        fontWeight: FontWeight.w900,
                        color: _primary,
                        letterSpacing: -0.6,
                      ),
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Center(
                    child: Text(
                      'required_body_data_desc'.tr(context),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                        color: _secondary,
                        height: 1.5,
                      ),
                    ),
                  ),
                  SizedBox(height: 2.5.h),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          _buildTextInput(
                            'first_name'.tr(context),
                            firstNameCtrl,
                            prefixIcon: PhosphorIconsDuotone.user,
                          ),
                          SizedBox(height: 1.5.h),
                          _buildTextInput(
                            'last_name'.tr(context),
                            lastNameCtrl,
                            prefixIcon: PhosphorIconsDuotone.identificationCard,
                          ),
                          SizedBox(height: 1.5.h),
                          _buildTextInput(
                            'phone'.tr(context),
                            phoneCtrl,
                            prefixIcon: PhosphorIconsDuotone.phone,
                            keyboardType: TextInputType.phone,
                            onChanged: (_) => setState(() {
                              phoneVerified = !phoneChanged();
                              otpSent = false;
                              verificationId = null;
                              otpError = null;
                            }),
                          ),
                          if (phoneChanged() && !phoneVerified) ...[
                            SizedBox(height: 1.h),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: sendingOtp
                                        ? null
                                        : () => sendOtp(setState),
                                    icon: sendingOtp
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const AppGlyph(PhosphorIconsDuotone.chatCircleText),
                                    label: Text('send_otp'.tr(context)),
                                  ),
                                ),
                              ],
                            ),
                            if (otpSent) ...[
                              SizedBox(height: 1.h),
                              Row(
                                children: [
                                  Expanded(
                                    child: _buildTextInput(
                                      'otp_code'.tr(context),
                                      otpCtrl,
                                      keyboardType: TextInputType.number,
                                    ),
                                  ),
                                  SizedBox(width: 2.w),
                                  ElevatedButton(
                                    onPressed: verifyingOtp
                                        ? null
                                        : () => verifyOtp(setState),
                                    child: verifyingOtp
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Text('verify'.tr(context)),
                                  ),
                                ],
                              ),
                            ],
                            if (otpError != null) ...[
                              SizedBox(height: 0.8.h),
                              Text(
                                otpError!,
                                style: TextStyle(
                                  color: Hp.danger,
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ],
                          SizedBox(height: 2.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildTextInput(
                                  'weight_kg_req'.tr(context),
                                  weightCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildTextInput(
                                  'height_cm_req'.tr(context),
                                  heightCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 1.5.h),
                          Row(
                            children: [
                              Expanded(
                                child: _buildTextInput(
                                  'body_fat_pct_req'.tr(context),
                                  bodyFatCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildTextInput(
                                  'muscle_kg_req'.tr(context),
                                  muscleCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 1.5.h),
                          _buildTextInput(
                            'age_req'.tr(context),
                            ageCtrl,
                            keyboardType: TextInputType.number,
                          ),
                          SizedBox(height: 1.5.h),
                          _buildTextInput(
                            'birth_date_req'.tr(context),
                            birthDateCtrl,
                            readOnly: true,
                            suffixIcon: PhosphorIconsDuotone.calendar,
                            onTap: () async {
                              final existing = DateTime.tryParse(
                                birthDateCtrl.text,
                              );
                              final selected = await showDatePicker(
                                context: ctx,
                                initialDate:
                                    existing ??
                                    DateTime(DateTime.now().year - 25),
                                firstDate: DateTime(1940),
                                lastDate: DateTime.now(),
                              );
                              if (selected == null) return;
                              final value = _dateText(selected);
                              setState(() {
                                birthDateCtrl.text = value;
                                ageCtrl.text = _ageFromDate(
                                  selected,
                                ).toString();
                              });
                            },
                          ),
                          SizedBox(height: 1.5.h),
                          _buildDropdownInput(
                            context: context,
                            label: 'goal_req'.tr(context),
                            value: selectedGoal,
                            options: _goalOptions,
                            labelOf: bodyGoalLabel,
                            onChanged: (value) =>
                                setState(() => selectedGoal = value),
                          ),
                          SizedBox(height: 1.5.h),
                          _buildDropdownInput(
                            context: context,
                            label: 'experience_level_req'.tr(context),
                            value: selectedExperienceLevel,
                            options: _experienceOptions,
                            onChanged: (value) =>
                                setState(() => selectedExperienceLevel = value),
                          ),
                          SizedBox(height: 1.5.h),
                          _buildDropdownInput(
                            context: context,
                            label: 'gender_req'.tr(context),
                            value: selectedGender,
                            options: _genderOptions,
                            onChanged: (value) =>
                                setState(() => selectedGender = value),
                          ),
                          if (error.isNotEmpty) ...[
                            SizedBox(height: 1.5.h),
                            Text(
                              error,
                              style: TextStyle(
                                color: Hp.danger,
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                          SizedBox(height: 2.h),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      // Disabled while a save is in flight so the request can't
                      // be fired twice by an impatient double-tap.
                      onPressed: saving
                          ? null
                          : () async {
                        final weight = double.tryParse(weightCtrl.text.trim());
                        final height = double.tryParse(heightCtrl.text.trim());
                        final bodyFat = double.tryParse(
                          bodyFatCtrl.text.trim(),
                        );
                        final muscleMass = double.tryParse(
                          muscleCtrl.text.trim(),
                        );
                        final age = int.tryParse(ageCtrl.text.trim());
                        final dateOfBirth = birthDateCtrl.text.trim();
                        final goal = selectedGoal;
                        final experienceLevel = selectedExperienceLevel;
                        final gender = selectedGender;

                        if (weight == null ||
                            weight <= 0 ||
                            height == null ||
                            height <= 0 ||
                            // Body fat and muscle mass are optional: most
                            // members don't know them, and requiring them
                            // meant the sheet could not be saved at all.
                            age == null ||
                            age <= 0 ||
                            DateTime.tryParse(dateOfBirth) == null ||
                            goal == null ||
                            experienceLevel == null ||
                            gender == null) {
                          setState(() {
                            error = 'fill_required_profile_fields'.tr(context);
                          });
                          return;
                        }
                        if (phoneChanged() && !phoneVerified) {
                          setState(() {
                            error = 'phone_verification_required'.tr(context);
                          });
                          return;
                        }

                        // Show the loading state and clear any prior error.
                        setState(() {
                          saving = true;
                          error = '';
                        });

                        try {
                          await ref
                              .read(authRepositoryProvider)
                              .updateCurrentUserProfile(
                                AuthProfileInput(
                                  firstName: firstNameCtrl.text.trim(),
                                  lastName: lastNameCtrl.text.trim(),
                                  phone: normalizePhone(phoneCtrl.text),
                                ),
                              );
                          await ref
                              .read(bodyMetricsProvider.notifier)
                              .updateProfileMetrics(
                                weight: weight,
                                height: height,
                                bodyFat: bodyFat ?? currentMetrics.bodyFat,
                                muscleMass:
                                    muscleMass ?? currentMetrics.muscleMass,
                                age: age,
                                dateOfBirth: dateOfBirth,
                                goal: goal,
                                gender: gender,
                                experienceLevel: experienceLevel,
                              );
                          // Saving the sheet is confirming the numbers.
                          final me = ref.read(authRepositoryProvider).currentUser?.uid;
                          if (me != null) {
                            try {
                              await markBodyDataConfirmed(me);
                            } catch (e, st) {
                              reportSilentError(e, st, 'profile.confirmBodyData');
                            }
                          }
                          // NOTE: do NOT invalidate bodyMetricsProvider here.
                          // updateProfileMetrics already pushed the new values
                          // into the notifier's state; invalidating discards
                          // that fresh state and rebuilds the provider from its
                          // local cache / Firestore stream, which could flash
                          // (or stick on) the OLD values — that's why edited
                          // weight/height appeared "unchanged". currentUser and
                          // profileUser are live streams and refresh on their
                          // own, so no manual invalidation is needed.
                          if (ctx.mounted) ctx.pop();
                          if (context.mounted) {
                            _showSnack(context, 'profile_saved'.tr(context));
                          }
                        } catch (e) {
                          // Keep the sheet open, drop the spinner, and surface
                          // the failure so the coach/player can retry.
                          setState(() {
                            saving = false;
                            error = 'profile_save_failed'.tr(context);
                          });
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.orange,
                        disabledBackgroundColor:
                            Hp.orange.withValues(alpha: 0.35),
                        padding: EdgeInsets.symmetric(vertical: 2.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99),
                        ),
                        elevation: 0,
                      ),
                      child: saving
                          ? SizedBox(
                              height: 2.6.h,
                              width: 2.6.h,
                              child: const CircularProgressIndicator(
                                strokeWidth: 2.4,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(Hp.onOrange),
                              ),
                            )
                          : Text(
                              'save_changes'.tr(context),
                              style: TextStyle(
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w900,
                                color: Hp.onOrange,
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

  /// The one border every field on this screen uses.
  ///
  /// Borderless at rest so the field reads as a filled block like every other
  /// card; an orange ring on focus.
  static OutlineInputBorder _fieldBorder({bool focused = false}) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(4.w),
      borderSide: focused
          ? const BorderSide(color: Hp.orange, width: 1.6)
          : BorderSide.none,
    );
  }

  /// The five goals (body_data.dart kBodyGoals) — the same list the coach,
  /// the admin and the training profile offer.
  static final Map<String, String> _goalOptions = {
    for (final g in kBodyGoals) g: g,
  };

  static const Map<String, String> _experienceOptions = {
    'beginner': 'Beginner',
    'intermediate': 'Intermediate',
    'advanced': 'Advanced',
  };

  static const Map<String, String> _genderOptions = {
    'male': 'Male',
    'female': 'Female',
    'other': 'Other',
  };
}
