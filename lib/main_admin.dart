// NEXUS Club Admin — the desktop (Windows) program for the club's computer.
//
// Build it with:   flutter build windows --release -t lib/main_admin.dart
// (or let .github/workflows/build_admin_windows.yml build and package it).
// The same entry point is also served as a web page (firebase.json →
// hosting "admin": `firebase deploy --only hosting:admin`).
//
// WHY A SEPARATE ENTRY POINT
// ──────────────────────────
// lib/main.dart starts everything a player's phone needs: ads, Stripe, push,
// meal alarms, the background step counter, App Check, Crashlytics, the
// portrait lock. None of those exist on Windows, and several of them throw
// there. This file starts only what the club admin screens use — Firebase
// core, Auth and Firestore — and shows only them: a sign-in screen, then the
// same AdminDashboardScreen the phone app shows an owner/admin.
//
// Players, coaches and the super admin are turned away at sign-in; they keep
// using the phone app.
import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';
import 'src/core/providers/shared_preferences_provider.dart';
import 'src/core/utils/intl_formatter.dart';
import 'src/features/admin_desktop/admin_desktop_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppIntl.ensureLocaleData();

  Object? firebaseError;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    firebaseError = e;
    debugPrint('Admin desktop: Firebase init failed: $e');
  }

  final prefs = await SharedPreferences.getInstance();

  runApp(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: AdminDesktopApp(firebaseError: firebaseError),
    ),
  );
}
