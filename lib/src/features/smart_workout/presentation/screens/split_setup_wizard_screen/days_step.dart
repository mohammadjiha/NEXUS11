part of '../split_setup_wizard_screen.dart';

extension _DaysStep on _SplitSetupWizardScreenState {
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
          1 => L.t('once', 'مرة'),
          2 => L.t('twice', 'مرتين'),
          _ => L.t('$n times', '$n مرات'),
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

  /// «التطبيق يختار لك» while [FeatureFlags.aiSplitPick] is off: the app's
  /// pick for the number of days, named.
  String _appPickDesc(int days) {
    final week = WorkoutPlanEngine.weekForSplit(days, 'ai_decide');
    if (week.isEmpty) {
      return _isAr
          ? 'التطبيق بيختار التقسيم حسب عدد أيامك.'
          : 'The app picks the split for your number of days.';
    }
    final words = [for (final d in week) _dayWord(d)];
    final daysText = words.toSet().length == 1
        ? '${words.first} ×${words.length}'
        : words.join(' · ');
    final freq = _frequencyText(
        WorkoutPlanEngine.weeklyHitsForSplit(days, 'ai_decide'));
    return _isAr
        ? 'لـ$days أيام: $daysText${freq.isEmpty ? '' : ' — $freq'}.'
        : 'For $days days: $daysText${freq.isEmpty ? '' : ' — $freq'}.';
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
    // FeatureFlags.aiSplitPick off: not offered, except where it is the
    // only ready-made split (7 days, not advanced) — then the app picks.
    if (FeatureFlags.aiSplitPick) {
      options.add({
        'id': 'ai_decide',
        'icon': PhosphorIconsDuotone.lightbulb,
        'title': _isAr ? 'الذكاء يختار لك' : 'Let the AI pick',
        'desc': _autoPickDesc(days),
        'bg': Hp.blueBg,
        'ai': true,
      });
    } else if (days >= 7) {
      options.add({
        'id': 'ai_decide',
        'icon': PhosphorIconsDuotone.lightbulb,
        'title': _isAr ? 'التطبيق يختار لك' : 'Let the app pick',
        'desc': _appPickDesc(days),
        'bg': Hp.blueBg,
        'ai': false,
      });
    }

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
}
