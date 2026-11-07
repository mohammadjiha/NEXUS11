import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import 'sa_ui.dart';

/// Coaches (and the owner/admins, who can coach too) of one gym.
final _saGymCoachesProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, gymId) {
  return FirebaseFirestore.instance
      .collection('users')
      .where('gymId', isEqualTo: gymId)
      .where('role', isEqualTo: 'coach')
      .snapshots()
      .map((s) => s.docs
          .where((d) => d.data()['deleted'] != true)
          .map((d) => {...d.data(), 'uid': d.id})
          .toList());
});

/// Super admin: move a player to another gym, with their subscription.
///
/// Pick the gym, optionally the coach there, keep or drop the subscription,
/// confirm. The move itself is one server call (superAdminTransferPlayer),
/// so the player is never half in one gym and half in the other.
class SaTransferSheet extends ConsumerStatefulWidget {
  const SaTransferSheet({super.key, required this.player});

  /// The player's users/{uid} document, with 'uid'.
  final Map<String, dynamic> player;

  static Future<bool?> show(BuildContext context, Map<String, dynamic> player) =>
      showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        builder: (_) => SaTransferSheet(player: player),
      );

  @override
  ConsumerState<SaTransferSheet> createState() => _SaTransferSheetState();
}

class _SaTransferSheetState extends ConsumerState<SaTransferSheet> {
  String _query = '';
  Map<String, dynamic>? _gym;
  String _coachUid = '';
  bool _keepSub = true;
  bool _busy = false;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String get _fromGymId => (widget.player['gymId'] as String? ?? '').trim();

  static String _d(DateTime? d) => d == null
      ? '—'
      : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static double _num(Object? v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

  Future<void> _submit() async {
    final gym = _gym;
    if (gym == null) return;
    final name = saUserName(widget.player);
    final end = saDate(widget.player['subscriptionEnd']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Confirm the move', 'تأكيد النقل')),
        content: Text(
          _keepSub
              ? L.t("$name will move to ${gym['name']}, and their subscription stays as it is${end != null ? ' until ${_d(end)}' : ''}.\n\nThey leave their old club's lists, and the old coach no longer sees them.", '$name رح ينتقل لنادي ${gym['name']}، واشتراكه بيضل زي ما هو'
                  '${end != null ? ' لحد ${_d(end)}' : ''}.\n\n'
                  'بيطلع من قوائم ناديه القديم، والمدرب القديم ما عاد بيشوفه.')
              : L.t("$name will move to ${gym['name']} without a subscription — the app stays locked for them until the new club activates it.\n\nThey leave their old club's lists.", '$name رح ينتقل لنادي ${gym['name']} بدون اشتراك — بيتقفل عليه التطبيق لحد ما النادي الجديد يفعّله.\n\n'
                  'بيطلع من قوائم ناديه القديم.'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(L.t('Move', 'انقل'),
                  style: const TextStyle(color: Ax.orangeText))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('superAdminTransferPlayer')
          .call(<String, dynamic>{
        'uid': widget.player['uid'],
        'toGymId': gym['id'],
        'coachUid': _coachUid,
        'keepSubscription': _keepSub,
        'note': _note.text.trim(),
      });
      if (!mounted) return;
      AppSnackbar.auto(context, L.t("Moved to ${gym['name']} ✅", 'انتقل لنادي ${gym['name']} ✅'));
      Navigator.pop(context, true);
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppSnackbar.auto(context, L.t("Didn't work: ${e.message ?? e.code}", 'ما زبط: ${e.message ?? e.code}'));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
    }
  }

  Widget _label(String t) => Padding(
        padding: EdgeInsets.only(top: 2.h, bottom: 0.8.h),
        child: Text(
          t,
          style: TextStyle(
            fontSize: 14.5.sp,
            fontWeight: FontWeight.w900,
            color: Ax.ink,
          ),
        ),
      );

  Widget _choice({
    required bool selected,
    required String title,
    String? sub,
    required VoidCallback onTap,
  }) =>
      InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(3.4.w),
        child: Container(
          margin: EdgeInsets.only(bottom: 0.8.h),
          padding: EdgeInsets.symmetric(horizontal: 3.6.w, vertical: 1.2.h),
          decoration: BoxDecoration(
            color: selected ? Ax.orangeBg : Ax.ground,
            borderRadius: BorderRadius.circular(3.4.w),
            border: Border.all(
              color: selected ? Ax.orange : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Ax.ink,
                      ),
                    ),
                    if (sub != null && sub.isNotEmpty) ...[
                      SizedBox(height: 0.2.h),
                      Text(
                        sub,
                        style: TextStyle(fontSize: 12.sp, color: Ax.muted),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? Ax.orange : Ax.faint,
                size: 18.sp,
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final gyms = ref.watch(saGymsProvider).asData?.value ?? const [];
    final fromName = gyms
            .where((g) => g['id'] == _fromGymId)
            .map((g) => '${g['name']}')
            .firstOrNull ??
        (_fromGymId.isEmpty ? L.t('No club', 'بدون نادي') : _fromGymId);
    final q = _query.trim().toLowerCase();
    final options = gyms
        .where((g) => g['id'] != _fromGymId)
        .where((g) =>
            q.isEmpty ||
            '${g['name']}'.toLowerCase().contains(q) ||
            '${g['gymCode']}'.toLowerCase().contains(q))
        .toList();
    final end = saDate(p['subscriptionEnd']);
    final remaining = _num(p['amountRemaining']);
    final frozen = p['isFrozen'] == true;
    final coaches = _gym == null
        ? const <Map<String, dynamic>>[]
        : ref.watch(_saGymCoachesProvider('${_gym!['id']}')).asData?.value ??
            const <Map<String, dynamic>>[];

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: 88.h,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 2.h),
                children: [
                  Text(
                    L.t('Move to another club', 'نقل لنادي ثاني'),
                    style: TextStyle(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.ink,
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    L.t('${saUserName(p)} · currently at $fromName', '${saUserName(p)} · حالياً بـ $fromName'),
                    style: TextStyle(fontSize: 13.sp, color: Ax.muted),
                  ),

                  // ── 1. Which gym ──────────────────────────────────────
                  _label(L.t('Where to?', 'لوين؟')),
                  TextField(
                    onChanged: (v) => debounceSetState(this, () => setState(() => _query = v)),
                    decoration: InputDecoration(
                      hintText: L.t('Search by club name or code', 'دوّر باسم النادي أو الكود'),
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: Ax.fill,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(3.4.w),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  SizedBox(height: 1.h),
                  if (options.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 2.h),
                      child: Text(L.t('No clubs', 'ما في أندية'),
                          style: TextStyle(fontSize: 13.sp, color: Ax.muted)),
                    )
                  else
                    for (final g in options.take(q.isEmpty ? 8 : 30))
                      _choice(
                        selected: _gym?['id'] == g['id'],
                        title: '${g['name']}',
                        sub: '${g['gymCode']}',
                        onTap: () => setState(() {
                          _gym = g;
                          _coachUid = '';
                        }),
                      ),

                  // ── 2. Coach there ────────────────────────────────────
                  if (_gym != null) ...[
                    _label(L.t('Coach at the new club', 'المدرب بالنادي الجديد')),
                    _choice(
                      selected: _coachUid.isEmpty,
                      title: L.t('No coach', 'بدون مدرب'),
                      sub: L.t('The club assigns a coach later', 'النادي بيعيّنله مدرب بعدين'),
                      onTap: () => setState(() => _coachUid = ''),
                    ),
                    for (final c in coaches)
                      _choice(
                        selected: _coachUid == c['uid'],
                        title: saUserName(c),
                        onTap: () =>
                            setState(() => _coachUid = '${c['uid']}'),
                      ),
                  ],

                  // ── 3. The subscription ───────────────────────────────
                  _label(L.t('Subscription', 'الاشتراك')),
                  Container(
                    padding: EdgeInsets.all(3.6.w),
                    decoration: BoxDecoration(
                      color: Ax.ground,
                      borderRadius: BorderRadius.circular(3.4.w),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          L.t("${p['subscriptionPlan'] ?? '—'} · until ${_d(end)}${frozen ? ' · frozen' : ''}", '${p['subscriptionPlan'] ?? '—'} · لحد ${_d(end)}'
                          '${frozen ? ' · مجمّد' : ''}'),
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w800,
                            color: Ax.ink,
                          ),
                        ),
                        if (remaining > 0) ...[
                          SizedBox(height: 0.4.h),
                          Text(
                            L.t('Owes ${remaining % 1 == 0 ? remaining.toInt() : remaining.toStringAsFixed(2)} JD — it moves with them to the new club', 'عليه ${remaining % 1 == 0 ? remaining.toInt() : remaining.toStringAsFixed(2)} د.أ — بينتقل معه للنادي الجديد'),
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w700,
                              color: Ax.warn,
                            ),
                          ),
                        ],
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: _keepSub,
                          onChanged: (v) => setState(() => _keepSub = v),
                          title: Text(
                            L.t('Move their subscription with them', 'انقل اشتراكه معه'),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w800,
                              color: Ax.ink,
                            ),
                          ),
                          subtitle: Text(
                            _keepSub
                                ? L.t("Same plan, dates and amounts. Old payments stay in the old club's accounts.", 'نفس الخطة والتواريخ والمبالغ. الدفعات القديمة بتضل بحسابات ناديه القديم.')
                                : L.t('The subscription ends now, and the new club activates a new one.', 'الاشتراك بيخلص هلأ، والنادي الجديد بيفعّله اشتراك جديد.'),
                            style:
                                TextStyle(fontSize: 12.sp, color: Ax.muted),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ── 4. Note ───────────────────────────────────────────
                  _label(L.t('Note (optional)', 'ملاحظة (اختياري)')),
                  TextField(
                    controller: _note,
                    maxLines: 2,
                    decoration: InputDecoration(
                      hintText: L.t('e.g. moved because they changed address', 'مثلاً: انتقل لأنه غيّر سكنه'),
                      filled: true,
                      fillColor: Ax.fill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(3.4.w),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 1.6.h),
                child: SizedBox(
                  width: double.infinity,
                  height: 6.2.h,
                  child: ElevatedButton(
                    onPressed: _gym == null || _busy ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Ax.orange,
                      foregroundColor: Ax.onOrange,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3.6.w),
                      ),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.4),
                          )
                        : Text(
                            _gym == null
                                ? L.t('Pick the club', 'اختار النادي')
                                : L.t("Move them to ${_gym!['name']}", 'انقله لـ ${_gym!['name']}'),
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
