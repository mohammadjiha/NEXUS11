import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/cupertino.dart';

import '../../../core/utils/subscription_dates.dart' as subscription_dates;
import '../../trial/domain/trial_info.dart';

// Normalizes any phone number to E.164 Jordan format (+962XXXXXXXXX) before
// it's ever persisted. Without this, numbers get stored in whatever raw
// shape the user/admin typed them ("0791234567", "791234567",
// "+962791234567", ...), which silently breaks forgot-password-via-phone
// (the Cloud Function looks up accountRecovery by a digits-only key derived
// from the *verified* E.164 Auth phone, so a raw/differently-formatted
// stored number produces a mismatching key). Called from UserModel.toMap()
// so every write path that serializes through the model gets this for free.
String? normalizePhoneForStorage(String? input) {
  if (input == null) return null;
  var v = input.trim().replaceAll(RegExp(r'[\s()-]'), '');
  if (v.isEmpty) return null;
  if (v.startsWith('00')) v = '+${v.substring(2)}';
  if (v.startsWith('+')) return v;
  if (v.startsWith('962')) return '+$v';
  if (v.startsWith('0')) return '+962${v.substring(1)}';
  return '+962$v';
}

class UserModel {
  final String uid;
  final String email;
  final String? firstName;
  final String? lastName;
  final String? phone;
  final String? gymId;
  final String? gymCode;
  final String? role; // 'player', 'coach', 'owner', 'independent'
  final String? photoUrl;

  /// One of the bundled avatar ids ("avatar_07"), or null.
  ///
  /// Ranks BELOW [photoUrl] everywhere it's drawn: an uploaded photo is a
  /// picture of the actual person, and picking an avatar must not silently
  /// discard a photo they cropped and uploaded. See UserAvatar.
  final String? avatarId;
  final String? authProvider;
  final double? weight;
  final double? height;
  final int? age;
  final String? goal;
  final String? gender;
  final double? bodyFat;
  final DateTime? dateOfBirth;
  final double? muscleMass;
  final String? fitnessLevel;
  final String? trainingMode;
  final String? assignedCoachUid;
  final String? assignedCoachName;
  final String? subscriptionPlan;
  final double? discountAmount;
  final String? paymentMethod;
  final bool temporaryPasswordSet;
  final String? temporaryPassword;
  final String? authEmail;   // actual Firebase Auth email (may differ from display email)
  final bool emailVerified;
  final DateTime createdAt;
  final DateTime? updatedAt;

  // New Admin/Coach fields
  final DateTime? subscriptionStart;
  final DateTime? subscriptionEnd;
  final double? totalAmount;
  final double? amountPaid;
  final double? amountRemaining;
  final String? registeredBy;
  final DateTime? lastLogin;
  final String? deviceInfo;
  final String? appVersion;
  final bool isActive;
  final int trophies;
  
  // Trophy system
  final String trophyLevel;           // none | bronze | silver | gold | diamond
  final int longestStreak;
  final String? lastWorkoutDate;      // YYYY-MM-DD
  final int strengthPoints;           // PR-based score for strength leaderboard
  final Map<String, double>? personalRecords; // exerciseName → maxKg

  /// The heaviest lift across [personalRecords], as a single number.
  ///
  /// Derived, not entered. It exists as its own field because the leaderboard
  /// reads publicProfiles — a document that deliberately does NOT carry
  /// personalRecords: that map is a training history, and "what can they
  /// lift" is one number. Zero on a UserModel built from users/{uid}, where
  /// the map is present and the board is not what is being drawn.
  final double maxWeight;

  // Stats
  final int currentStreak;
  final int totalSessionsCompleted;
  final double adherenceScore;
  final double weightProgress;

  // Commission tracking
  final double? commissionPaid;

  // Subscription freeze
  final bool isFrozen;
  final DateTime? frozenAt;
  final int freezeDays;
  final String? freezeReason;

  // ── Pro features ──────────────────────────────────────────────────────────
  //
  // Both off by default; the super admin turns them on per player from the web
  // panel, or for a whole gym on the gym document. Either being true unlocks
  // the feature — see proFeatures_provider.dart.
  //
  // Deliberately absent from firestore.rules' selfEditableFields(), and
  // excluded from the gym-owner write branch, for the same reason adsDisabled
  // is: every other field a player or owner can write only describes them,
  // whereas these decide what the product gives away for free.
  //
  // These replace the single `proCameraAnalysis` flag. It gated
  // ai_coach_live_screen only — while ai_tracking_screen, which is the same
  // camera and the same pose analysis, had no gate at all and was reachable
  // from the hub and from a push notification. One flag covering one of two
  // doors is not a gate. Nobody had the old flag set, so it is simply gone
  // rather than carried forward.

  /// AI food photo -> calories and macros.
  final bool proFoodScan;

  /// AI camera form analysis: recording yourself lifting and being scored.
  final bool proFormCheck;

  /// The AI coach's daily meal plan (nutrition tab). Read-only here — only
  /// the super admin sets it, so it is deliberately NOT in toMap(): a client
  /// save of the whole profile must never be able to write it.
  final bool proAiCoachPlan;

  /// Ad-free for THIS player, set by the super admin from the web panel.
  ///
  /// Deliberately absent from firestore.rules' selfEditableFields(), so a
  /// player cannot grant it to themselves — every other field they can write
  /// only describes them, whereas this one decides whether the app earns
  /// anything from them.
  ///
  /// Distinct from the gym-wide switch on the gym doc: either one being true
  /// hides ads. See AdManager.isUserPremium.
  final bool adsDisabled;

  // Community moderation (App Store Guideline 1.2): UIDs this user has blocked.
  // Their posts/comments are hidden from this user's community feed.
  final List<String> blockedUsers;

  /// What this person cannot eat, in their own words.
  ///
  /// Free text, not a checklist. A fixed vocabulary would be wrong in Arabic,
  /// wrong for "سمك ما عدا التونة", and wrong for anything a small kitchen
  /// actually needs told. It is copied onto every meal order so the kitchen
  /// is told without the player having to remember — see MealOrder.allergies.
  final String allergies;

  /// When the player last confirmed their body data ("still 82 kg?"). Read
  /// for the staff lists; written only by markBodyDataConfirmed, and NOT by
  /// toMap — a staff save of this model must not move it.
  final DateTime? bodyConfirmedAt;

  /// Adaptive coaching (server-written, read-only here): how many plan
  /// suggestions are waiting for a decision, and when the player last
  /// flagged pain after a workout. Never written by the app — not in toMap.
  final int pendingPlanSuggestions;
  final DateTime? lastPainFlagAt;

  /// A "yes" on the health check before an automatic plan that no coach has
  /// cleared since (healthScreen vs healthClearance — see
  /// health_screen_provider.dart). Read-only here, not in toMap.
  final bool healthNeedsReview;

  /// An injury the app is training around on the player's word alone
  /// («إصابة ثانية» + the movement that hurts): the plan runs, and the coach
  /// is asked to look (HealthScreen.needsLook).
  final bool healthLookWanted;

  /// Injury areas from the health check (kPainRegions ids), while the
  /// injury answer is "yes" — the automatic plan trains around them; the
  /// coach sees them. Read-only here, not in toMap.
  final List<String> healthInjuryAreas;

  /// The super admin made this coach a reviewer of the exercise facts the
  /// plan engine uses (exerciseMeta). Read-only here, not in toMap.
  final bool exerciseReviewer;

  /// 'trial' for an account made from «طلب تجربة NEXUS», 'member' once a
  /// club linked it; null for every other account. Server-written only
  /// (reviewTrialRequest / onTrialAccountJoinedGym) — not in toMap.
  final String? accountType;

  /// The trial's status, length, features and dates (see [TrialInfo]).
  /// Server-written only — not in toMap.
  final TrialInfo? trial;

  /// An account still on its trial (not yet linked to a club).
  bool get isTrialAccount => accountType == 'trial' && trial != null;

  /// Over once its end day is over (an end saved at midnight counts as the
  /// whole of that day) — the same rule the router and the rules use.
  bool get isSubscriptionExpired =>
      subscription_dates.isSubscriptionOver(subscriptionEnd);

  /// Frozen AND the freeze still running: a freeze lifts by itself once
  /// frozenAt + freezeDays has passed. [isFrozen] is the stored flag.
  bool get isFreezeActive => subscription_dates.isFreezeActive(
        isFrozen: isFrozen,
        frozenAt: frozenAt,
        freezeDays: freezeDays,
      );

  UserModel({
    required this.uid,
    required this.email,
    this.firstName,
    this.lastName,
    this.phone,
    this.gymId,
    this.gymCode,
    this.role,
    this.photoUrl,
    this.avatarId,
    this.authProvider,
    this.weight,
    this.height,
    this.age,
    this.goal,
    this.gender,
    this.bodyFat,
    this.dateOfBirth,
    this.muscleMass,
    this.fitnessLevel,
    this.trainingMode,
    this.assignedCoachUid,
    this.assignedCoachName,
    this.subscriptionPlan,
    this.discountAmount = 0.0,
    this.paymentMethod,
    this.temporaryPasswordSet = false,
    this.temporaryPassword,
    this.authEmail,
    this.emailVerified = false,
    required this.createdAt,
    this.updatedAt,
    this.subscriptionStart,
    this.subscriptionEnd,
    this.totalAmount = 0.0,
    this.amountPaid = 0.0,
    this.amountRemaining = 0.0,
    this.registeredBy,
    this.lastLogin,
    this.deviceInfo,
    this.appVersion,
    this.isActive = true,
    this.trophies = 0,
    this.trophyLevel = 'none',
    this.longestStreak = 0,
    this.lastWorkoutDate,
    this.strengthPoints = 0,
    this.maxWeight = 0,
    this.personalRecords,
    this.currentStreak = 0,
    this.totalSessionsCompleted = 0,
    this.adherenceScore = 0.0,
    this.weightProgress = 0.0,
    this.isFrozen = false,
    this.frozenAt,
    this.freezeDays = 0,
    this.freezeReason,
    this.commissionPaid,
    this.proFoodScan = false,
    this.proFormCheck = false,
    this.proAiCoachPlan = false,
    this.adsDisabled = false,
    this.blockedUsers = const [],
    this.allergies = '',
    this.bodyConfirmedAt,
    this.pendingPlanSuggestions = 0,
    this.lastPainFlagAt,
    this.healthNeedsReview = false,
    this.healthLookWanted = false,
    this.healthInjuryAreas = const [],
    this.exerciseReviewer = false,
    this.accountType,
    this.trial,
  });

  Map<String, dynamic> toMap() => {
    'uid': uid,
    'email': email,
    'firstName': firstName,
    'lastName': lastName,
    'phone': normalizePhoneForStorage(phone),
    'gymId': gymId,
    'gymCode': gymCode,
    'role': role,
    'photoUrl': photoUrl,
    'avatarId': avatarId,
    'authProvider': authProvider,
    'weight': weight,
    'height': height,
    'age': age,
    'goal': goal,
    'gender': gender,
    'bodyFat': bodyFat,
    'dateOfBirth': dateOfBirth == null
        ? null
        : Timestamp.fromDate(dateOfBirth!),
    'muscleMass': muscleMass,
    'fitnessLevel': fitnessLevel,
    'trainingMode': trainingMode,
    'assignedCoachUid': assignedCoachUid,
    'assignedCoachName': assignedCoachName,
    'subscriptionPlan': subscriptionPlan,
    'discountAmount': discountAmount,
    'paymentMethod': paymentMethod,
    'temporaryPasswordSet': temporaryPasswordSet,
    'temporaryPassword':    temporaryPassword,
    if (authEmail != null) 'authEmail': authEmail,
    'emailVerified': emailVerified,
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': updatedAt == null ? null : Timestamp.fromDate(updatedAt!),
    'subscriptionStart': subscriptionStart == null
        ? null
        : Timestamp.fromDate(subscriptionStart!),
    'subscriptionEnd': subscriptionEnd == null
        ? null
        : Timestamp.fromDate(subscriptionEnd!),
    'totalAmount': totalAmount,
    'amountPaid': amountPaid,
    'amountRemaining': amountRemaining,
    'registeredBy': registeredBy,
    'lastLogin': lastLogin == null ? null : Timestamp.fromDate(lastLogin!),
    'deviceInfo': deviceInfo,
    'appVersion': appVersion,
    'isActive': isActive,
    'trophies': trophies,
    'cups': trophies,
    'trophyLevel': trophyLevel,
    'longestStreak': longestStreak,
    if (lastWorkoutDate != null) 'lastWorkoutDate': lastWorkoutDate,
    'strengthPoints': strengthPoints,
    'maxWeight': maxWeight,
    if (personalRecords != null) 'personalRecords': personalRecords,
    'currentStreak': currentStreak,
    'totalSessionsCompleted': totalSessionsCompleted,
    'adherenceScore': adherenceScore,
    'weightProgress': weightProgress,
    'isFrozen': isFrozen,
    'frozenAt': frozenAt == null ? null : Timestamp.fromDate(frozenAt!),
    'freezeDays': freezeDays,
    'freezeReason': freezeReason,
    'commissionPaid': commissionPaid,
    'proFoodScan': proFoodScan,
    'proFormCheck': proFormCheck,
    'adsDisabled': adsDisabled,
    'blockedUsers': blockedUsers,
    'allergies': allergies,
  };

  factory UserModel.fromMap(Map<String, dynamic> map) {
    try {
      return UserModel(
        uid: map['uid'] as String,
        email: map['email'] as String? ?? '',
        firstName: map['firstName'] as String?,
        lastName: map['lastName'] as String?,
        phone: map['phone'] as String?,
        gymId: map['gymId'] as String?,
        gymCode: map['gymCode']?.toString(),
        role: map['role'] as String?,
        photoUrl: map['photoUrl'] as String?,
        avatarId: map['avatarId'] as String?,
        authProvider: map['authProvider'] as String?,
        weight: (map['weight'] as num?)?.toDouble(),
        height: (map['height'] as num?)?.toDouble(),
        age: (map['age'] as num?)?.toInt(),
        goal: map['goal'] as String?,
        gender: map['gender'] as String?,
        bodyFat: (map['bodyFat'] as num?)?.toDouble(),
        dateOfBirth: _parseDate(map['dateOfBirth']),
        muscleMass: (map['muscleMass'] as num?)?.toDouble(),
        fitnessLevel: map['fitnessLevel'] as String?,
        trainingMode: map['trainingMode'] as String?,
        assignedCoachUid: map['assignedCoachUid'] as String?,
        assignedCoachName: map['assignedCoachName'] as String?,
        subscriptionPlan: map['subscriptionPlan'] as String?,
        discountAmount: (map['discountAmount'] as num?)?.toDouble() ?? 0.0,
        paymentMethod: map['paymentMethod'] as String?,
        temporaryPasswordSet: map['temporaryPasswordSet'] as bool? ?? false,
        temporaryPassword:    map['temporaryPassword']    as String?,
        authEmail:            map['authEmail']            as String?,
        emailVerified:        map['emailVerified']        as bool? ?? false,
        createdAt: _parseDate(map['createdAt']) ?? DateTime.now(),
        updatedAt: _parseDate(map['updatedAt']),
        subscriptionStart: _parseDate(map['subscriptionStart']),
        subscriptionEnd: _parseDate(map['subscriptionEnd']),
        totalAmount: (map['totalAmount'] as num?)?.toDouble() ?? 0.0,
        amountPaid: (map['amountPaid'] as num?)?.toDouble() ?? 0.0,
        amountRemaining: (map['amountRemaining'] as num?)?.toDouble() ?? 0.0,
        registeredBy: map['registeredBy'] as String?,
        lastLogin: _parseDate(map['lastLogin']),
        deviceInfo: map['deviceInfo'] as String?,
        appVersion: map['appVersion'] as String?,
        isActive: map['isActive'] as bool? ?? true,
        trophies:
            _parseInt(map['trophies']) ??
            _parseInt(map['cups']) ??
            _parseInt(map['rank']) ??
            _parseInt(map['rankPoints']) ??
            0,
        trophyLevel:       map['trophyLevel'] as String? ?? 'none',
        longestStreak:     _parseInt(map['longestStreak']) ?? 0,
        lastWorkoutDate:   map['lastWorkoutDate'] as String?,
        strengthPoints:    _parseInt(map['strengthPoints']) ?? 0,
        maxWeight:         _parseDouble(map['maxWeight']) ?? 0,
        personalRecords:   (map['personalRecords'] as Map<String, dynamic>?)
            ?.map((k, v) => MapEntry(k, (v as num).toDouble())),
        currentStreak: _parseInt(map['currentStreak']) ?? 0,
        totalSessionsCompleted: _parseInt(map['totalSessionsCompleted']) ?? 0,
        adherenceScore: (map['adherenceScore'] as num?)?.toDouble() ?? 0.0,
        weightProgress: (map['weightProgress'] as num?)?.toDouble() ?? 0.0,
        isFrozen: map['isFrozen'] as bool? ?? false,
        frozenAt: _parseDate(map['frozenAt']),
        freezeDays: _parseInt(map['freezeDays']) ?? 0,
        freezeReason: map['freezeReason'] as String?,
        commissionPaid: (map['commissionPaid'] as num?)?.toDouble(),
        proFoodScan: map['proFoodScan'] as bool? ?? false,
        proFormCheck: map['proFormCheck'] as bool? ?? false,
        proAiCoachPlan: map['proAiCoachPlan'] as bool? ?? false,
        // Absent on every account created before this shipped, and absent
        // means "shows ads" — the safe default is the revenue-preserving one.
        adsDisabled: map['adsDisabled'] as bool? ?? false,
        blockedUsers: (map['blockedUsers'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        allergies: map['allergies'] as String? ?? '',
        bodyConfirmedAt: _parseDate(map['bodyConfirmedAt']),
        pendingPlanSuggestions:
            (map['pendingPlanSuggestions'] as num?)?.toInt() ?? 0,
        lastPainFlagAt: _parseDate(map['lastPainFlagAt']),
        healthNeedsReview: _healthNeedsReview(map),
        healthLookWanted: _healthLookWanted(map),
        healthInjuryAreas: _healthInjuryAreas(map),
        exerciseReviewer: map['exerciseReviewer'] == true,
        accountType: map['accountType'] as String?,
        trial: TrialInfo.fromMap(map['trial']),
      );
    } catch (e, stack) {
      // Log parse failures to Crashlytics / debug console — no local file I/O.

      debugPrint('UserModel.fromMap error: $e\n$stack');
      rethrow;
    }
  }

  static List<String> _healthInjuryAreas(Map<String, dynamic> map) {
    final hs = map['healthScreen'];
    if (hs is! Map) return const [];
    final answers = hs['answers'];
    if (answers is! Map || answers['injury'] != true) return const [];
    final areas = hs['injuryAreas'];
    return areas is List ? areas.whereType<String>().toList() : const [];
  }

  static bool _healthLookWanted(Map<String, dynamic> map) {
    final hs = map['healthScreen'];
    if (hs is! Map || hs['reviewWanted'] != true) return false;
    final hc = map['healthClearance'];
    final cleared = hc is Map ? _parseDate(hc['at']) : null;
    if (cleared == null) return true;
    final answered = _parseDate(hs['at']);
    return answered != null && cleared.isBefore(answered);
  }

  static bool _healthNeedsReview(Map<String, dynamic> map) {
    final hs = map['healthScreen'];
    if (hs is! Map || hs['flagged'] != true) return false;
    // `flagged` was written by the rules of its day: regular medication used
    // to make the plan a draft and no longer does (HealthScreen.draftQuestions).
    // Read the answers again so an old flag doesn't keep saying "on hold".
    final a = hs['answers'];
    if (a is Map) {
      bool yes(String k) => a[k] == true;
      final areas = hs['injuryAreas'];
      final moves = hs['painMovements'];
      final list = areas is List ? areas : const <dynamic>[];
      final draft = yes('heart') ||
          yes('symptoms') ||
          yes('other') ||
          (yes('injury') &&
              (list.isEmpty ||
                  (list.contains('other') &&
                      !(moves is List && moves.isNotEmpty))));
      if (!draft) return false;
    }
    final hc = map['healthClearance'];
    final cleared = hc is Map ? _parseDate(hc['at']) : null;
    if (cleared == null) return true;
    final answered = _parseDate(hs['at']);
    return answered != null && cleared.isBefore(answered);
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    if (value is double) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }
    return null;
  }

  /// Same tolerance as [_parseInt], for a value that is genuinely fractional.
  ///
  /// maxWeight arrives as an int from a whole-number lift and as a double
  /// from 62.5 — and Firestore keeps that distinction. _parseInt would have
  /// silently floored the half-kilo.
  static double? _parseDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  UserModel copyWith({
    String? firstName,
    String? lastName,
    String? phone,
    String? gymId,
    String? gymCode,
    String? role,
    String? photoUrl,
    String? avatarId,
    String? authProvider,
    double? weight,
    double? height,
    int? age,
    String? goal,
    String? gender,
    double? bodyFat,
    DateTime? dateOfBirth,
    double? muscleMass,
    String? fitnessLevel,
    String? trainingMode,
    String? assignedCoachUid,
    String? assignedCoachName,
    String? subscriptionPlan,
    double? discountAmount,
    String? paymentMethod,
    bool? temporaryPasswordSet,
    String? authEmail,
    bool? emailVerified,
    DateTime? updatedAt,
    DateTime? subscriptionStart,
    DateTime? subscriptionEnd,
    double? totalAmount,
    double? amountPaid,
    double? amountRemaining,
    String? registeredBy,
    DateTime? lastLogin,
    String? deviceInfo,
    String? appVersion,
    bool? isActive,
    int? trophies,
    String? trophyLevel,
    int? longestStreak,
    String? lastWorkoutDate,
    int? strengthPoints,
    double? maxWeight,
    Map<String, double>? personalRecords,
    // ── Stats (were missing — fixed) ──────────────────────────────────────
    int? currentStreak,
    int? totalSessionsCompleted,
    double? adherenceScore,
    double? weightProgress,
    bool? isFrozen,
    DateTime? frozenAt,
    int? freezeDays,
    String? freezeReason,
    bool? proFoodScan,
    bool? proFormCheck,
    bool? proAiCoachPlan,
    bool? adsDisabled,
    List<String>? blockedUsers,
    String? allergies,
  }) {
    return UserModel(
      uid: uid,
      email: email,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      phone: phone ?? this.phone,
      gymId: gymId ?? this.gymId,
      gymCode: gymCode ?? this.gymCode,
      role: role ?? this.role,
      photoUrl: photoUrl ?? this.photoUrl,
      avatarId: avatarId ?? this.avatarId,
      authProvider: authProvider ?? this.authProvider,
      weight: weight ?? this.weight,
      height: height ?? this.height,
      age: age ?? this.age,
      goal: goal ?? this.goal,
      gender: gender ?? this.gender,
      bodyFat: bodyFat ?? this.bodyFat,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      muscleMass: muscleMass ?? this.muscleMass,
      fitnessLevel: fitnessLevel ?? this.fitnessLevel,
      trainingMode: trainingMode ?? this.trainingMode,
      assignedCoachUid: assignedCoachUid ?? this.assignedCoachUid,
      assignedCoachName: assignedCoachName ?? this.assignedCoachName,
      subscriptionPlan: subscriptionPlan ?? this.subscriptionPlan,
      discountAmount: discountAmount ?? this.discountAmount,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      temporaryPasswordSet: temporaryPasswordSet ?? this.temporaryPasswordSet,
      authEmail: authEmail ?? this.authEmail,
      emailVerified: emailVerified ?? this.emailVerified,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      subscriptionStart: subscriptionStart ?? this.subscriptionStart,
      subscriptionEnd: subscriptionEnd ?? this.subscriptionEnd,
      totalAmount: totalAmount ?? this.totalAmount,
      amountPaid: amountPaid ?? this.amountPaid,
      amountRemaining: amountRemaining ?? this.amountRemaining,
      registeredBy: registeredBy ?? this.registeredBy,
      lastLogin: lastLogin ?? this.lastLogin,
      deviceInfo: deviceInfo ?? this.deviceInfo,
      appVersion: appVersion ?? this.appVersion,
      isActive: isActive ?? this.isActive,
      trophies: trophies ?? this.trophies,
      trophyLevel: trophyLevel ?? this.trophyLevel,
      longestStreak: longestStreak ?? this.longestStreak,
      lastWorkoutDate: lastWorkoutDate ?? this.lastWorkoutDate,
      strengthPoints: strengthPoints ?? this.strengthPoints,
      maxWeight: maxWeight ?? this.maxWeight,
      personalRecords: personalRecords ?? this.personalRecords,
      currentStreak: currentStreak ?? this.currentStreak,
      totalSessionsCompleted: totalSessionsCompleted ?? this.totalSessionsCompleted,
      adherenceScore: adherenceScore ?? this.adherenceScore,
      weightProgress: weightProgress ?? this.weightProgress,
      isFrozen: isFrozen ?? this.isFrozen,
      frozenAt: frozenAt ?? this.frozenAt,
      freezeDays: freezeDays ?? this.freezeDays,
      freezeReason: freezeReason ?? this.freezeReason,
      proFoodScan: proFoodScan ?? this.proFoodScan,
      proFormCheck: proFormCheck ?? this.proFormCheck,
      proAiCoachPlan: proAiCoachPlan ?? this.proAiCoachPlan,
      adsDisabled: adsDisabled ?? this.adsDisabled,
      blockedUsers: blockedUsers ?? this.blockedUsers,
      allergies: allergies ?? this.allergies,
      bodyConfirmedAt: bodyConfirmedAt,
      pendingPlanSuggestions: pendingPlanSuggestions,
      lastPainFlagAt: lastPainFlagAt,
      healthNeedsReview: healthNeedsReview,
      healthLookWanted: healthLookWanted,
      healthInjuryAreas: healthInjuryAreas,
      exerciseReviewer: exerciseReviewer,
      accountType: accountType,
      trial: trial,
    );
  }
}
