import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/widgets/whatsapp_dues_button.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../user/models/user_model.dart';
import '../../data/coach_repository.dart';
import '../../../journey/journey_model.dart';
import '../../../journey/journey_widgets.dart';

/// Today's priorities: which of my players need me today, and why.
///
/// A coach with forty players should not have to open forty profiles to find
/// the three who matter today. Every player is scored from what the app
/// already knows — how long since they last trained, whether they have not
/// started yet, whether their subscription is running out, whether they owe
/// money — and the list shows the highest scores first, each with the
/// reasons in words and two ways to reach them.
///
/// Nothing is stored; the list is recomputed from the coach's member stream.
class CoachPriorityList extends ConsumerStatefulWidget {
  const CoachPriorityList({super.key});

  @override
  ConsumerState<CoachPriorityList> createState() => _CoachPriorityListState();
}

enum _Why { inactive, notStarted, expiring, expired, owes, pain, suggestions }

class _Reason {
  const _Reason(this.kind, this.text, this.color);
  final _Why kind;
  final String text;
  final Color color;
}

class _Scored {
  const _Scored(this.player, this.score, this.reasons);
  final UserModel player;
  final int score;
  final List<_Reason> reasons;
}

class _CoachPriorityListState extends ConsumerState<CoachPriorityList> {
  static const _ink = Color(0xFF1C1C1E);
  static const _muted = Color(0xFF8E8E93);
  static const _red = Color(0xFFE53935);
  static const _amber = Color(0xFFB54708);
  static const _blue = Color(0xFF1F5AE6);
  static const _wa = Color(0xFF128C7E);
  static const _violet = Color(0xFF6D28D9);

  static const _collapsed = 5;
  bool _expanded = false;

  String _name(UserModel p) {
    final n = [p.firstName, p.lastName]
        .where((x) => x != null && x.trim().isNotEmpty)
        .map((x) => x!.trim())
        .join(' ');
    return n.isEmpty ? p.email.split('@').first : n;
  }

  /// Days since the player last trained, or null if they never have.
  static int? _daysSinceTraining(UserModel p, DateTime today) {
    final lw = p.lastWorkoutDate;
    if (lw == null || lw.length != 10) return null;
    final t = DateTime.tryParse(lw);
    if (t == null) return null;
    return today.difference(DateTime(t.year, t.month, t.day)).inDays;
  }

  _Scored _score(UserModel p, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final reasons = <_Reason>[];
    var score = 0;

    // A frozen member is paused on purpose; nothing to chase.
    if (p.isFrozen || !p.isActive) return _Scored(p, 0, const []);

    // ── Training ────────────────────────────────────────────────────────────
    final idle = _daysSinceTraining(p, today);
    if (idle == null) {
      final joined = today
          .difference(DateTime(p.createdAt.year, p.createdAt.month,
              p.createdAt.day))
          .inDays;
      if (joined >= 2 && joined <= 21) {
        score += 30;
        reasons.add(_Reason(
          _Why.notStarted,
          L.t('New · hasn\'t started', 'جديد · ما بلّش'),
          _blue,
        ));
      } else if (joined > 21) {
        score += 40;
        reasons.add(_Reason(
          _Why.inactive,
          L.t('Never trained', 'ما تمرّن أبداً'),
          _red,
        ));
      }
    } else if (idle >= 14) {
      score += 50;
      reasons.add(_Reason(
        _Why.inactive,
        L.t('Idle $idle days', 'منقطع $idle يوم'),
        _red,
      ));
    } else if (idle >= 7) {
      score += 35;
      reasons.add(_Reason(
        _Why.inactive,
        L.t('Idle $idle days', 'منقطع $idle أيام'),
        _red,
      ));
    } else if (idle >= 4) {
      score += 20;
      reasons.add(_Reason(
        _Why.inactive,
        L.t('Idle $idle days', 'منقطع $idle أيام'),
        _amber,
      ));
    }

    // ── Subscription ────────────────────────────────────────────────────────
    final end = p.subscriptionEnd;
    if (end != null) {
      final left = DateTime(end.year, end.month, end.day)
          .difference(today)
          .inDays;
      if (left < 0 && left >= -7) {
        score += 25;
        reasons.add(_Reason(
          _Why.expired,
          L.t('Ended ${-left}d ago', 'انتهى اشتراكه قبل ${-left} يوم'),
          _red,
        ));
      } else if (left >= 0 && left <= 3) {
        score += 30;
        reasons.add(_Reason(
          _Why.expiring,
          left == 0
              ? L.t('Ends today', 'بينتهي اليوم')
              : L.t('Ends in $left d', 'بينتهي بعد $left أيام'),
          _amber,
        ));
      } else if (left > 3 && left <= 7) {
        score += 15;
        reasons.add(_Reason(
          _Why.expiring,
          L.t('Ends in $left d', 'بينتهي بعد $left أيام'),
          _amber,
        ));
      }
    }

    // ── Plan (adaptive coaching) ────────────────────────────────────────────
    // Pain reported after a session in the last week is the most urgent thing
    // a coach can hear about; waiting plan suggestions come next.
    final pain = p.lastPainFlagAt;
    if (pain != null && now.difference(pain).inDays < 7) {
      score += 45;
      reasons.add(_Reason(
        _Why.pain,
        L.t('Reported pain', 'اشتكى من ألم'),
        _red,
      ));
    }
    final pending = p.pendingPlanSuggestions;
    if (pending > 0) {
      score += 15;
      reasons.add(_Reason(
        _Why.suggestions,
        pending == 1
            ? L.t('1 plan suggestion', 'اقتراح واحد للخطة')
            : L.t('$pending plan suggestions', '$pending اقتراحات للخطة'),
        _violet,
      ));
    }

    // ── Money ───────────────────────────────────────────────────────────────
    final owes = p.amountRemaining ?? 0;
    if (owes > 0) {
      score += 10;
      final amount = owes % 1 == 0 ? owes.toInt().toString() : owes.toStringAsFixed(2);
      reasons.add(_Reason(
        _Why.owes,
        L.t('Owes $amount JD', 'عليه $amount د.أ'),
        _red,
      ));
    }

    return _Scored(p, score, reasons);
  }

  /// What the WhatsApp message should say, from the top reason.
  String? _whatsAppText(_Scored s) {
    final first = (s.player.firstName ?? '').trim();
    final who = first.isEmpty ? L.t('there', 'فيك') : first;
    final kinds = s.reasons.map((r) => r.kind).toSet();
    if (kinds.contains(_Why.pain)) {
      return L.t(
        'Hi $who 👋 you mentioned pain after your last workout — where exactly '
            'does it hurt? Let\'s adjust the exercise before your next session.',
        'مرحباً $who 👋 ذكرت إنك حسّيت بألم بآخر تمرين، وين بالضبط؟ '
            'خلينا نعدّل التمرين قبل الجلسة الجاية.',
      );
    }
    if (kinds.contains(_Why.inactive)) {
      return L.t(
        'Hi $who 👋 I noticed you haven\'t trained in a while — is everything '
            'OK? If the plan needs adjusting, tell me and I\'ll change it.',
        'مرحباً $who 👋 لاحظت إنك صار لك فترة ما تمرّنت، كل شي تمام؟ '
            'إذا الخطة بدها تعديل خبّرني وبعدّلها.',
      );
    }
    if (kinds.contains(_Why.notStarted)) {
      return L.t(
        'Hi $who 👋 welcome! Your plan is ready in the NEXUS app. '
            'Want me to walk you through your first session?',
        'مرحباً $who 👋 أهلاً فيك! خطتك جاهزة بتطبيق NEXUS. '
            'بتحب أشرحلك أول تمرين؟',
      );
    }
    // Subscription / money: the helper's own renewal or dues message.
    return null;
  }

  void _openChat(UserModel p) {
    final coachUid = ref.read(currentUserModelProvider).value?.uid;
    if (coachUid == null) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => HumanCoachChatScreen(
          chatId: '${p.uid.trim()}_${coachUid.trim()}',
          participantName: _name(p),
          isCoachView: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playersAsync = ref.watch(coachMembersProvider);
    return playersAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 4.w),
        child: Text('${'error_prefix'.tr(context)} $e'),
      ),
      data: (players) {
        final now = DateTime.now();
        final ranked = players
            .map((p) => _score(p, now))
            .where((s) => s.score > 0)
            .toList()
          ..sort((a, b) => b.score.compareTo(a.score));

        if (ranked.isEmpty) {
          return Padding(
            padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4.w),
                border: Border.all(color: const Color(0xFFE5E5EA), width: 0.5),
              ),
              child: Text(
                L.t('Nobody needs chasing today 👌',
                    'ما في حدا محتاج متابعة اليوم 👌'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.sp, color: _muted),
              ),
            ),
          );
        }

        final shown =
            _expanded ? ranked : ranked.take(_collapsed).toList();
        return Padding(
          padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
          child: Column(
            children: [
              for (final s in shown) _card(context, s),
              if (ranked.length > _collapsed)
                TextButton(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  child: Text(
                    _expanded
                        ? L.t('Show less', 'عرض أقل')
                        : L.t('Show all ${ranked.length}',
                            'عرض الكل (${ranked.length})'),
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                      color: _blue,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _card(BuildContext context, _Scored s) {
    final p = s.player;
    final gymId = ref.watch(currentUserModelProvider).value?.gymId;
    final stage = gymId == null
        ? null
        : ref.watch(gymJourneyProvider(gymId)).asData?.value?.members[p.uid]?.stage;
    final top = s.reasons.first.color;
    final owes = p.amountRemaining ?? 0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.push('/coach_player_detail', extra: p),
      child: Container(
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4.w),
          border: BorderDirectional(
            start: BorderSide(color: top, width: 3),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _name(p),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    ),
                  ),
                  SizedBox(height: 0.6.h),
                  Wrap(
                    spacing: 1.6.w,
                    runSpacing: 0.5.h,
                    children: [
                      if (stage != null && stage != JourneyStage.unknown)
                        JourneyStagePill(stage: stage),
                      for (final r in s.reasons)
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 2.2.w,
                            vertical: 0.3.h,
                          ),
                          decoration: BoxDecoration(
                            color: r.color.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            r.text,
                            style: TextStyle(
                              fontSize: 11.5.sp,
                              fontWeight: FontWeight.w800,
                              color: r.color,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(width: 2.w),
            _action(
              Icons.chat_bubble_rounded,
              const Color(0xFFEEF2F8),
              _ink,
              () => _openChat(p),
            ),
            SizedBox(width: 1.6.w),
            _action(
              Icons.phone_iphone_rounded,
              _wa,
              Colors.white,
              () => openWhatsAppToPlayer(
                context,
                phone: p.phone,
                playerName: p.firstName ?? _name(p),
                amountDue: owes > 0 ? owes : null,
                customText: _whatsAppText(s),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _action(IconData icon, Color bg, Color fg, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 10.w,
        height: 10.w,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Icon(icon, size: 15.sp, color: fg),
      ),
    );
  }
}
