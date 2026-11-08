import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../auth/data/auth_repository.dart';
import '../../support/support_chat.dart';
import '../domain/trial_info.dart';

/// Whether [feature] is closed to this account because it is on a trial that
/// does not include it. Every other account reads false — clubs decide those.
///
/// A null [feature] is something no trial includes (the club community: a
/// trial account belongs to no club, so there is no community to show).
///
/// This is what the app shows. The server side of a trial is its end date
/// (subscriptionEnd, enforced by accountUsable() in firestore.rules), the
/// PRO switches (written only by the server), and the missing gymId, which
/// keeps every club's members, plans and chats out of reach.
final trialLockedProvider = Provider.family<bool, String?>((ref, feature) {
  final user = ref.watch(currentUserModelProvider).asData?.value;
  if (user == null || !user.isTrialAccount) return false;
  if (feature == null) return true;
  return !user.trial!.allows(feature);
});

/// [child], or a short "not in your trial" page in its place.
class TrialGate extends ConsumerWidget {
  const TrialGate({super.key, required this.feature, required this.child});

  final String? feature;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(trialLockedProvider(feature))) return child;
    return TrialLockedView(feature: feature);
  }
}

String _lockedText(String? feature) => feature == null
    ? L.t('This section is for club members. If you join a club that uses NEXUS, it opens with the same account.', 'هالقسم خاص بأعضاء الأندية. إذا انضميت لنادٍ يستعمل NEXUS بيفتحلك بنفس حسابك.')
    : L.t("«${TrialFeature.labels[feature] ?? feature}» isn't part of your current trial. Contact the NEXUS team if you'd like to try it.", '«${TrialFeature.labels[feature] ?? feature}» مش ضمن تجربتك الحالية. تواصل مع فريق NEXUS إذا بدك تجربها.');

class TrialLockedView extends StatelessWidget {
  const TrialLockedView({super.key, this.feature});
  final String? feature;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ColoredBox(
        color: Hp.ground,
        child: Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8.w),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AppGlyph(PhosphorIconsDuotone.lock, color: Hp.muted, size: 34.sp),
              SizedBox(height: 2.h),
              Text(L.t('Not in your trial', 'مش ضمن تجربتك'),
                  style: TextStyle(
                      fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
              SizedBox(height: 1.h),
              Text(_lockedText(feature),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14.sp, color: Hp.inkSoft, height: 1.6)),
              SizedBox(height: 2.5.h),
              OutlinedButton.icon(
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute<void>(builder: (_) => const SupportChatScreen())),
                icon: const AppGlyph(PhosphorIconsDuotone.headset),
                label: Text(L.t('Contact NEXUS', 'تواصل مع NEXUS')),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// For an entry point that opens a page (a row, a tile): the same message as
/// a sheet, instead of navigating.
Future<void> showTrialLockedSheet(BuildContext context, String? feature) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (_) => SizedBox(height: 45.h, child: TrialLockedView(feature: feature)),
  );
}
