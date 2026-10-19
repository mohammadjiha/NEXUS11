import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../user/data/user_repository.dart';
import '../../../user/models/user_model.dart';
import 'coach_player_detail_screen.dart';

/// `/coach_player_detail?uid=…` — a player's page opened from a notification
/// about them (a skipped workout, a health check, a plan suggestion).
///
/// The in-app route hands the screen a UserModel; a link can only carry the
/// uid, so the player is loaded here first. Firestore's rules decide whether
/// this reader may see them: a coach outside the player's gym gets nothing,
/// and is told so rather than shown an empty page.
class PlayerDetailLinkScreen extends ConsumerWidget {
  const PlayerDetailLinkScreen({super.key, required this.uid});
  final String uid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_playerByUidProvider(uid));
    if (async.isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Ax.orange)),
      );
    }
    final player = async.asData?.value;
    if (player == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Text(L.t(
            "This player can't be opened.",
            'ما بنقدر نفتح صفحة هاللاعب.',
          )),
        ),
      );
    }
    return CoachPlayerDetailScreen(player: player);
  }
}

final _playerByUidProvider =
    FutureProvider.autoDispose.family<UserModel?, String>((ref, uid) {
  return ref.read(userRepositoryProvider).getUser(uid);
});
