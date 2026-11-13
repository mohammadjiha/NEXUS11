import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';

import '../../../../core/data/gym_lookup.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../admin/data/admin_repository.dart';
import '../../../admin/presentation/views/admin_players_view.dart'
    show showAddPlayerSheetForGym;
import '../../../user/data/user_repository.dart' show firestoreProvider;

// Super admin: put a regular player into one specific club.
//
// Three ways in, one rule: the club is always named explicitly (opened from
// its screen, or typed as its code), and every write is stamped with THAT
// club's id — never the super admin's own (they have none).
//
//  • Full registration — the same form the club owner uses. Creates the
//    login (email + temporary password) and links the player to the club.
//  • Allow an email — puts the email on the club's allow-list so the player
//    signs up themselves in the app with the club code.
//  • By club code — from the Clubs tab, type the code, confirm the club,
//    then pick one of the two above.

/// Asks how to add the player to [gym], then runs that flow.
Future<void> saAddPlayerToGym(
  BuildContext context,
  WidgetRef ref, {
  required String gymId,
  required String gymName,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            L.t('Add a player to $gymName', 'إضافة لاعب لـ $gymName'),
            style: const TextStyle(
                fontSize: 17, fontWeight: FontWeight.w900, color: Ax.ink),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.person_add_alt_1_rounded,
              color: Ax.orangeText),
          title: Text(L.t('Register the player now', 'سجّل اللاعب هلأ')),
          subtitle: Text(L.t(
              'Creates their login (email + temporary password)',
              'بينشئ حسابه (إيميل + كلمة سر مؤقتة)')),
          onTap: () => Navigator.pop(ctx, 'register'),
        ),
        ListTile(
          leading: const Icon(Icons.mark_email_read_rounded,
              color: Ax.blueText),
          title: Text(L.t('Allow an email to join', 'اسمح لإيميل ينضم للنادي')),
          subtitle: Text(L.t(
              'The player signs up in the app with the club code',
              'اللاعب بيسجّل بنفسه من التطبيق بكود النادي')),
          onTap: () => Navigator.pop(ctx, 'invite'),
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'register') {
    await showAddPlayerSheetForGym(context, gymId: gymId, bySuperAdmin: true);
  } else {
    await saInvitePlayerEmail(context, ref, gymId: gymId, gymName: gymName);
  }
}

/// Clubs tab entry: type a club code, confirm which club it is, then add.
Future<void> saAddPlayerByCode(BuildContext context, WidgetRef ref) async {
  final ctrl = TextEditingController();
  final code = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(L.t('Add a player by club code', 'إضافة لاعب بكود النادي')),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: InputDecoration(labelText: L.t('Club code', 'كود النادي')),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(L.t('Cancel', 'إلغاء'))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(L.t('Next', 'التالي'))),
      ],
    ),
  );
  ctrl.dispose();
  if (code == null || code.isEmpty || !context.mounted) return;

  final GymRef? gym;
  try {
    gym = await resolveGymByCode(ref.read(firestoreProvider), code);
  } catch (e) {
    if (context.mounted) AppSnackbar.auto(context, _clean(e));
    return;
  }
  if (!context.mounted) return;
  if (gym == null) {
    AppSnackbar.auto(
        context, L.t('No club with code $code', 'ما في نادي بالكود $code'));
    return;
  }

  // Say which club it is before anything is written — a mistyped code must
  // never put a player in the wrong club.
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(gym!.name),
      content: Text([
        L.t('Code ${gym.code}', 'كود ${gym.code}'),
        if ((gym.data['city'] as String? ?? '').isNotEmpty)
          gym.data['city'] as String,
        if (gym.data['isActive'] == false) L.t('Suspended', 'موقوف'),
      ].join(' · ')),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء'))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('This is the club', 'هاد هو النادي'))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  await saAddPlayerToGym(context, ref, gymId: gym.id, gymName: gym.name);
}

/// Puts an email on [gymId]'s allow-list as a player, after checking the
/// email isn't already an account (here or in another club).
Future<void> saInvitePlayerEmail(
  BuildContext context,
  WidgetRef ref, {
  required String gymId,
  required String gymName,
}) async {
  final email = TextEditingController();
  final first = TextEditingController();
  final last = TextEditingController();
  final phone = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(L.t('Allow an email — $gymName', 'سماح لإيميل — $gymName')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            decoration:
                InputDecoration(labelText: L.t('Email *', 'الإيميل *')),
          ),
          TextField(
            controller: first,
            decoration:
                InputDecoration(labelText: L.t('First name', 'الاسم الأول')),
          ),
          TextField(
            controller: last,
            decoration:
                InputDecoration(labelText: L.t('Last name', 'اسم العائلة')),
          ),
          TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: L.t('Phone', 'الرقم')),
          ),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء'))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Allow', 'اسمح'))),
      ],
    ),
  );
  final e = email.text.trim().toLowerCase();
  final f = first.text.trim();
  final l = last.text.trim();
  final p = phone.text.trim();
  for (final c in [email, first, last, phone]) {
    c.dispose();
  }
  if (ok != true || !context.mounted) return;

  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
    AppSnackbar.auto(context, L.t('That email is not valid', 'الإيميل مش صحيح'));
    return;
  }

  try {
    final db = ref.read(firestoreProvider);
    // An existing account keeps its club — allowing its email somewhere else
    // would leave one person on two clubs' lists.
    final existing =
        await db.collection('users').where('email', isEqualTo: e).limit(1).get();
    if (existing.docs.isNotEmpty) {
      final g = (existing.docs.first.data()['gymId'] as String?) ?? '';
      throw StateError(g == gymId
          ? L.t('This email is already a member of this club.',
              'هاد الإيميل عضو بالنادي أصلاً.')
          : L.t(
              'This email already has an account in another club — use "Move to another club" on the player\'s page.',
              'هاد الإيميل إله حساب بنادي ثاني — استخدم "نقل لنادي ثاني" من صفحة اللاعب.'));
    }
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    await ref.read(adminRepositoryProvider).inviteMember(
          gymId: gymId,
          email: e,
          role: 'player',
          firstName: f,
          lastName: l,
          phone: p,
          addedByUid: uid,
        );
    if (context.mounted) {
      AppSnackbar.auto(
          context,
          L.t('Done ✅ $e can now sign up with the club code.',
              'تم ✅ $e بقدر يسجّل هلأ بكود النادي.'));
    }
  } catch (err) {
    if (context.mounted) AppSnackbar.auto(context, _clean(err));
  }
}

String _clean(Object e) => e
    .toString()
    .replaceFirst('Bad state: ', '')
    .replaceFirst('Exception: ', '');
