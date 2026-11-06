part of '../workout_plan_engine.dart';

/// Ordered list of muscle-category groups per training day for a given split.
List<List<String>> _categoryMapping(int days, String splitType) {
  var split = splitType;
  if (split == 'ai_decide' || split == 'ai') {
    if (days <= 3) {
      split = 'fb';
    } else if (days == 4) {
      split = 'ul';
    } else if (days == 5) {
      // Upper / Lower / Push / Pull / Legs: every muscle twice a week.
      // (A bro split hits each muscle once, and twice a week grows more.)
      split = 'ul_ppl';
    } else {
      split = 'ppl';
    }
  }

  if (split == 'ul_ppl') {
    if (days >= 5) {
      return [
        ['Upper Body'],
        ['Lower Body'],
        ['Push'],
        ['Pull'],
        ['Lower Body'],
      ];
    }
    if (days >= 2) return [['Upper Body'], ['Lower Body']];
    return [['Full Body']];
  }

  // Push / Pull / Legs, then an Upper and a Lower day — what the setup
  // offers it as for five days. Every muscle twice a week, legs included.
  //
  // It used to fall in with Upper / Lower below, so a 5-day week came out
  // Upper, Lower, Upper, Lower, Upper: three upper days, two leg days and
  // no Push or Pull day at all, under a name that promised both.
  if (split == 'ppl_ul') {
    if (days >= 5) {
      return [
        ['Push'],
        ['Pull'],
        ['Lower Body'],
        ['Upper Body'],
        ['Lower Body'],
      ];
    }
    if (days >= 3) return [['Push'], ['Pull'], ['Lower Body']];
    if (days == 2) return [['Upper Body'], ['Lower Body']];
    return [['Full Body']];
  }

  // Seven days, no rest day (advanced only): Push / Pull / Legs twice, and
  // a seventh day for the arms — small muscles, little whole-body fatigue.
  // Every muscle at least twice a week.
  //
  // It used to borrow the 5-day bro split and loop it: Chest, Back,
  // Shoulders, Legs, Arms, Chest, Back — chest and back twice, legs and
  // shoulders once.
  if (split == 'advanced' && days >= 7) {
    return [
      ['Push'],
      ['Pull'],
      ['Lower Body'],
      ['Push'],
      ['Pull'],
      ['Lower Body'],
      ['Arms'],
    ];
  }

  if (split == 'ppl') {
    if (days >= 3) return [['Push'], ['Pull'], ['Lower Body']];
    if (days == 2) return [['Upper Body'], ['Lower Body']];
    return [['Full Body']];
  } else if (split == 'upper_lower' || split == 'ul') {
    if (days >= 2) return [['Upper Body'], ['Lower Body']];
    return [['Full Body']];
  } else if (split == 'full_body' || split == 'fb') {
    return [
      ['Full Body'],
      ['Full Body'],
      ['Full Body'],
    ];
  } else if (split == 'bro_split' || split == 'advanced') {
    if (days >= 5) {
      return [
        ['Chest'],
        ['Back'],
        ['Shoulders'],
        ['Lower Body'],
        ['Arms'],
      ];
    }
    if (days == 4) {
      return [
        ['Chest'],
        ['Back'],
        ['Shoulders & Arms'],
        ['Lower Body'],
      ];
    }
    if (days == 3) return [['Push'], ['Pull'], ['Lower Body']];
    if (days == 2) return [['Upper Body'], ['Lower Body']];
    return [['Full Body']];
  } else if (split == 'custom') {
    // Custom is handled elsewhere (player picks per day); fall back to FB.
    return [['Full Body']];
  }
  return [['Full Body']];
}

String _titleForCategories(List<String> categories) {
  if (categories.contains('Push')) return 'Push Day';
  if (categories.contains('Pull')) return 'Pull Day';
  if (categories.contains('Upper Body')) return 'Upper Body';
  if (categories.contains('Lower Body')) return 'Lower Body';
  if (categories.contains('Full Body')) return 'Full Body';
  if (categories.contains('Arms')) return 'Arms Day';
  if (categories.contains('Shoulders & Arms')) return 'Shoulders & Arms';
  if (categories.contains('Legs')) return 'Leg Day';
  if (categories.isEmpty) return 'Workout';
  return '${categories.first} Day';
}

String _titleForCustom(List<String> muscles) {
  if (muscles.isEmpty) return 'Workout';
  if (muscles.length == 1) return '${muscles.first} Day';
  if (muscles.length >= 6) return 'Full Body';
  return muscles.take(2).join(' & ');
}

String _weekdayName(int weekday) => _weekdays[weekday - 1];

// ──────────────────────────────────────────────────────────────────────
// Exercise-selection scoring: rank every candidate by how good it is FOR
// THIS PLAYER instead of taking whatever sits first in the catalog.
// ──────────────────────────────────────────────────────────────────────
