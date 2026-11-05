import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/services/gemini_proxy_service.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../profile/data/body_data.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../models/injury_catalog.dart';
import '../../models/routine_model.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../providers/health_screen_provider.dart';
import '../../providers/intro_week_provider.dart';
import '../../providers/plan_questionnaire_provider.dart';
import '../../providers/routines_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../services/coach_tip_service.dart';
import '../../services/exercise_alternatives.dart';
import '../../services/plan_explainer.dart';
import '../../services/workout_plan_engine.dart';
import '../widgets/exercise_swap_sheet.dart';
import '../widgets/not_for_me_sheet.dart';
import '../widgets/training_profile_form.dart';

class SplitSetupWizardScreen extends ConsumerStatefulWidget {
  const SplitSetupWizardScreen({super.key});

  @override
  ConsumerState<SplitSetupWizardScreen> createState() =>
      _SplitSetupWizardScreenState();
}

class _SplitSetupWizardScreenState
    extends ConsumerState<SplitSetupWizardScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  /// The day opened in the plan preview (its routine id), if any.
  String? _openDay;

  @override
  void initState() {
    super.initState();
    // Wakes NEXUS's own model while the player is still here: the plan is asked for at the end of these steps,
    // and a cold start would otherwise eat the time it has to answer
    // before the server hands the plan to Gemini.
    GeminiProxy.warmUp();
  }

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  TextDirection get _textDirection =>
      _isAr ? TextDirection.rtl : TextDirection.ltr;

  String _stepTag(int step) =>
      _isAr ? 'الإعداد · الخطوة $step من 6' : 'SETUP · STEP $step OF 6';

  String _dayName(String value) {
    const ar = {
      'MON': 'الاثنين',
      'TUE': 'الثلاثاء',
      'WED': 'الأربعاء',
      'THU': 'الخميس',
      'FRI': 'الجمعة',
      'SAT': 'السبت',
      'SUN': 'الأحد',
    };
    const en = {
      'MON': 'MON',
      'TUE': 'TUE',
      'WED': 'WED',
      'THU': 'THU',
      'FRI': 'FRI',
      'SAT': 'SAT',
      'SUN': 'SUN',
    };
    return (_isAr ? ar : en)[value.toUpperCase()] ?? value;
  }

  String _dayShort(String value) {
    const ar = {
      'MON': 'اث',
      'TUE': 'ثل',
      'WED': 'أر',
      'THU': 'خم',
      'FRI': 'جم',
      'SAT': 'سب',
      'SUN': 'أح',
    };
    return _isAr ? (ar[value.toUpperCase()] ?? value) : value.substring(0, 3);
  }

  String _categoryLabel(String value) {
    if (!_isAr) return value;
    const map = {
      'Chest': 'صدر',
      'Back': 'ظهر',
      'Legs': 'أرجل',
      'Shoulders': 'أكتاف',
      'Biceps': 'بايسبس',
      'Triceps': 'ترايسبس',
      'Core': 'بطن',
      'Arms': 'ذراعين',
      'Recovery': 'استشفاء',
      'Push': 'دفع',
      'Pull': 'سحب',
      'Upper Body': 'علوي',
      'Lower Body': 'سفلي',
      'Full Body': 'شامل',
      'Shoulders & Arms': 'أكتاف وذراعين',
    };
    var result = value;
    for (final entry in map.entries) {
      result = result.replaceAll(entry.key, entry.value);
    }
    return result;
  }

  String _workoutTitle(String value) {
    if (!_isAr) return value;
    const exact = {
      'Upper Body': 'الجزء العلوي',
      'Lower Body': 'الجزء السفلي',
      'Leg Day': 'يوم الأرجل',
      'Legs Day': 'يوم الأرجل',
      'Arms Day': 'يوم الذراعين',
      'Shoulders & Arms Day': 'أكتاف وذراعين',
      'Shoulders & Arms': 'أكتاف وذراعين',
      'Push Day': 'يوم الدفع',
      'Pull Day': 'يوم السحب',
      'Chest Day': 'يوم الصدر',
      'Back Day': 'يوم الظهر',
      'Shoulders Day': 'يوم الأكتاف',
      'Biceps Day': 'يوم البايسبس',
      'Triceps Day': 'يوم الترايسبس',
      'Core Day': 'يوم البطن',
      'Full Body': 'تمرين كامل الجسم',
      'Full Body Day': 'يوم كامل الجسم',
      'Rest Day': 'راحة',
      'Recovery Day': 'يوم استشفاء',
    };
    // Also handle a trailing " Day" the exact map didn't cover (e.g. a new
    // muscle) → "يوم <muscle>" instead of leaving "Day" in English.
    if (exact[value] != null) return exact[value]!;
    if (value.endsWith(' Day')) {
      final base = value.substring(0, value.length - 4);
      return 'يوم ${_categoryLabel(base)}';
    }
    return _categoryLabel(value);
  }

  String _splitTitle(String id, String fallback) {
    if (!_isAr) return fallback;
    const map = {
      'ai_decide': 'الذكاء يختار لك',
      'fb': 'كامل الجسم',
      'ul': 'علوي / سفلي',
      'ppl': 'دفع / سحب / أرجل',
      'bro_split': 'تقسيم عضلة لكل يوم',
      'ppl_ul': 'دفع/سحب/أرجل + علوي/سفلي',
      'advanced': 'تقسيم متقدم',
      'custom': 'ابنِ خطتي بنفسي',
    };
    return map[id] ?? fallback;
  }

  String _splitDesc(String id, String fallback) {
    if (!_isAr) return fallback;
    const map = {
      'ai_decide':
          'غير متأكد من التقسيم المناسب؟ الذكاء بيختاره حسب كل إجاباتك.',
      'fb': 'درّب كل العضلات في كل حصة. مناسب للمبتدئين والجداول المزدحمة.',
      'ul':
          'يومان للجزء العلوي ويومان للجزء السفلي. تكرار ممتاز لبناء العضلات.',
      'ppl':
          'دفع للصدر والأكتاف، سحب للظهر والبايسبس، وأرجل للفخذين والمؤخرة.',
      'bro_split':
          'كل يوم يركز على عضلة رئيسية واحدة مثل الصدر أو الظهر أو الأرجل.',
      'ppl_ul':
          'تقسيم عالي التكرار يجمع بين دفع/سحب/أرجل ويومين علوي/سفلي.',
      'advanced':
          'بدون أيام راحة. مناسب للمتقدمين جدًا ومع متابعة استشفاء دقيقة.',
      'custom': 'اختر بنفسك العضلات التي تتمرنها في كل يوم.',
    };
    return map[id] ?? fallback;
  }

  void _nextPage() {
    if (_currentPage < 5) {
      _pageController.animateToPage(
        _currentPage + 1,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    } else {
      ref.read(splitSetupStatusProvider.notifier).completeSetup();
    }
  }

  void _prevPage() {
    if (_currentPage > 0) {
      _pageController.animateToPage(
        _currentPage - 1,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Hp.ground,
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            _buildTopBar(),
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (index) {
                  setState(() => _currentPage = index);
                  // The page with the plan: the AI builds it right away.
                  if (index == 4) _autoBuildAi();
                },
                children: [
                  _buildStepLevel(context),
                  _buildStepProfile(),
                  _buildStep1(context),
                  _buildStep2(),
                  _buildStep3(context),
                  _buildStep4(context),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomCTA(),
    );
  }

  /// Navy header, pinned: back, the step count and a 6-segment track.
  Widget _buildTopBar() {
    final top = MediaQuery.of(context).padding.top;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(4.w, top + 1.2.h, 4.w, 2.h),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(6.w)),
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: _currentPage > 0 ? _prevPage : null,
                child: Container(
                  width: 10.w,
                  height: 10.w,
                  decoration: const BoxDecoration(
                    color: Hp.heroRaised,
                    shape: BoxShape.circle,
                  ),
                  // arrow_back carries matchTextDirection — Flutter mirrors it
                  // for Arabic on its own, so it must not be swapped manually.
                  child: AppGlyph(
                    PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                    size: 15.sp,
                    color: _currentPage > 0
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.3),
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Text(
                  _isAr ? 'جهّز خطتك' : 'Build your plan',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17.sp,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                '${_currentPage + 1} / 6',
                style: TextStyle(
                  color: Hp.onHeroMuted,
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.6.h),
          _buildProgressBar(),
        ],
      ),
    );
  }

  Widget _buildProgressBar() {
    return Row(
      children: List.generate(6, (i) {
        final done = i <= _currentPage;
        return Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            height: 0.7.h,
            margin: EdgeInsetsDirectional.only(end: i < 5 ? 1.5.w : 0),
            decoration: BoxDecoration(
              color: done ? Hp.orange : Hp.heroRaised,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildStepHeader(String tag, String title, String sub) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.8.w, 2.6.h, 4.8.w, 2.h),
      child: Directionality(
        textDirection: _textDirection,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tag,
              textAlign: TextAlign.start,
              style: TextStyle(
                fontSize: 11.sp,
                fontWeight: FontWeight.w800,
                color: Hp.orange,
                letterSpacing: 0.5,
              ),
            ),
            SizedBox(height: 0.6.h),
            Text(
              title,
              textAlign: TextAlign.start,
              style: TextStyle(
                fontSize: 24.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
                letterSpacing: -0.5,
                height: 1.2,
              ),
            ),
            SizedBox(height: 0.8.h),
            Text(
              sub,
              textAlign: TextAlign.start,
              style: TextStyle(
                fontSize: 15.sp,
                color: Hp.muted,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── STEP: EXPERIENCE LEVEL ──────────────────────────────────────────────────

  Widget _buildStepLevel(BuildContext context) {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            _stepTag(1),
            _isAr ? 'وين مستواك بالتمرين؟' : 'What is your training level?',
            _isAr
                ? 'حسب مستواك بنختار لك التمارين والحجم المناسب — ما بنعطي مبتدئ تمارين متقدمة.'
                : 'We pick exercises and volume that match your level — no advanced moves for a beginner.',
          ),
          _buildLevelCard(
            id: 'beginner',
            selected: setupData.experienceLevel == 'beginner',
            icon: PhosphorIconsDuotone.leaf,
            iconBg: Hp.goodBg,
            iconColor: Hp.goodText,
            title: _isAr ? 'مبتدئ' : 'Beginner',
            desc: _isAr
                ? 'جديد على التمرين أو راجع بعد انقطاع. تمارين أساسية وحجم أخف.'
                : 'New to training or returning after a break. Foundational moves, lighter volume.',
          ),
          _buildLevelCard(
            id: 'intermediate',
            selected: setupData.experienceLevel == 'intermediate',
            icon: PhosphorIconsDuotone.lightning,
            iconBg: Hp.blueBg,
            iconColor: Hp.blueText,
            title: _isAr ? 'متوسط' : 'Intermediate',
            desc: _isAr
                ? 'تتمرن بانتظام من 6 شهور لسنة. حجم أعلى وتمارين أكثر تنوّعاً.'
                : 'Training consistently for 6–12 months. More volume and variety.',
          ),
          _buildLevelCard(
            id: 'advanced',
            selected: setupData.experienceLevel == 'advanced',
            icon: PhosphorIconsDuotone.fire,
            iconBg: Hp.dangerBg,
            iconColor: Hp.danger,
            title: _isAr ? 'متقدم' : 'Advanced',
            desc: _isAr
                ? 'خبرة سنة فأكثر بأداء سليم. أعلى حجم وتمارين متقدمة.'
                : 'A year+ of solid training with good form. Highest volume, advanced movements.',
          ),
        ],
      ),
    );
  }

  Widget _buildLevelCard({
    required String id,
    required bool selected,
    required DuoIcon icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String desc,
  }) {
    return GestureDetector(
      onTap: () =>
          ref.read(splitSetupDataProvider.notifier).setExperienceLevel(id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: EdgeInsets.fromLTRB(4.8.w, 0, 4.8.w, 1.5.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: selected
              ? Hp.orange.withValues(alpha: 0.06)
              : Colors.white,
          borderRadius: BorderRadius.circular(4.5.w),
          border: Border.all(
            color: selected ? Hp.orange : Hp.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: AppGlyph(icon, size: 18.sp, color: iconColor),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                      letterSpacing: -0.2,
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    desc,
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: Hp.muted,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 5.w,
              height: 5.w,
              margin: EdgeInsets.only(top: 0.5.h),
              decoration: BoxDecoration(
                color: selected ? Hp.orange : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? Hp.orange : Hp.faint,
                  width: 1.5,
                ),
              ),
              child: selected
                  ? AppGlyph(PhosphorIconsDuotone.check, size: 14.sp, color: Colors.white)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  // ─── STEP: TRAINING PROFILE ─────────────────────────────────────────────────

  Widget _buildStepProfile() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            _stepTag(2),
            _isAr ? 'خلّينا نعرفك أكثر' : 'A bit more about you',
            _isAr
                ? 'كل جواب بيغيّر شي بخطتك: عدد التمارين، الأيام، والأدوات. اللي موجود بملفك انحط لحاله.'
                : 'Every answer shapes your plan: how much, which days, which kit. What is in your profile is already filled in.',
          ),
          const TrainingProfileForm(),
          SizedBox(height: 2.h),
        ],
      ),
    );
  }

  // ─── STEP 1 ─────────────────────────────────────────────────────────────────

  Widget _buildStep1(BuildContext context) {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            _stepTag(3),
            _isAr
                ? 'كم يوم تتمرن في الأسبوع؟'
                : 'How many days do you train per week?',
            _isAr
                ? 'هذا يساعدنا نبني لك التقسيم الأنسب.'
                : 'This helps us build your perfect split.',
          ),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(horizontal: 4.8.w),
            mainAxisSpacing: 2.w,
            crossAxisSpacing: 2.w,
            children: [2, 3, 4, 5, 6, 7].map((days) {
              final isSel = setupData.daysPerWeek == days;
              // No more sessions than free days.
              final free = setupData.availableDays.length;
              final fits = free == 0 || days <= free;
              return GestureDetector(
                onTap: fits
                    ? () => ref
                        .read(splitSetupDataProvider.notifier)
                        .setDaysPerWeek(days)
                    : null,
                child: Opacity(
                  opacity: fits ? 1 : 0.35,
                  child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  decoration: BoxDecoration(
                    color: isSel ? Hp.orange : Colors.white,
                    borderRadius: BorderRadius.circular(4.w),
                    boxShadow: isSel ? Hp.orangeShadow : Hp.cardShadow,
                  ),
                  // The "DAYS" caption is gone: the step's own question already
                  // says "how many days per week", so repeating the unit six
                  // times added nothing.
                  alignment: Alignment.center,
                  child: Text(
                    '$days',
                    textAlign: TextAlign.center,
                    // Centring a bare numeral needs more than Alignment.center.
                    // Alignment centres the LINE BOX, and the line box is built
                    // from the font's ascent/descent — Tajawal ships no Latin
                    // digits, so these glyphs come from a fallback face whose
                    // metrics reserve descender space a digit never uses. The
                    // numeral then sits visibly high inside a box that is
                    // itself perfectly centred.
                    //
                    // forceStrutHeight pins the line box to exactly fontSize
                    // regardless of which face renders the glyph, and `even`
                    // splits the remainder above and below instead of dumping
                    // it all under the baseline.
                    strutStyle: StrutStyle(
                      fontSize: 32.sp,
                      height: 1.0,
                      leading: 0,
                      forceStrutHeight: true,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                    style: TextStyle(
                      fontSize: 32.sp,
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                      leadingDistribution: TextLeadingDistribution.even,
                      color: isSel ? Colors.white : Hp.inkSoft,
                    ),
                  ),
                ),
                ),
              );
            }).toList(),
          ),
          SizedBox(height: 3.h),
          _buildDaysCoachTip(setupData),
        ],
      ),
    );
  }

  // ─── STEP 2 ─────────────────────────────────────────────────────────────────

  /// A day of a split in a few words: «علوي», «دفع», «كامل الجسم».
  String _dayWord(List<String> day) {
    final c = day.isEmpty ? '' : day.first;
    if (!_isAr) {
      return switch (c) {
        'Lower Body' => 'Lower',
        'Upper Body' => 'Upper',
        _ => c,
      };
    }
    return switch (c) {
      'Push' => 'دفع',
      'Pull' => 'سحب',
      'Upper Body' => 'علوي',
      'Lower Body' => 'أرجل',
      'Full Body' => 'كامل الجسم',
      'Arms' => 'ذراعين',
      'Chest' => 'صدر',
      'Back' => 'ظهر',
      'Shoulders' => 'أكتاف',
      'Shoulders & Arms' => 'أكتاف وذراعين',
      'Legs' => 'أرجل',
      _ => c,
    };
  }

  /// «كل عضلة مرتين بالأسبوع» — from the days the split actually builds.
  String _frequencyText(Map<String, int> hits) {
    final values = hits.values.where((v) => v > 0).toList();
    if (values.isEmpty) return '';
    final lo = values.reduce((a, b) => a < b ? a : b);
    final hi = values.reduce((a, b) => a > b ? a : b);
    String ar(int n) => switch (n) {
          1 => 'مرة',
          2 => 'مرتين',
          _ => '$n مرات',
        };
    String en(int n) => n == 1 ? 'once' : (n == 2 ? 'twice' : '$n times');
    if (lo == hi) {
      return _isAr
          ? 'كل عضلة ${ar(lo)} بالأسبوع'
          : 'every muscle ${en(lo)} a week';
    }
    return _isAr
        ? 'كل عضلة $lo–$hi مرات بالأسبوع'
        : 'every muscle $lo–$hi times a week';
  }

  /// What «الذكاء يختار لك» does, said before it is picked: the AI picks
  /// the split from all the answers (GeminiWorkoutService.pickSplit); if it
  /// can't answer, the app's pick for the number of days — named here:
  /// «لـ4 أيام: علوي · أرجل · علوي · أرجل — كل عضلة مرتين بالأسبوع».
  String _autoPickDesc(int days) {
    final week = WorkoutPlanEngine.weekForSplit(days, 'ai_decide');
    if (week.isEmpty) {
      return _isAr
          ? 'الذكاء بيختار التقسيم حسب كل إجاباتك.'
          : 'The AI picks the split from all your answers.';
    }
    final words = [for (final d in week) _dayWord(d)];
    final allSame = words.toSet().length == 1;
    final daysText = allSame
        ? '${words.first} ×${words.length}'
        : words.join(' · ');
    final freq = _frequencyText(
        WorkoutPlanEngine.weeklyHitsForSplit(days, 'ai_decide'));
    return _isAr
        ? 'مش متأكد؟ الذكاء بيختار التقسيم حسب كل إجاباتك: هدفك، مستواك، نومك، إصابتك ووقتك. وإذا ما رد، لـ$days أيام: $daysText${freq.isEmpty ? '' : ' — $freq'}.'
        : 'Not sure? The AI picks the split from all your answers: goal, level, sleep, injury and time. If it can\'t, for $days days: $daysText${freq.isEmpty ? '' : ' — $freq'}.';
  }

  /// Why «الأنسب إلك» is on [split]: how often it trains each muscle (from
  /// the week it really builds), and the one thing about THIS player that
  /// makes it fit — their level, a strength goal, or training at home.
  String _whyRecommended(String split, SplitSetupData setup) {
    final days = setup.daysPerWeek;
    final freq = _frequencyText(WorkoutPlanEngine.weeklyHitsForSplit(days, split));
    final level = WorkoutPlanEngine.normalizeLevel(setup.experienceLevel);
    final goal = ref.read(trainingProfileProvider).normalizedGoal;
    final fullBody = split == 'fb';
    final String note;
    if (days >= 7 && split != 'advanced') {
      note = _isAr
          ? '7 أيام بلا راحة كثير — فكّر بـ5 أو 6.'
          : 'Seven days with no rest is a lot — think about 5 or 6.';
    } else if (setup.trainingPlace == 'home') {
      note = _isAr
          ? 'ما فيه يوم لعضلة وحدة، فأدوات البيت بتكفّي كل حصة.'
          : 'No one-muscle days, so your home kit fills every session.';
    } else if (goal == 'strength') {
      note = _isAr
          ? 'الرفعات الأساسية بتتكرر أكثر بالأسبوع — وهيك القوة بتزيد.'
          : 'The main lifts come round more often — that is how strength grows.';
    } else if (level == 'beginner' && fullBody) {
      note = _isAr
          ? 'الحركات الأساسية بتتكرر كل حصة، فبتتعلّمها أسرع.'
          : 'The main lifts repeat every session, so you learn them faster.';
    } else {
      note = _isAr
          ? 'مرتين بالأسبوع لكل عضلة بتبني أكثر من مرة وحدة.'
          : 'Twice a week per muscle builds more than once.';
    }
    if (freq.isEmpty) return note;
    return _isAr ? '$freq. $note' : '${freq[0].toUpperCase()}${freq.substring(1)}. $note';
  }

  List<Map<String, dynamic>> _getSplitsForDays(int days) {
    List<Map<String, dynamic>> options = [];
    // The AI picks the split from every answer (GeminiWorkoutService.
    // pickSplit), with the app's pick for the number of days as the fallback
    // — the description names that fallback before it is chosen.
    options.add({
      'id': 'ai_decide',
      'icon': PhosphorIconsDuotone.lightbulb,
      'title': _isAr ? 'الذكاء يختار لك' : 'Let the AI pick',
      'desc': _autoPickDesc(days),
      'bg': Hp.blueBg,
      'ai': true,
    });

    if (days == 2) {
      options.addAll([
        {
          'id': 'fb',
          'icon': PhosphorIconsDuotone.repeat,
          'title': _isAr ? 'الجسم كامل ×2' : 'Full Body 2x',
          'desc': _isAr
              ? 'تمرّن كل مجموعة عضلية بكل جلسة. ممتاز للمبتدئين والجداول المزحومة.'
              : 'Hit every muscle group each session. Great for beginners and busy schedules.',
          'bg': Hp.warnBg,
          'ai': false,
        },
        {
          'id': 'ul',
          'icon': PhosphorIconsDuotone.arrowsDownUp,
          'title': _isAr ? 'علوي / سفلي' : 'Upper / Lower',
          'desc': _isAr
              ? 'اليوم 1: صدر، ظهر، أكتاف، ذراعين. اليوم 2: رباعية، خلفية، مؤخرة، سمانة.'
              : 'Day 1: chest, back, shoulders, arms. Day 2: quads, hamstrings, glutes, calves.',
          'bg': Hp.goodBg,
          'ai': false,
        },
      ]);
    } else if (days == 3) {
      options.addAll([
        {
          'id': 'ppl',
          'icon': PhosphorIconsDuotone.barbell,
          'title': _isAr ? 'دفع / سحب / أرجل' : 'Push / Pull / Legs',
          'desc': _isAr
              ? 'دفع = صدر وأكتاف وتراي. سحب = ظهر وباي. أرجل. كل عضلة مرة بالأسبوع.'
              : 'Push = chest, shoulders, triceps. Pull = back & biceps. Legs. Each muscle once a week.',
          'bg': Hp.blueBg,
          'ai': false,
        },
        {
          'id': 'fb',
          'icon': PhosphorIconsDuotone.repeat,
          'title': _isAr ? 'الجسم كامل ×3' : 'Full Body 3x',
          'desc': _isAr
              ? 'تمرّن كل عضلة 3 مرات بالأسبوع بحجم أقل لكل جلسة. مثالي للمبتدئين.'
              : 'Train every muscle 3× per week at lower volume per session. Ideal for beginners.',
          'bg': Hp.warnBg,
          'ai': false,
        },
      ]);
    } else if (days == 4) {
      options.addAll([
        {
          'id': 'ul',
          'icon': PhosphorIconsDuotone.arrowsDownUp,
          'title': _isAr ? 'علوي / سفلي ×2' : 'Upper / Lower 2x',
          'desc': _isAr
              ? 'الجزء العلوي مرتين والسفلي مرتين بالأسبوع. أفضل تكرار لنمو العضلات.'
              : 'Upper body twice and lower body twice per week. Optimal frequency for muscle growth.',
          'bg': Hp.goodBg,
          'ai': false,
        },
        {
          'id': 'bro_split',
          'icon': PhosphorIconsDuotone.personSimpleTaiChi,
          'title': _isAr ? 'برو سبليت' : 'Bro Split',
          'desc': _isAr
              ? 'عضلة وحدة كل يوم — مثلاً الاثنين صدر، الثلاثاء ظهر، الأربعاء أكتاف، الخميس أرجل.'
              : 'One muscle group per day — e.g. Monday chest, Tuesday back, Wednesday shoulders, Thursday legs.',
          'bg': const Color(0xFFF9E8FF),
          'ai': false,
        },
      ]);
    } else if (days == 5) {
      options.addAll([
        {
          'id': 'bro_split',
          'icon': PhosphorIconsDuotone.personSimpleTaiChi,
          'title': _isAr ? 'برو سبليت' : 'Bro Split',
          'desc': _isAr
              ? 'تقسيم كمال الأجسام الكلاسيكي. كل جلسة تستهدف عضلة وحدة بحجم عالٍ.'
              : 'Classic bodybuilding split. Each session targets one muscle group with high volume.',
          'bg': const Color(0xFFF9E8FF),
          'ai': false,
        },
        {
          'id': 'ppl_ul',
          'icon': PhosphorIconsDuotone.barbell,
          'title': _isAr ? 'دفع/سحب/أرجل + علوي/سفلي' : 'PPL + Upper/Lower',
          'desc': _isAr
              ? 'دفع، سحب، أرجل، وبعدها يوم علوي ويوم أرجل. كل عضلة مرتين بالأسبوع.'
              : 'Push, Pull, Legs, then an Upper and a Lower day. Every muscle twice a week.',
          'bg': Hp.blueBg,
          'ai': false,
        },
      ]);
    } else if (days == 6) {
      options.addAll([
        {
          'id': 'ppl',
          'icon': PhosphorIconsDuotone.barbell,
          'title': _isAr ? 'دفع/سحب/أرجل ×2' : 'PPL 2x',
          'desc': _isAr
              ? 'دورة دفع/سحب/أرجل كاملة مرتين بالأسبوع. أقصى حجم للمتمرّسين فقط.'
              : 'Full Push/Pull/Legs cycle twice per week. Maximum volume for experienced lifters only.',
          'bg': Hp.blueBg,
          'ai': false,
        },
      ]);
    } else {
      options.addAll([
        {
          'id': 'advanced',
          'icon': PhosphorIconsDuotone.trophy,
          'title': _isAr ? 'تقسيم متقدّم' : 'Advanced Split',
          'desc': _isAr
              ? 'بدون أيام راحة. مصمّم للرياضيين المنافسين مع خطة استشفاء بإشراف مدرّب.'
              : 'No rest days. Designed for competitive athletes with a coach-guided recovery plan.',
          'bg': Hp.dangerBg,
          'ai': false,
        },
      ]);
    }
    return options;
  }

  Widget _buildStep2() {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    // «الأنسب إلك»: one option, from the days and the player's level (see
    // WorkoutPlanEngine.recommendedSplit), shown first with the reason.
    final best = WorkoutPlanEngine.recommendedSplit(
      setupData.daysPerWeek,
      level: setupData.experienceLevel,
    );
    final all = _getSplitsForDays(setupData.daysPerWeek);
    final splits = [
      ...all.where((x) => x['id'] == best),
      ...all.where((x) => x['id'] != best),
    ];

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            _stepTag(4),
            _isAr ? 'اختر تقسيمك' : 'Choose your split',
            _isAr
                ? 'اختر قالبًا جاهزًا أو ابنِ خطتك بنفسك. يمكنك تغييره لاحقًا.'
                : 'Pick a template or build your own. You can change this anytime.',
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.8.w),
            child: Column(
              children: [
                ...splits.map(
                  (s) => _buildSplitCard(
                    s['id'] as String,
                    s['icon'] as DuoIcon,
                    s['title'] as String,
                    s['desc'] as String,
                    s['bg'] as Color,
                    s['ai'] as bool,
                    why: s['id'] == best
                        ? _whyRecommended(best, setupData)
                        : null,
                    locked: _lockText(s['id'] as String, setupData),
                  ),
                ),
                _buildSplitCard(
                  'custom',
                  PhosphorIconsDuotone.slidersHorizontal,
                  _isAr ? 'ابنِ خطتك بنفسك' : 'Build My Own',
                  _isAr
                      ? 'اختر بالضبط أي عضلات تتمرّن كل يوم. تحكّم كامل.'
                      : 'Choose exactly which muscles you train each day. Full custom control.',
                  const Color(0xFFF0EEFF),
                  false,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSplitCard(
    String id,
    DuoIcon icon,
    String title,
    String desc,
    Color iconBg,
    bool aiPick, {
    String? why,
    String? locked,
  }) {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final isSel = setupData.splitType == id && locked == null;

    return GestureDetector(
      onTap: () {
        if (locked != null) {
          AppSnackbar.show(context, locked, type: SnackType.warning);
          return;
        }
        ref.read(splitSetupDataProvider.notifier).setSplitType(id);
      },
      child: Opacity(
        opacity: locked == null ? 1 : 0.6,
        child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: EdgeInsets.only(bottom: 1.5.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: isSel
              ? Hp.orange.withValues(alpha: 0.06)
              : Colors.white,
          borderRadius: BorderRadius.circular(4.5.w),
          border: Border.all(
            color: isSel ? Hp.orange : Hp.line,
            width: 1.5,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // FIX: Icon widget instead of emoji Text
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: AppGlyph(icon, size: 18.sp, color: Hp.inkSoft),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (why != null)
                    Container(
                      margin: EdgeInsets.only(bottom: 0.6.h),
                      padding: EdgeInsets.symmetric(
                        horizontal: 2.4.w,
                        vertical: 0.35.h,
                      ),
                      decoration: BoxDecoration(
                        color: Hp.goodBg,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppGlyph(PhosphorIconsDuotone.sealCheck,
                              size: 11.5.sp, color: Hp.goodText),
                          SizedBox(width: 1.w),
                          Text(
                            _isAr ? 'الأنسب إلك' : 'Best for you',
                            style: TextStyle(
                              fontSize: 11.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.goodText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 17.sp,
                            fontWeight: FontWeight.w800,
                            color: Hp.ink,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      if (aiPick)
                        Container(
                          margin: EdgeInsetsDirectional.only(start: 2.w),
                          padding: EdgeInsets.symmetric(
                            horizontal: 2.w,
                            vertical: 0.3.h,
                          ),
                          decoration: BoxDecoration(
                            color: Hp.orange.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            _isAr ? 'تلقائي' : 'Auto',
                            style: TextStyle(
                              fontSize: 10.sp,
                              fontWeight: FontWeight.w800,
                              color: Hp.orange,
                            ),
                          ),
                        ),
                    ],
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    desc,
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: Hp.muted,
                      height: 1.4,
                    ),
                  ),
                  if (id != 'ai_decide' && id != 'custom')
                    ..._weekPreview(id, setupData.daysPerWeek),
                  if (why != null) ...[
                    SizedBox(height: 0.7.h),
                    Text(
                      why,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.goodText,
                        height: 1.45,
                      ),
                    ),
                  ],
                  if (locked != null) ...[
                    SizedBox(height: 0.7.h),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: EdgeInsets.only(top: 0.2.h),
                          child: AppGlyph(PhosphorIconsDuotone.lock,
                              size: 12.5.sp, color: Hp.inkSoft),
                        ),
                        SizedBox(width: 1.4.w),
                        Expanded(
                          child: Text(
                            locked,
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w800,
                              color: Hp.inkSoft,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (locked != null)
              Padding(
                padding: EdgeInsets.only(top: 0.5.h),
                child: AppGlyph(PhosphorIconsDuotone.lock, size: 16.sp, color: Hp.faint),
              )
            else
              Container(
                width: 5.w,
                height: 5.w,
                margin: EdgeInsets.only(top: 0.5.h),
                decoration: BoxDecoration(
                  color: isSel ? Hp.orange : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSel ? Hp.orange : Hp.faint,
                    width: 1.5,
                  ),
                ),
                child: isSel
                    ? AppGlyph(PhosphorIconsDuotone.check, size: 14.sp, color: Colors.white)
                    : null,
              ),
          ],
        ),
      ),
      ),
    );
  }

  /// Under a split's description: the week it really builds, day by day,
  /// and how often each muscle comes round — from the engine itself
  /// (WorkoutPlanEngine.weekForSplit), so the card can't promise a day the
  /// plan doesn't have.
  List<Widget> _weekPreview(String split, int days) {
    final week = WorkoutPlanEngine.weekForSplit(days, split);
    if (week.isEmpty) return const [];
    final words = [for (final d in week) _dayWord(d)];
    final daysText = words.toSet().length == 1
        ? '${words.first} ×${words.length}'
        : words.join(' · ');
    final freq =
        _frequencyText(WorkoutPlanEngine.weeklyHitsForSplit(days, split));
    return [
      SizedBox(height: 0.8.h),
      Container(
        padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.8.h),
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 0.2.h),
              child: AppGlyph(PhosphorIconsDuotone.calendar,
                  size: 13.sp, color: Hp.inkSoft),
            ),
            SizedBox(width: 1.6.w),
            Expanded(
              child: Text(
                freq.isEmpty ? daysText : '$daysText\n$freq',
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                  color: Hp.inkSoft,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  /// Why [split] is locked for this player, in words (see
  /// WorkoutPlanEngine.splitLock), or null when it can be picked.
  String? _lockText(String split, SplitSetupData s) {
    final code = WorkoutPlanEngine.splitLock(
      split,
      level: s.experienceLevel,
      place: s.trainingPlace,
    );
    return switch (code) {
      'level_intermediate' => _isAr
          ? 'بيفتح لما تصير متوسط — المبتدئ بيستفيد أكثر لما الحركة تتكرر بالأسبوع.'
          : 'Opens at intermediate — a beginner gains more when each lift repeats in the week.',
      'home' => _isAr
          ? 'بدّه أجهزة نادي — بأدوات البيت ما في تمارين كفاية لحصة كاملة لعضلة وحدة.'
          : 'Needs gym machines — a home kit can\'t fill a whole session for one muscle.',
      'level_advanced' => _isAr
          ? 'للمتقدّم بس — 7 أيام بلا راحة بدها خبرة واستشفاء محسوب.'
          : 'Advanced only — seven days with no rest needs experience and planned recovery.',
      _ => null,
    };
  }

  // ─── STEP 3 ─────────────────────────────────────────────────────────────────

  Color _getCategoryBgColor(String category) {
    if (category.contains('Chest')) return Hp.blueBg;
    if (category.contains('Back')) return Hp.blueBg;
    if (category.contains('Legs')) return Hp.warnBg;
    if (category.contains('Shoulders')) return Hp.goodBg;
    if (category.contains('Biceps')) return Hp.orangeBg;
    if (category.contains('Triceps')) return Hp.warnBg;
    return Colors.white;
  }

  Color _getCategoryTextColor(String category) {
    if (category.contains('Chest')) return Hp.blueText;
    if (category.contains('Back')) return Hp.blueText;
    if (category.contains('Legs')) return Hp.warn;
    if (category.contains('Shoulders')) return Hp.goodText;
    if (category.contains('Biceps')) return Hp.orangeText;
    if (category.contains('Triceps')) return Hp.warn;
    return Hp.inkSoft;
  }

  Widget _buildStep3(BuildContext context) {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final generatedPlan = ref.watch(generatedPlanProvider);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            _stepTag(5),
            _isAr ? 'ما هي أيام تمرينك؟' : 'Which days do you train?',
            // FIX: clarified hint — days of the week, not specific dates
            _isAr
                ? 'اختر أيام التمرين الأسبوعية. ستتكرر الخطة كل أسبوع.'
                : 'Select your weekly training days. Your plan repeats every week.',
          ),
          _buildWeekStrip(),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.8.w, vertical: 1.5.h),
            child: Container(
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Row(
                children: [
                  Container(
                    width: 7.w,
                    height: 7.w,
                    decoration: BoxDecoration(
                      color: Hp.ink,
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.sparkle,
                      color: Colors.white,
                      size: 14.sp,
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        // FIX: removed hardcoded fontFamily: 'Inter'
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: Hp.inkSoft,
                          height: 1.5,
                        ),
                        children: [
                          TextSpan(
                            text: _isAr
                                ? '${setupData.trainingDays.length} أيام تدريب مختارة. '
                                : '${setupData.trainingDays.length} training days selected. ',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text: _isAr
                                ? 'أنشأ الذكاء التقسيم المثالي بناءً على اختياراتك.'
                                : 'AI has generated the ideal split based on your choices.',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          _buildAiGenerateButton(context, setupData),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.8.w, vertical: 1.h),
            child: Text(
              'assigned_muscles'.tr(context),
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
                color: Hp.muted,
                letterSpacing: 0.5,
              ),
            ),
          ),
          if (setupData.splitType == 'custom') ...[
            _buildCustomWeekSummary(setupData),
            ...generatedPlan
                .where((d) => !d.isRest)
                .map((day) => _buildCustomDayEditor(day.dayName, setupData)),
          ]
          else
            ...generatedPlan.where((d) => !d.isRest).map((day) {
              return _buildAssignedDayRow(
                day.dayName,
                day.title,
                day.categories
                    .map(
                      (c) => {
                        'name': c,
                        'bg': _getCategoryBgColor(c),
                        'c': _getCategoryTextColor(c),
                      },
                    )
                    .toList(),
                day.assignedRoutineName,
                day.assignedRoutineId,
              );
            }),
        ],
      ),
    );
  }

  Widget _buildWeekStrip() {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();

    // The CURRENT calendar week, Saturday → Friday. Deliberately fixed to this
    // week rather than a rolling window from today: the plan is a weekly
    // schedule, so the picker must never offer dates that belong to the next
    // week. Days earlier in this week that have already passed stay
    // selectable — they simply surface as missed sessions on the home screen.
    final now = DateTime.now();
    final offsetFromSaturday = (now.weekday + 1) % 7;
    final startOfWeek = now.subtract(Duration(days: offsetFromSaturday));

    final daysInfo = List.generate(7, (i) {
      final date = startOfWeek.add(Duration(days: i));
      final dayNames = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
      final idx = date.weekday - 1;
      return {
        'id': dayNames[idx],
        'date': date.day.toString(),
      };
    });

    // All 7 tiles share the available width equally (with equal gaps) so the
    // strip always fits the screen — no clipped edge tile, no side scroll.
    final tiles = <Widget>[];
    for (var i = 0; i < daysInfo.length; i++) {
      if (i > 0) tiles.add(SizedBox(width: 1.5.w));
      tiles.add(Expanded(child: _buildWeekDayTile(daysInfo[i], setupData)));
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.8.w),
      child: Row(children: tiles),
    );
  }

  Widget _buildWeekDayTile(
    Map<String, String> info,
    SplitSetupData setupData,
  ) {
    final dayId = info['id']!;
    final isOn = setupData.trainingDays.contains(dayId);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () =>
          ref.read(splitSetupDataProvider.notifier).toggleTrainingDay(dayId),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(vertical: 1.5.h),
        decoration: BoxDecoration(
          color: isOn ? Hp.ink : Colors.white,
          borderRadius: BorderRadius.circular(3.5.w),
          boxShadow: isOn ? Hp.heroShadow : Hp.cardShadow,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _dayShort(dayId),
                style: TextStyle(
                  fontSize: 11.5.sp,
                  fontWeight: FontWeight.w800,
                  color: isOn ? Colors.white.withValues(alpha: 0.55) : Hp.muted,
                ),
              ),
            ),
            SizedBox(height: 0.2.h),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                info['date']!,
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w900,
                  color: isOn ? Colors.white : Hp.ink,
                ),
              ),
            ),
            SizedBox(height: 0.6.h),
            Container(
              width: 1.8.w,
              height: 1.8.w,
              decoration: BoxDecoration(
                color: isOn ? Hp.orange : Hp.faint,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Muscle groups the player can assign to a custom day (Firebase groups).
  static const List<String> _customMuscleOptions = [
    'Chest',
    'Back',
    'Shoulders',
    'Legs',
    'Biceps',
    'Triceps',
    'Abs',
    'Traps',
    'Forearms',
  ];

  String _muscleLabel(String mg) {
    if (!_isAr) return mg;
    const ar = {
      'Chest': 'صدر',
      'Back': 'ظهر',
      'Shoulders': 'أكتاف',
      'Legs': 'أرجل',
      'Biceps': 'بايسبس',
      'Triceps': 'ترايسبس',
      'Abs': 'بطن',
      'Traps': 'ترابس',
      'Forearms': 'سواعد',
    };
    return ar[mg] ?? mg;
  }

  /// Recommended maximum muscle groups to train in a single custom day — keeps
  /// the session focused and recoverable.
  static const int _maxMusclesPerDay = 4;

  /// Large muscles need ~48h recovery: max 2x/week and never on back-to-back
  /// days. Everything else recovers faster: up to 3x/week, consecutive allowed.
  static const Set<String> _largeMuscles = {'Chest', 'Back', 'Legs'};

  /// Core muscle groups a balanced week must cover. With 5+ training days each
  /// of these should be hit at least twice (optimal frequency).
  static const Set<String> _majorMuscles = {
    'Chest',
    'Back',
    'Legs',
    'Shoulders',
  };

  static const List<String> _weekOrder = [
    'MON',
    'TUE',
    'WED',
    'THU',
    'FRI',
    'SAT',
    'SUN',
  ];

  bool _isLargeMuscle(String mg) => _largeMuscles.contains(mg);
  int _weeklyCap(String mg) => _isLargeMuscle(mg) ? 2 : 3;

  /// True if two weekdays are calendar-adjacent (incl. SUN↔MON wrap).
  bool _daysAdjacent(String a, String b) {
    final i = _weekOrder.indexOf(a);
    final j = _weekOrder.indexOf(b);
    if (i < 0 || j < 0) return false;
    final diff = (i - j).abs();
    return diff == 1 || diff == 6;
  }

  void _coachWarn(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: Hp.ink,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _onCustomMuscleTap(
    String dayLabel,
    String mg,
    bool isSelected,
    SplitSetupData setupData,
  ) {
    // Removing a muscle is always allowed.
    if (isSelected) {
      ref.read(splitSetupDataProvider.notifier).toggleCustomMuscle(dayLabel, mg);
      return;
    }

    final selected = setupData.customDayMuscles[dayLabel] ?? const <String>[];

    // 1) Per-day cap.
    if (selected.length >= _maxMusclesPerDay) {
      _coachWarn(_isAr
          ? 'الأفضل ما تتجاوز $_maxMusclesPerDay عضلات باليوم الواحد عشان تمرين مركّز واستشفاء أفضل.'
          : 'Best to keep it to $_maxMusclesPerDay muscles per day for a focused, recoverable session.');
      return;
    }

    // Other training days that already include this muscle.
    final otherDays = <String>[];
    setupData.customDayMuscles.forEach((d, list) {
      if (d != dayLabel &&
          setupData.trainingDays.contains(d) &&
          list.contains(mg)) {
        otherDays.add(d);
      }
    });

    // 2) Weekly frequency cap (2x large / 3x small).
    final cap = _weeklyCap(mg);
    if (otherDays.length + 1 > cap) {
      _coachWarn(_isAr
          ? '${_muscleLabel(mg)} $cap مرات بالأسبوع تكفي — أكثر من هيك يضرّ التعافي. اختر عضلة ثانية لهذا اليوم.'
          : '${_muscleLabel(mg)} $cap×/week is enough — more than that hurts recovery. Pick a different muscle for this day.');
      return;
    }

    // 3) Recovery spacing for large muscles: no consecutive days.
    if (_isLargeMuscle(mg)) {
      for (final d in otherDays) {
        if (_daysAdjacent(dayLabel, d)) {
          _coachWarn(_isAr
              ? 'ما تتمرّن ${_muscleLabel(mg)} بيومين متتاليين — العضلات الكبيرة بدها ~٤٨ ساعة تعافي. خلّي يوم فاصل.'
              : 'Don\'t train ${_muscleLabel(mg)} on back-to-back days — big muscles need ~48h to recover. Leave a day between.');
          return;
        }
      }
    }

    ref.read(splitSetupDataProvider.notifier).toggleCustomMuscle(dayLabel, mg);
  }

  /// Training days of a custom plan with no muscle picked. The plan used to
  /// fill such a day with a stock list without saying so; now it is asked.
  List<String> _emptyCustomDays(SplitSetupData s) => [
        for (final d in _weekOrder)
          if (s.trainingDays.contains(d) &&
              (s.customDayMuscles[d] ?? const <String>[]).isEmpty)
            d,
      ];

  /// How many training days include each muscle (custom plan).
  Map<String, int> _customHits(SplitSetupData s) {
    final hits = {for (final m in _customMuscleOptions) m: 0};
    s.customDayMuscles.forEach((day, list) {
      if (!s.trainingDays.contains(day)) return;
      for (final mg in list) {
        if (hits.containsKey(mg)) hits[mg] = hits[mg]! + 1;
      }
    });
    return hits;
  }

  /// «أسبوعك» above the day editors of a custom plan: how often each muscle
  /// comes round, coloured — never (red), once for a main muscle (amber), or
  /// fine — and what is still wrong, live, before «متابعة» is pressed. The
  /// hard rules (recovery, coverage) still block on «متابعة»; the notes here
  /// say the same thing earlier, plus the softer ones (arms never trained).
  Widget _buildCustomWeekSummary(SplitSetupData s) {
    final hits = _customHits(s);
    final empty = _emptyCustomDays(s);
    final blocking = _firstCustomViolation(s);
    final notes = <String>[
      if (empty.isNotEmpty)
        _isAr
            ? 'أيام بلا عضلات: ${empty.map(_dayName).join('، ')} — اختر لكل يوم.'
            : 'Days with no muscles: ${empty.map(_dayName).join(', ')} — pick for each.',
      if (blocking != null && empty.isEmpty) blocking,
      if ((hits['Biceps'] ?? 0) == 0 || (hits['Triceps'] ?? 0) == 0)
        _isAr
            ? 'الذراعين ما إلهم يوم: السحب بيشغّل البايسبس والدفع بيشغّل الترايسبس، بس تمرين مباشر إلهم بيفرق.'
            : 'Arms have no day: pulling works the biceps and pressing the triceps, but direct work helps.',
    ];
    Color fg(String mg, int n) {
      if (n == 0) {
        return _majorMuscles.contains(mg) ? Hp.danger : Hp.muted;
      }
      if (n == 1 && _majorMuscles.contains(mg) && s.trainingDays.length > 2) {
        return Hp.warn;
      }
      return Hp.goodText;
    }

    Color bg(String mg, int n) {
      if (n == 0) {
        return _majorMuscles.contains(mg) ? Hp.dangerBg : Hp.fill;
      }
      if (n == 1 && _majorMuscles.contains(mg) && s.trainingDays.length > 2) {
        return Hp.warnBg;
      }
      return Hp.goodBg;
    }

    return Container(
      margin: EdgeInsets.fromLTRB(4.8.w, 0, 4.8.w, 1.5.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isAr ? 'أسبوعك' : 'Your week',
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.4.h),
          Text(
            _isAr
                ? 'كم مرة كل عضلة بالأسبوع — العضلات الكبيرة أحسن مرتين.'
                : 'How often each muscle comes round — big muscles do best twice.',
            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.4),
          ),
          SizedBox(height: 1.h),
          Wrap(
            spacing: 1.6.w,
            runSpacing: 0.8.h,
            children: [
              for (final mg in _customMuscleOptions)
                Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 2.4.w, vertical: 0.5.h),
                  decoration: BoxDecoration(
                    color: bg(mg, hits[mg] ?? 0),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    (hits[mg] ?? 0) == 0
                        ? '${_muscleLabel(mg)} · ${_isAr ? 'ولا مرة' : 'none'}'
                        : '${_muscleLabel(mg)} ×${hits[mg]}',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w800,
                      color: fg(mg, hits[mg] ?? 0),
                    ),
                  ),
                ),
            ],
          ),
          for (final n in notes) ...[
            SizedBox(height: 1.h),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: 0.2.h),
                  child: AppGlyph(PhosphorIconsDuotone.info,
                      size: 13.sp, color: Hp.warn),
                ),
                SizedBox(width: 1.6.w),
                Expanded(
                  child: Text(
                    n,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.warn,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Returns a warning message for the first recovery/frequency rule the custom
  /// plan violates, or null if it's valid. Used to block progression.
  String? _firstCustomViolation(SplitSetupData s) {
    // A training day with nothing picked: asked for, not filled in silently.
    final empty = _emptyCustomDays(s);
    if (empty.isNotEmpty) {
      return _isAr
          ? 'يوم ${_dayName(empty.first)} ما فيه عضلات — اختر عضلات لكل يوم تمرين.'
          : '${_dayName(empty.first)} has no muscles — pick muscles for every training day.';
    }
    final muscleDays = <String, List<String>>{};
    s.customDayMuscles.forEach((day, list) {
      if (!s.trainingDays.contains(day)) return;
      for (final mg in list) {
        muscleDays.putIfAbsent(mg, () => []).add(day);
      }
    });

    // Recovery: per-muscle frequency cap + no consecutive days for large muscles.
    for (final entry in muscleDays.entries) {
      final mg = entry.key;
      final days = entry.value;
      if (days.length > _weeklyCap(mg)) {
        return _isAr
            ? '${_muscleLabel(mg)} متكررة أكثر من ${_weeklyCap(mg)} مرات بالأسبوع — قلّلها عشان التعافي.'
            : '${_muscleLabel(mg)} appears more than ${_weeklyCap(mg)}×/week — reduce it for recovery.';
      }
      if (_isLargeMuscle(mg)) {
        for (int a = 0; a < days.length; a++) {
          for (int b = a + 1; b < days.length; b++) {
            if (_daysAdjacent(days[a], days[b])) {
              return _isAr
                  ? '${_muscleLabel(mg)} في يومين متتاليين — خلّي يوم فاصل بينهن.'
                  : '${_muscleLabel(mg)} is on back-to-back days — leave a rest day between them.';
            }
          }
        }
      }
    }

    // Balance: every major muscle must be trained at least once this week.
    for (final mg in _majorMuscles) {
      if ((muscleDays[mg]?.length ?? 0) == 0) {
        return _isAr
            ? 'ما تتمرّن ${_muscleLabel(mg)} هالأسبوع — العضلات الأساسية لازم تتغطّى. أضِفها ليوم.'
            : 'You\'re not training ${_muscleLabel(mg)} this week — core muscles must be covered. Add it to a day.';
      }
    }

    // With 5+ training days, each major muscle should be hit at least twice.
    if (s.trainingDays.length > 4) {
      for (final mg in _majorMuscles) {
        if ((muscleDays[mg]?.length ?? 0) < 2) {
          return _isAr
              ? 'عندك ${s.trainingDays.length} أيام تمرين — درّب ${_muscleLabel(mg)} مرتين بالأسبوع على الأقل لأفضل نتيجة.'
              : 'You train ${s.trainingDays.length} days — hit ${_muscleLabel(mg)} at least twice a week for best results.';
        }
      }
    }

    return null;
  }

  /// Continue handler: blocks progression (with a message) if the custom plan
  /// breaks a recovery/frequency rule.
  void _onContinuePressed() {
    if (_currentPage == 1) {
      // The questionnaire is done: that is its "last updated".
      final uid = ref.read(authStateProvider).asData?.value?.uid;
      if (uid != null) markBodyDataConfirmed(uid).catchError((Object _) {});
    }
    if (_currentPage == 4) {
      final setup = ref.read(splitSetupDataProvider).value;
      if (setup != null && setup.splitType == 'custom') {
        final violation = _firstCustomViolation(setup);
        if (violation != null) {
          _coachWarn(violation);
          return;
        }
      }
    }
    _nextPage();
  }

  Widget _buildCustomDayEditor(String dayLabel, SplitSetupData setupData) {
    final selected = setupData.customDayMuscles[dayLabel] ?? const <String>[];
    return Container(
      margin: EdgeInsets.fromLTRB(4.8.w, 0, 4.8.w, 1.5.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Hp.ground,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                _dayName(dayLabel),
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
              const Spacer(),
              Text(
                selected.isEmpty
                    ? (_isAr ? 'اختر العضلات' : 'Pick muscles')
                    : '${selected.length} ${_isAr ? 'عضلة' : 'selected'}',
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  color: Hp.muted,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: _customMuscleOptions.map((mg) {
              final isSel = selected.contains(mg);
              return GestureDetector(
                onTap: () => _onCustomMuscleTap(dayLabel, mg, isSel, setupData),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 0.8.h,
                  ),
                  decoration: BoxDecoration(
                    color: isSel ? Hp.ink : Colors.white,
                    borderRadius: BorderRadius.circular(5.w),
                    border: Border.all(
                      color: isSel
                          ? Hp.ink
                          : Hp.faint,
                    ),
                  ),
                  child: Text(
                    _muscleLabel(mg),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: isSel ? Colors.white : Hp.inkSoft,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildAssignedDayRow(
    String dayLabel,
    String title,
    List<Map<String, dynamic>> tags,
    String? routineName,
    String? routineId,
  ) {
    return GestureDetector(
      onTap: () {
        if (routineId != null) _showRoutineDetails(routineId, context);
      },
      child: Container(
        margin: EdgeInsetsDirectional.only(bottom: 1.h, start: 4.8.w, end: 4.8.w),
        padding: EdgeInsets.all(3.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3.5.w),
        ),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: _getCategoryBgColor(
                  tags.isNotEmpty ? (tags.first['name'] as String) : '',
                ),
                borderRadius: BorderRadius.circular(2.5.w),
              ),
              alignment: Alignment.center,
              child: Text(
                dayLabel.substring(0, 3),
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w800,
                  color: _getCategoryTextColor(
                    tags.isNotEmpty ? (tags.first['name'] as String) : '',
                  ),
                ),
              ),
            ),
            SizedBox(width: 3.5.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  if (routineName != null) ...[
                    SizedBox(height: 0.3.h),
                    Text(
                      _isAr ? 'المعين: $routineName' : 'Assigned: $routineName',
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: Hp.orange,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  SizedBox(height: 0.8.h),
                  Wrap(
                    spacing: 1.5.w,
                    runSpacing: 1.5.w,
                    children: tags
                        .map(
                          (t) => Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.5.w,
                              vertical: 0.4.h,
                            ),
                            decoration: BoxDecoration(
                              color: t['bg'] as Color,
                              borderRadius: BorderRadius.circular(2.w),
                            ),
                            child: Text(
                              t['name'] as String,
                              style: TextStyle(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w800,
                                color: t['c'] as Color,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            ),
            AppGlyph(
              PhosphorIconsDuotone.caretRight, matchTextDirection: true,
              color: Hp.faint,
              size: 18.sp,
            ),
          ],
        ),
      ),
    );
  }

  // ─── STEP 4 ─────────────────────────────────────────────────────────────────

  /// The AI builds the plan as soon as the player reaches this page, from
  /// every answer; the rule engine's plan shows meanwhile, and stays if the
  /// AI can't answer. Not for «ابنِ بنفسك», which the player builds.
  void _autoBuildAi() {
    final setup = ref.read(splitSetupDataProvider).value;
    if (setup == null || setup.splitType == 'custom') return;
    final saved = ref.read(aiWorkoutPlanProvider).asData?.value;
    if (saved?.signature == ref.read(aiPlanSignatureProvider)) return;
    _runAi();
  }

  Future<void> _runAi() async {
    if (ref.read(aiPlanGeneratingProvider)) return;
    final built = await generateAiWorkoutPlan(ref);
    if (!built && mounted) {
      // The plan below is the regular one; say so rather than letting the
      // button pretend the AI built it.
      AppSnackbar.warning(
        context,
        _isAr
            ? 'الذكاء مش متاح هلأ — خطتك مبنية بالطريقة العادية.'
            : 'AI is unavailable right now — your plan uses the standard builder.',
      );
    }
  }

  /// "Let AI build my workouts" — builds it again (the plan preview below
  /// updates by itself). Hidden for the fully-manual "Build My Own" split.
  /// Any failure/slow AI falls back to the instant rule engine, so the button
  /// can never leave the user stuck.
  Widget _buildAiGenerateButton(BuildContext context, SplitSetupData setupData) {
    if (setupData.splitType == 'custom') return const SizedBox.shrink();
    final generating = ref.watch(aiPlanGeneratingProvider);
    final built = ref.watch(aiWorkoutPlanProvider).asData?.value?.signature ==
        ref.watch(aiPlanSignatureProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(4.8.w, 0.5.h, 4.8.w, 0.5.h),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: generating ? null : _runAi,
          style: ElevatedButton.styleFrom(
            backgroundColor: Hp.orange,
            foregroundColor: Colors.white,
            padding: EdgeInsets.symmetric(vertical: 1.7.h),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99)),
          ),
          icon: generating
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2))
              : const AppGlyph(PhosphorIconsDuotone.sparkle, size: 18),
          label: Text(
            generating
                ? (_isAr ? 'الذكاء يبني خطتك…' : 'AI is building…')
                : built
                    ? (_isAr
                        ? 'بُنيت بالذكاء — أعد البناء'
                        : 'AI-built — rebuild')
                    : (_isAr
                        ? 'دع الذكاء يبني تماريني'
                        : 'Let AI build my workouts'),
            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }

  Widget _buildStep4(BuildContext context) {
    final generatedPlan = ref.watch(generatedPlanProvider);
    // Includes the generated, level-aware routines so id lookups resolve.
    final routines = ref.watch(resolvedRoutinesProvider);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            _stepTag(6),
            _isAr ? 'خطتك جاهزة!' : 'Your plan is ready!',
            _isAr
                ? 'المدرب الذكي بنى جدولك. هذا شكل أسبوعك التدريبي.'
                : 'AI Coach has built your schedule. Here\'s what every week looks like.',
          ),
          Container(
            margin: EdgeInsets.symmetric(horizontal: 4.8.w),
            padding: EdgeInsets.all(4.w),
            decoration: BoxDecoration(
              color: Hp.ink,
              borderRadius: BorderRadius.circular(4.5.w),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // FIX: withOpacity → withValues
                Text(
                  'your_weekly_split'.tr(context),
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white.withValues(alpha: 0.4),
                    letterSpacing: 0.7,
                  ),
                ),
                SizedBox(height: 1.5.h),
                ...generatedPlan.map((workoutDay) {
                  if (!workoutDay.isRest) {
                    RoutineModel? routine;
                    for (final r in routines) {
                      if (r.id == workoutDay.assignedRoutineId) routine = r;
                    }
                    // Sets × (work + rest), not a flat 3 min a set — the
                    // same arithmetic the engine sizes a session with.
                    final estTime = routine == null
                        ? ''
                        : _isAr
                            ? '~${routineMinutes(routine)} د'
                            : '~${routineMinutes(routine)} min';
                    final open = routine != null && _openDay == routine.id;
                    final row = _buildWeekBreakdownRow(
                      _dayName(workoutDay.dayName),
                      _workoutTitle(workoutDay.title),
                      workoutDay.categories.map(_categoryLabel).join(' · '),
                      estTime,
                      true,
                      _getCategoryBgColor(
                        workoutDay.categories.firstOrNull ?? '',
                      ),
                      _getCategoryTextColor(
                        workoutDay.categories.firstOrNull ?? '',
                      ),
                    );
                    if (routine == null) return row;
                    final r = routine;
                    // Tap a day to see its exercises, and swap any of them
                    // before the plan starts.
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          onTap: () => setState(
                              () => _openDay = open ? null : r.id),
                          child: Row(children: [
                            Expanded(child: row),
                            AppGlyph(
                              open
                                  ? PhosphorIconsDuotone.caretUp
                                  : PhosphorIconsDuotone.caretDown,
                              color: Colors.white.withValues(alpha: 0.6),
                              size: 20.sp,
                            ),
                          ]),
                        ),
                        if (open) _previewDayExercises(r),
                      ],
                    );
                  } else {
                    return _buildWeekBreakdownRow(
                      _dayName(workoutDay.dayName),
                      _isAr ? 'راحة' : 'Rest Day',
                      _isAr ? 'استشفاء' : 'Recovery',
                      '',
                      false,
                      // FIX: withOpacity → withValues
                      Colors.white.withValues(alpha: 0.08),
                      Colors.white.withValues(alpha: 0.3),
                    );
                  }
                }),
              ],
            ),
          ),
          SizedBox(height: 2.h),
          // «ليش هيك؟» — from this plan's own facts. It used to be one English
          // sentence for every player: "optimized for fat loss", whatever
          // their goal.
          _buildPlanWhy(routines),
          SizedBox(height: 2.h),
          _buildSessionTimeCard(),
          SizedBox(height: 2.h),
          _buildFocusMusclesCard(),
          SizedBox(height: 2.h),
          _buildReminderTimeCard(context),
        ],
      ),
    );
  }

  // ─── Focus muscles ──────────────────────────────────────────────────────────

  /// "Anything you want to bring up?" — up to two muscles. On the days that
  /// train them they get an extra exercise and an extra set. Optional.
  Widget _buildFocusMusclesCard() {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final picked = setupData.focusMuscles;
    const muscles = [
      'Chest', 'Back', 'Shoulders', 'Legs', 'Biceps', 'Triceps', 'Abs',
    ];
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10.w,
                height: 10.w,
                decoration: BoxDecoration(
                  color: Hp.goodBg,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.trendUp,
                  size: 18.sp,
                  color: Hp.goodText,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isAr
                          ? 'في عضلة بدك تركّز عليها؟'
                          : 'A muscle you want to bring up?',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      _isAr
                          ? 'اختياري، لحد عضلتين. بتاخد تمرين وجولة زيادة بالأيام اللي بتتمرّن فيها.'
                          : 'Optional, up to two. They get an extra exercise and set on the days that train them.',
                      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.4.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: [
              for (final mg in muscles)
                GestureDetector(
                  onTap: () => ref
                      .read(splitSetupDataProvider.notifier)
                      .toggleFocusMuscle(mg),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: EdgeInsets.symmetric(
                      horizontal: 3.6.w,
                      vertical: 0.9.h,
                    ),
                    decoration: BoxDecoration(
                      color: picked.contains(mg) ? Hp.ink : Hp.fill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      _muscleLabel(mg),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color:
                            picked.contains(mg) ? Colors.white : Hp.inkSoft,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Session length ─────────────────────────────────────────────────────────

  /// "How long is a session?" — 30 / 45 / 60 / 90 minutes, or no limit.
  /// A shorter session gets fewer exercises (the big movers keep theirs
  /// first); the week above redraws as soon as one is picked.
  Widget _buildSessionTimeCard() {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final current = setupData.sessionMinutes;
    const options = [30, 45, 60, 90, 0];
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10.w,
                height: 10.w,
                decoration: BoxDecoration(
                  color: Hp.blueBg,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.timer,
                  size: 18.sp,
                  color: Hp.blueText,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isAr ? 'كم وقت عندك بالجلسة؟' : 'How long is a session?',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      _isAr
                          ? 'وقت أقل = تمارين أقل، والعضلات الكبيرة بتاخد حقها أول.'
                          : 'Less time = fewer exercises; the big muscles keep theirs first.',
                      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.4.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: [
              for (final m in options)
                GestureDetector(
                  onTap: () => ref
                      .read(splitSetupDataProvider.notifier)
                      .setSessionMinutes(m),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: EdgeInsets.symmetric(
                      horizontal: 3.6.w,
                      vertical: 0.9.h,
                    ),
                    decoration: BoxDecoration(
                      color: current == m ? Hp.ink : Hp.fill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      m == 0
                          ? (_isAr ? 'بلا حد' : 'No limit')
                          : (_isAr ? '$m د' : '$m min'),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color: current == m ? Colors.white : Hp.inkSoft,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Workout reminder (ring + notification) ─────────────────────────────────

  Future<void> _pickReminderTime(BuildContext context) async {
    final setupData =
        ref.read(splitSetupDataProvider).value ?? SplitSetupData();
    final current = (setupData.reminderHour != null &&
            setupData.reminderMinute != null)
        ? TimeOfDay(
            hour: setupData.reminderHour!,
            minute: setupData.reminderMinute!,
          )
        : const TimeOfDay(hour: 18, minute: 0);

    final picked = await showTimePicker(
      context: context,
      initialTime: current,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: false),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;

    await ref.read(splitSetupDataProvider.notifier).setReminderTime(
          picked,
          title: _isAr ? '💪 وقت التمرين!' : '💪 Workout time!',
          body: _isAr
              ? 'حان وقت حصتك التدريبية اليوم — يلا نبدأ!'
              : "It's time for today's training session — let's go!",
        );

    if (!mounted) return;
    _coachWarn(_isAr
        ? 'تم ضبط التذكير الساعة ${picked.format(context)} لكل أيام تمرينك'
        : 'Reminder set for ${picked.format(context)} on every training day');
  }

  Widget _buildReminderTimeCard(BuildContext context) {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final hasReminder =
        setupData.reminderHour != null && setupData.reminderMinute != null;
    final timeLabel = hasReminder
        ? TimeOfDay(
            hour: setupData.reminderHour!,
            minute: setupData.reminderMinute!,
          ).format(context)
        : null;

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line, width: 1.5),
      ),
      child: Row(
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: Hp.orangeBg,
              borderRadius: BorderRadius.circular(3.w),
            ),
            child: AppGlyph(
              PhosphorIconsDuotone.alarm,
              size: 18.sp,
              color: Hp.orangeText,
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isAr ? 'تذكير التمرين' : 'Workout reminder',
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                ),
                SizedBox(height: 0.3.h),
                Text(
                  hasReminder
                      ? (_isAr
                          ? 'رنين + إشعار الساعة $timeLabel بكل يوم تمرين'
                          : 'Rings + notifies at $timeLabel on every training day')
                      : (_isAr
                          ? 'ما في تذكير مضبوط — اضغط لتحديد وقت'
                          : 'No reminder set — tap to pick a time'),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    color: Hp.muted,
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => _pickReminderTime(context),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: Hp.ink,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Text(
                hasReminder
                    ? (_isAr ? 'تغيير' : 'Change')
                    : (_isAr ? 'ضبط' : 'Set'),
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekBreakdownRow(
    String day,
    String title,
    String sub,
    String time,
    bool isWork,
    Color bg,
    Color textCol,
  ) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Row(
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(2.w),
            ),
            alignment: Alignment.center,
            child: Text(
              day.substring(0, 3),
              style: TextStyle(
                fontSize: 11.sp,
                fontWeight: FontWeight.w800,
                color: textCol,
              ),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w800,
                    // FIX: withOpacity → withValues
                    color: isWork
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.3),
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    style: TextStyle(
                      fontSize: 13.sp,
                      // FIX: withOpacity → withValues
                      color: isWork
                          ? Colors.white.withValues(alpha: 0.4)
                          : Colors.white.withValues(alpha: 0.2),
                    ),
                  ),
              ],
            ),
          ),
          if (time.isNotEmpty)
            Text(
              time,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w800,
                // FIX: withOpacity → withValues
                color: Colors.white.withValues(alpha: 0.4),
              ),
            ),
        ],
      ),
    );
  }

  // ─── Plan preview: a day's exercises, «ما بناسبني», «ليش هيك؟» ──────────────

  /// The exercises of an opened day, each with «ما بناسبني».
  Widget _previewDayExercises(RoutineModel r) {
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 13.w, bottom: 1.4.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final e in r.exercises)
            Padding(
              padding: EdgeInsets.only(bottom: 0.6.h),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.shownName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          '\u2066${e.sets} × ${e.reps}\u2069',
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            color: Colors.white.withValues(alpha: 0.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => _previewSwap(r, e),
                    child: Text(
                      L.t('Not for me', 'ما بناسبني'),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.orange,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// «ما بناسبني» before the plan starts: the reason, a fitting alternative,
  /// and the swap saved into the plan — the same as "for good" from inside a
  /// workout (there is no "just today" here).
  Future<void> _previewSwap(RoutineModel r, RoutineExercise old) async {
    final choice = await askNotForMe(
      context,
      exerciseLabel: old.shownName,
      allowToday: false,
    );
    if (choice == null || !mounted) return;
    final picked =
        await ExerciseSwapSheet.show(context, old.name, reason: choice.reason);
    if (picked == null || !mounted || picked.name == old.name) return;
    final list = [...r.exercises];
    final at = list.indexWhere((e) => e.name == old.name);
    if (at < 0) return;
    list[at] = RoutineExercise(
      name: picked.name,
      sets: old.sets,
      reps: old.reps,
      weight: 0,
      restTime: old.restTime,
      note: old.note,
      muscleGroup: picked.targetMuscleGroup,
    );
    ref
        .read(msRoutinesProvider.notifier)
        .updateRoutine(r.id, r.copyWith(exercises: list));
    final me = ref.read(currentUserModelProvider).asData?.value;
    final uid = me?.uid ?? ref.read(authStateProvider).asData?.value?.uid;
    if (uid != null) {
      unawaited(rememberNotForMe(ref, uid, old.name, choice)
          .catchError((Object _) {}));
      final gymId = me?.gymId ?? '';
      if (choice.reason == NotForMe.missing && gymId.isNotEmpty) {
        unawaited(ref
            .read(gymMissingRepositoryProvider)
            .vote(gymId, uid, old.name)
            .catchError((Object _) {}));
      }
    }
    if (mounted) {
      AppSnackbar.success(
        context,
        L.t('Swapped — it won\'t come back in your plan',
            'تبدّل، وما رح يرجع بخطتك ✅'),
      );
    }
  }

  /// «ليش هيك؟» — a few lines on why this plan looks the way it does
  /// (plan_explainer.dart), from the same inputs the engine used.
  Widget _buildPlanWhy(List<RoutineModel> routines) {
    final setup = ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final profile = ref.watch(trainingProfileProvider);
    final plan = ref.watch(generatedPlanProvider);
    final health = ref.watch(healthScreenProvider).asData?.value;
    final prefs =
        ref.watch(exercisePrefsProvider).asData?.value ?? ExercisePrefs.empty;
    final now = DateTime.now();
    final ids = {
      for (final d in plan)
        if (!d.isRest && d.assignedRoutineId != null) d.assignedRoutineId!,
    };
    final days = [for (final r in routines) if (ids.contains(r.id)) r];
    final exs = [for (final r in days) ...r.exercises];
    final split = resolvedSplit(setup.splitType, setup.daysPerWeek);
    final lines = planReasons(PlanFacts(
      days: setup.daysPerWeek,
      split: split,
      goal: profile.normalizedGoal,
      level: WorkoutPlanEngine.normalizeLevel(setup.experienceLevel),
      weeklyHits: setup.splitType == 'custom'
          ? const {}
          : WorkoutPlanEngine.weeklyHitsForSplit(setup.daysPerWeek, split),
      sessionMinutes: setup.sessionMinutesOn(now),
      exercisesPerDay: days.isEmpty ? 0 : (exs.length / days.length).round(),
      reps: mostCommon(exs.map((e) => e.reps)) ?? '',
      restSeconds: mostCommon(exs.map((e) => e.restTime)) ?? 0,
      place: setup.placeOn(now),
      homeEquipment: setup.kitOn(now),
      injuries: [
        for (final id in health?.knownInjuryAreas ?? const <String>[])
          if (injuryById(id) case final t?) _isAr ? t.ar : t.en,
      ],
      painMovements: [
        for (final m in health?.painMovementsNow ?? const <String>[])
          if (painMovementById(m) case final pm?) _isAr ? pm.ar : pm.en,
      ],
      focusMuscles: [for (final m in setup.focusMuscles) _categoryLabel(m)],
      lowRecovery: profile.lowRecovery,
      excludedCount: prefs.excluded.length,
      introWeek: ref.watch(introWeekProvider).active,
    ));
    if (lines.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Hp.orange.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(4.5.w),
        border: Border.all(color: Hp.orange.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            AppGlyph(PhosphorIconsDuotone.lightbulb,
                color: Hp.orangeText, size: 18.sp),
            SizedBox(width: 2.w),
            Text(
              L.t('Why this plan?', 'ليش هيك؟'),
              style: TextStyle(
                fontSize: 15.5.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
          ]),
          SizedBox(height: 1.h),
          for (final l in lines)
            Padding(
              padding: EdgeInsets.only(bottom: 0.8.h),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: 0.9.h),
                    child: Container(
                      width: 1.4.w,
                      height: 1.4.w,
                      decoration: const BoxDecoration(
                        color: Hp.orange,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  SizedBox(width: 2.4.w),
                  Expanded(
                    child: Text(
                      l,
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: Hp.inkSoft,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Text(
            L.t('Tap a day to see its exercises and swap any you don\'t want.',
                'اضغط على أي يوم لتشوف تمارينه وتبدّل اللي ما بناسبك.'),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: Hp.orangeText,
            ),
          ),
        ],
      ),
    );
  }

  // ─── AI Insight card ────────────────────────────────────────────────────────

  /// The days step's coach tip, written by NEXUS's own model from the
  /// player's goal, level and body. While it thinks the card says so; when
  /// the model is off or fails it falls back to the built-in sentence.
  Widget _buildDaysCoachTip(SplitSetupData setup) {
    final profile = ref.watch(trainingProfileProvider);
    final metrics = ref.watch(bodyMetricsProvider).asData?.value;
    final input = (
      goal: profile.normalizedGoal,
      level: WorkoutPlanEngine.normalizeLevel(setup.experienceLevel),
      gender: profile.gender,
      age: profile.age,
      weightKg: profile.weight.round(),
      heightCm: (metrics?.height ?? 0).round(),
      arabic: _isAr,
    );
    final tip = ref.watch(coachDaysTipProvider(input));
    final List<InlineSpan> body = tip.when(
      data: (text) => text != null
          ? [TextSpan(text: text)]
          : _fallbackDaysTip(),
      error: (_, _) => _fallbackDaysTip(),
      loading: () => [
        TextSpan(
          text: _isAr ? 'بيجهّز نصيحتك…' : 'writing your tip…',
          style: TextStyle(color: Hp.inkSoft.withValues(alpha: 0.6)),
        ),
      ],
    );
    return _buildAIInsight(body);
  }

  /// The sentence the card had before the model wrote it.
  List<InlineSpan> _fallbackDaysTip() => [
        TextSpan(
            text: _isAr
                ? 'لخسارة الدهون وبناء العضل، '
                : 'For fat loss + muscle gain, '),
        TextSpan(
          text: _isAr ? '4 أيام' : '4 days',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        TextSpan(
            text: _isAr
                ? ' هي الأمثل. حجم كافٍ مع وقت استشفاء مناسب.'
                : ' is optimal. Enough volume with proper recovery time.'),
      ];

  Widget _buildAIInsight(List<InlineSpan> body) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Hp.orange.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(4.5.w),
        border: Border.all(
          color: Hp.orange.withValues(alpha: 0.25),
          width: 0.5,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The app icon — its white mark on a tile in the new indigo, so
          // the coach speaks as the app (as the AI chat's avatar does).
          Container(
            width: 7.w,
            height: 7.w,
            padding: EdgeInsets.all(1.6.w),
            decoration: BoxDecoration(
              color: Hp.orange,
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: Image.asset(
              'assets/images/nexus_logo_white.png',
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => Image.asset(
                'assets/images/nexus_logo.png',
                fit: BoxFit.contain,
                color: Colors.white,
              ),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: RichText(
              text: TextSpan(
                // FIX: removed hardcoded fontFamily: 'Inter'
                style: TextStyle(
                  fontSize: 14.sp,
                  // Was #0C447C — navy, only legible on the blue card this
                  // panel used to be. On the orange wash it has to be ink.
                  color: Hp.inkSoft,
                  height: 1.55,
                ),
                children: [
                  TextSpan(
                    text: _isAr ? 'المدرب الذكي: ' : 'AI Coach: ',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  ...body,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Bottom CTA ─────────────────────────────────────────────────────────────

  Widget _buildBottomCTA() {
    String btnText = _isAr ? 'متابعة' : 'Continue';
    if (_currentPage == 0) btnText = _isAr ? 'متابعة ← ملفك التدريبي' : 'Continue → Your Profile';
    if (_currentPage == 1) btnText = _isAr ? 'متابعة ← اختر الأيام' : 'Continue → Choose Days';
    if (_currentPage == 2) btnText = _isAr ? 'متابعة ← اختر التقسيم' : 'Continue → Choose Split';
    if (_currentPage == 3) btnText = _isAr ? 'متابعة ← حدّد الأيام' : 'Continue → Pick Days';
    if (_currentPage == 4) btnText = _isAr ? 'متابعة ← تأكيد الذكاء' : 'Continue → AI Confirmation';
    if (_currentPage == 5) btnText = _isAr ? 'يلا نبدأ — افتح اللوحة' : "Let's Go — Open Dashboard";

    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    bool canContinue = true;

    if (_currentPage == 0) {
      if (setupData.experienceLevel.isEmpty) {
        canContinue = false;
      }
    } else if (_currentPage == 1) {
      // Every question answered; at least two free days (the plans start at
      // two a week); and the basics — height, weight, gender, birth date,
      // goal — the plan is computed from (filled in from the profile when
      // they are already there). The questionnaire comes before the first
      // plan, not after it.
      final health = ref.watch(healthScreenProvider).asData?.value;
      final q = ref.watch(planQuestionnaireProvider);
      if (!q.loaded || q.basicsMissing) canContinue = false;
      if (setupData.yearsTraining < 0 ||
          setupData.sleepBucket < 0 ||
          setupData.availableDays.length < 2 ||
          health == null ||
          !HealthScreen.questions.every(health.answers.containsKey)) {
        canContinue = false;
      }
    } else if (_currentPage == 3) {
      // A split locked for this player (level / home) can't be carried
      // through — e.g. picked before the level was changed on step 1.
      final validSplits = _getSplitsForDays(
        setupData.daysPerWeek,
      )
          .map((s) => s['id'] as String)
          .where((id) => _lockText(id, setupData) == null)
          .toList();
      validSplits.add('custom');
      if (!validSplits.contains(setupData.splitType)) {
        canContinue = false;
      }
    } else if (_currentPage == 4) {
      if (setupData.trainingDays.length != setupData.daysPerWeek) {
        canContinue = false;
      }
    }

    return Container(
      padding: EdgeInsets.fromLTRB(4.8.w, 2.h, 4.8.w, 13.h),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Hp.ground, Hp.ground.withValues(alpha: 0.0)],
          stops: const [0.7, 1.0],
        ),
      ),
      child: ElevatedButton(
        onPressed: canContinue ? _onContinuePressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: !canContinue
              ? Hp.line
              : Hp.orange,
          padding: EdgeInsets.symmetric(vertical: 2.4.h),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(99),
          ),
          elevation: 0,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_currentPage == 5)
              Padding(
                padding: EdgeInsetsDirectional.only(end: 2.w),
                child: AppGlyph(
                  PhosphorIconsDuotone.rocketLaunch,
                  color: Colors.white,
                  size: 16.sp,
                ),
              ),
            Text(
              btnText,
              style: TextStyle(
                fontSize: 17.sp,
                fontWeight: FontWeight.w800,
                color: !canContinue ? Hp.muted : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Routine details sheet ──────────────────────────────────────────────────

  void _showRoutineDetails(String routineId, BuildContext context) {
    final routines = ref.read(resolvedRoutinesProvider);
    // FIX: show SnackBar instead of silently swallowing the error
    final matches = routines.where((r) => r.id == routineId).toList();
    if (matches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('routine_details_not_available'.tr(context))),
      );
      return;
    }
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _buildRoutineDetailsSheet(matches.first),
    );
  }

  Widget _buildRoutineDetailsSheet(RoutineModel routine) {
    return Container(
      height: 70.h,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(5.w),
            decoration: BoxDecoration(
              color: Hp.ink,
              borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // FIX: withOpacity → withValues
                      Text(
                        _workoutTitle(routine.category),
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.5),
                          letterSpacing: 0.5,
                        ),
                      ),
                      SizedBox(height: 0.5.h),
                      Text(
                        _workoutTitle(routine.routineName),
                        style: TextStyle(
                          fontSize: 19.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    padding: EdgeInsets.all(2.w),
                    // FIX: withOpacity → withValues
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
                      color: Colors.white,
                      size: 16.sp,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.all(5.w),
              itemCount: routine.exercises.length,
              itemBuilder: (ctx, idx) {
                final ex = routine.exercises[idx];
                return Padding(
                  padding: EdgeInsets.only(bottom: 2.h),
                  child: Row(
                    children: [
                      Container(
                        width: 11.w,
                        height: 11.w,
                        decoration: BoxDecoration(
                          color: Hp.fill,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${idx + 1}',
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w800,
                            color: Hp.ink,
                          ),
                        ),
                      ),
                      SizedBox(width: 3.5.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              // shownName drops the "Video Exercise Guide"
                              // tail the catalogue carries.
                              ex.shownName,
                              style: TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                                color: Hp.ink,
                              ),
                            ),
                            SizedBox(height: 0.3.h),
                            Text(
                              [
                                '${ex.sets} Sets × ${ex.reps}',
                                if (ex.muscleGroup != null &&
                                    ex.muscleGroup!.isNotEmpty)
                                  _muscleLabel(ex.muscleGroup!),
                                if (ex.weight > 0)
                                  ref.read(weightUnitProvider).withUnit(ex.weight),
                              ].join('  ·  '),
                              style: TextStyle(
                                fontSize: 12.sp,
                                color: Hp.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
