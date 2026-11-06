import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/design/home_palette.dart';

import '../../../core/localization/app_localizations.dart';
import '../../features/auth/data/auth_repository.dart';

// NOTE: this is a UX-only gate (instant feedback, no round trip) — it reads
// the locally-cached user model, which a modified client could ignore
// entirely. The real, unspoofable enforcement now lives in
// firestore.rules' accountUsable(), which independently blocks read/write
// access to every player-feature subcollection server-side once
// suspended/frozen/expired, regardless of whether this function ever runs.
void runIfSubscriptionActive(WidgetRef ref, BuildContext context, VoidCallback action) {
  final user = ref.read(currentUserModelProvider).asData?.value;
  if (user != null && user.isSubscriptionExpired) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('subscription_expired_snack'.tr(context), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: Hp.danger,
      ),
    );
    return;
  }
  action();
}
