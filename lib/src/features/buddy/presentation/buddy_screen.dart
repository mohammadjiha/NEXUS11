import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/utils/debounce.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/skeleton.dart';
import '../../auth/data/auth_repository.dart';
import '../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../community/data/repositories/community_repository.dart';
import '../../profile/data/avatar_catalog.dart';
import '../data/buddy_repository.dart';
import '../models/buddy_pair.dart';
import 'buddy_schedule_screen.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'buddy_screen/repo.dart';
part 'buddy_screen/plan.dart';
part 'buddy_screen/goal.dart';
part 'buddy_screen/card.dart';

/// «رفيق الالتزام» — invite a player of your gym for one shared workout or
/// as a standing buddy, agree on a time, answer the shared reminder
/// («جاي / تأجيل / اعتذار»), and both say «تمرّنا سوا» after. The goal is
/// sessions together — no weights, no performance, no comparison. Nothing
/// else about either player is shown: no plan, food, injuries or place.
class BuddyScreen extends ConsumerStatefulWidget {
  const BuddyScreen({super.key});

  @override
  ConsumerState<BuddyScreen> createState() => _BuddyScreenState();
}

class _BuddyScreenState extends ConsumerState<BuddyScreen> {
  bool _busy = false;

  /// Which pair is shown when there are two (a standing buddy and a one-off).
  String? _pairId;

  /// «خلّيني أفكّر» — the private question put aside for this visit.
  final Set<String> _checkInLater = {};

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)) ?? '';
    final loading = !ref.watch(myBuddyPairsProvider).hasValue;
    final pairs = ref.watch(myOpenBuddiesProvider);
    final p =
        pairs.where((x) => x.id == _pairId).firstOrNull ??
        (pairs.isEmpty ? null : pairs.first);
    final open = pairs.where((x) => x.open).toList();
    final canOnce = !open.any((x) => x.once);
    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        foregroundColor: Hp.ink,
        elevation: 0,
        title: Text(
          L.t('Workout buddy', 'رفيق الالتزام'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
        ),
        actions: [
          if (p != null && p.active)
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'pause':
                    await _pause(p);
                  case 'end':
                    if (await _confirm(
                      L.t('End the buddy link?', 'تنهي الربط؟'),
                      L.t(
                        'Your buddy is not notified — they just see it ended.',
                        'رفيقك ما بيوصله إشعار — بس بيشوف إنه انتهى.',
                      ),
                      L.t('End', 'إنهاء'),
                    )) {
                      await _run(
                        () => _repo.end(p.id),
                        ok: L.t('Ended.', 'انتهى الربط.'),
                      );
                    }
                  case 'block':
                    if (await _confirm(
                      L.t('Block your buddy?', 'تحظر رفيقك؟'),
                      L.t(
                        'The link ends and they cannot invite you again.',
                        'الربط بينتهي وما بيقدر يدعيك كمان مرة.',
                      ),
                      L.t('Block', 'حظر'),
                    )) {
                      await _run(
                        () => _repo.end(p.id, block: true),
                        ok: L.t('Blocked.', 'انحظر.'),
                      );
                    }
                  case 'report':
                    await _report(p, me);
                }
              },
              itemBuilder: (_) => [
                if (!p.paused(DateTime.now()))
                  PopupMenuItem(
                    value: 'pause',
                    child: Text(L.t('Pause for a while', 'وقّف مؤقتاً')),
                  ),
                PopupMenuItem(
                  value: 'end',
                  child: Text(L.t('End the link', 'إنهاء الربط')),
                ),
                PopupMenuItem(value: 'block', child: Text(L.t('Block', 'حظر'))),
                PopupMenuItem(
                  value: 'report',
                  child: Text(L.t('Report', 'تبليغ')),
                ),
              ],
            ),
        ],
      ),
      body: loading
          ? const SkeletonListPage()
          : ListView(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
              children: [
                if (open.length > 1) _switcher(open, p!, me),
                if (p == null || p.status == 'ended')
                  ..._none(p, me)
                else if (p.pending)
                  ..._pending(p, me)
                else
                  ..._active(p, me),
                if (p != null && p.open && canOnce)
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _invite(canOngoing: false, canOnce: true),
                    icon: const AppGlyph(PhosphorIconsDuotone.calendarCheck),
                    label: Text(
                      L.t(
                        'Invite someone for a one-off workout',
                        'ادعُ حدا لتمرين مشترك مرة وحدة',
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  static String _times(int n) => switch (n) {
    1 => L.t('once', 'مرة'),
    2 => L.t('twice', 'مرتين'),
    _ => L.t('$n times', '$n مرات'),
  };

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
