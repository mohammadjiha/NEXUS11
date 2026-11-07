part of '../coach_home_view.dart';

class _QuickSendSheetState extends ConsumerState<_QuickSendSheet> {
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  String? _selectedPlayerUid;
  String _selectedType = 'coach_feedback';
  bool _sending = false;
  String _query = '';

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playersAsync = ref.watch(coachMembersProvider);
    final players = playersAsync.asData?.value ?? const <UserModel>[];

    return Padding(
      padding: EdgeInsets.fromLTRB(
        NxSpace.gutter,
        NxSpace.sm,
        NxSpace.gutter,
        MediaQuery.viewInsetsOf(context).bottom + NxSpace.lg,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 1.2.w,
                decoration: BoxDecoration(color: Hp.line, borderRadius: NxRadius.pillAll),
              ),
            ),
            SizedBox(height: NxSpace.md),
            Row(
              children: [
                Expanded(child: Text(L.t('Message a player', 'رسالة للاعب'), style: Hp.title)),
                Pressable(
                  onTap: () {
                    Navigator.of(context).pop();
                    context.push('/coach_notifications');
                  },
                  child: Padding(
                    padding: EdgeInsets.all(NxSpace.xxs),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      AppGlyph(PhosphorIconsDuotone.clockCounterClockwise, size: NxIconSize.xs, color: Hp.blueText),
                      SizedBox(width: NxSpace.xxs),
                      Text(L.t('What I sent', 'شو بعتت'),
                          style: NxType.caption.copyWith(fontWeight: NxType.emphasis, color: Hp.blueText)),
                    ]),
                  ),
                ),
              ],
            ),
            Text('coach_select_players_desc'.tr(context), style: Hp.caption),
            SizedBox(height: NxSpace.lg),

            _label('1 · ${'coach_recipients'.tr(context)}'),
            _recipients(playersAsync),
            SizedBox(height: NxSpace.lg),

            _label('2 · ${'coach_type'.tr(context)}'),
            Wrap(
              spacing: NxSpace.xs,
              runSpacing: NxSpace.xs,
              children: [
                for (final t in const ['coach_feedback', 'coach_plan', 'coach_reminder', 'coach_motivation'])
                  _pill(t.tr(context), _selectedType == t, () => setState(() => _selectedType = t)),
              ],
            ),
            SizedBox(height: NxSpace.lg),

            _label('3 · ${L.t('Message', 'الرسالة')}'),
            TextField(
              controller: _titleCtrl,
              decoration: _deco('coach_title_placeholder'.tr(context)),
              style: Hp.body.copyWith(fontWeight: NxType.emphasis),
            ),
            SizedBox(height: NxSpace.xs),
            TextField(
              controller: _bodyCtrl,
              maxLines: 3,
              decoration: _deco('coach_message_placeholder'.tr(context)),
              style: Hp.body,
            ),
            SizedBox(height: NxSpace.lg),

            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Hp.orange,
                foregroundColor: Hp.onOrange,
                disabledBackgroundColor: Hp.fill,
                minimumSize: Size(double.infinity, 6.h),
                shape: RoundedRectangleBorder(borderRadius: NxRadius.mdAll),
              ),
              onPressed: _sending ? null : () => _send(players),
              icon: _sending
                  ? SizedBox(
                      width: 5.w,
                      height: 5.w,
                      child: const CircularProgressIndicator(strokeWidth: 2, color: Hp.ink),
                    )
                  : AppGlyph(PhosphorIconsDuotone.paperPlaneRight, size: NxIconSize.sm),
              label: Text(
                _buttonText(players),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NxType.body.copyWith(fontWeight: NxType.strong),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String t) => Padding(
        padding: EdgeInsets.only(bottom: NxSpace.xs),
        child: Text(t, style: Hp.heading),
      );

  Widget _pill(String label, bool selected, VoidCallback onTap) => Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: NxMotion.fast,
          padding: EdgeInsets.symmetric(horizontal: NxSpace.sm, vertical: NxSpace.xs),
          decoration: BoxDecoration(
            color: selected ? Hp.ink : Hp.fill,
            borderRadius: NxRadius.pillAll,
          ),
          child: Text(label,
              style: NxType.caption.copyWith(
                fontWeight: NxType.emphasis,
                color: selected ? Colors.white : Hp.inkSoft,
              )),
        ),
      );

  InputDecoration _deco(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: Hp.body.copyWith(color: Hp.faint),
        filled: true,
        fillColor: Hp.fill,
        contentPadding: EdgeInsets.symmetric(horizontal: NxSpace.sm, vertical: NxSpace.sm),
        border: OutlineInputBorder(borderRadius: NxRadius.mdAll, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: NxRadius.mdAll,
          borderSide: const BorderSide(color: Hp.orange, width: 1.5),
        ),
      );

  Widget _recipients(AsyncValue<List<UserModel>> playersAsync) {
    return playersAsync.when(
      loading: () => const LinearProgressIndicator(color: Hp.orange),
      error: (e, _) => Text('${'error_prefix'.tr(context)} $e',
          style: Hp.caption.copyWith(color: Hp.danger)),
      data: (players) {
        if (players.isEmpty) {
          return Text('add_players_first_notifications'.tr(context), style: Hp.caption);
        }
        final selection = _selectedPlayerUid ?? players.first.uid;
        _selectedPlayerUid ??= selection;
        final q = _query.toLowerCase().trim();
        final filtered = q.isEmpty ? players : players.where((p) => _name(p).toLowerCase().contains(q)).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _searchCtrl,
              onChanged: (v) => debounceSetState(this, () => setState(() => _query = v)),
              style: Hp.body,
              decoration: _deco('search_player'.tr(context)).copyWith(
                prefixIcon: AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Hp.muted, size: NxIconSize.sm),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: AppGlyph(PhosphorIconsDuotone.x, color: Hp.muted, size: NxIconSize.sm),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
            ),
            SizedBox(height: NxSpace.xs),
            if (filtered.isEmpty)
              Text('${'no_results_found_for'.tr(context)} "$_query"', style: Hp.caption)
            else
              Wrap(
                spacing: NxSpace.xs,
                runSpacing: NxSpace.xs,
                children: [
                  if (q.isEmpty)
                    _pill(L.t('All (${players.length})', 'الكل (${players.length})'), selection == 'all',
                        () => setState(() => _selectedPlayerUid = 'all')),
                  for (final p in filtered)
                    _pill(_name(p), selection == p.uid, () => setState(() => _selectedPlayerUid = p.uid)),
                ],
              ),
          ],
        );
      },
    );
  }

  Future<void> _send(List<UserModel> players) async {
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (players.isEmpty) {
      AppSnackbar.warning(context, 'add_players_first'.tr(context));
      return;
    }
    if (title.isEmpty || body.isEmpty) {
      AppSnackbar.warning(context, 'write_title_and_message'.tr(context));
      return;
    }
    final targets = _selectedPlayerUid == 'all'
        ? players
        : players.where((p) => p.uid == (_selectedPlayerUid ?? players.first.uid)).toList();
    if (targets.isEmpty) {
      AppSnackbar.warning(context, 'select_a_player'.tr(context));
      return;
    }
    setState(() => _sending = true);
    try {
      await ref.read(coachRepositoryProvider).sendQuickNotification(
            targets: targets,
            title: title,
            body: body,
            type: _selectedType,
          );
      if (!mounted) return;
      // Shown first (on the page under the sheet), then the sheet closes
      // and reveals it.
      AppSnackbar.success(context, 'notification_sent'.tr(context));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'error_with_detail'.trP(context, {'e': e}));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _buttonText(List<UserModel> players) {
    if (_sending) return 'sending_ellipsis'.tr(context);
    if (players.isEmpty) return 'no_players_label'.tr(context);
    if (_selectedPlayerUid == 'all') {
      return 'send_to_all_count'.trP(context, {'count': players.length});
    }
    final selected = players.firstWhere(
      (p) => p.uid == (_selectedPlayerUid ?? players.first.uid),
      orElse: () => players.first,
    );
    return 'send_to_name'.trP(context, {'name': _name(selected)});
  }
}

// ── Helpers (unchanged rules) ───────────────────────────────────────────────

String _name(UserModel p) {
  final n = [p.firstName, p.lastName]
      .where((s) => s != null && s.trim().isNotEmpty)
      .map((s) => s!.trim())
      .join(' ');
  return n.isNotEmpty ? n : p.email.split('@').first;
}

String _initials(UserModel p) {
  final first = (p.firstName ?? p.email).trim();
  final last = (p.lastName ?? '').trim();
  return '${first.isEmpty ? 'P' : first[0]}${last.isEmpty ? '' : last[0]}'.toUpperCase();
}

String _meta(UserModel p) {
  final goal = _goalLabel(p.goal ?? 'get_fit');
  final w = p.weight == null ? '-' : '${p.weight!.toStringAsFixed(0)} ${L.t('kg', 'كغ')}';
  final h = p.height == null ? '-' : '${p.height!.toStringAsFixed(0)} ${L.t('cm', 'سم')}';
  return '$goal · $w · $h';
}

String _goalLabel(String value) {
  // The one goal list first (body_data.dart); older free-text values fall
  // through to the table below.
  if (canonicalBodyGoal(value).isNotEmpty) return bodyGoalLabel(value);
  if (L.isAr) {
    const ar = {
      'build_muscle': 'بناء عضل',
      'muscle_gain': 'بناء عضل',
      'lose_weight': 'خسارة وزن',
      'weight_loss': 'خسارة وزن',
      'get_fit': 'لياقة',
      'general_fitness': 'لياقة عامة',
      'gain_strength': 'زيادة قوة',
      'strength': 'قوة',
      'endurance': 'تحمّل',
      'tone': 'شدّ الجسم',
    };
    return ar[value.toLowerCase()] ?? _titleCase(value);
  }
  return _titleCase(value);
}

String _titleCase(String v) => v
    .replaceAll('_', ' ')
    .split(' ')
    .where((s) => s.isNotEmpty)
    .map((s) => '${s[0].toUpperCase()}${s.substring(1)}')
    .join(' ');

bool _needsAttention(UserModel p) {
  final remaining = p.amountRemaining ?? 0;
  final end = p.subscriptionEnd;
  final expiring = end != null && end.difference(DateTime.now()).inDays <= 7;
  return remaining > 0 || expiring;
}

({String label, Color color, Color bg}) _status(BuildContext context, UserModel p) {
  final remaining = p.amountRemaining ?? 0;
  final end = p.subscriptionEnd;
  if (remaining > 0) {
    return (label: 'payment_label'.tr(context), color: Hp.danger, bg: Hp.dangerBg);
  }
  if (end != null && end.isBefore(DateTime.now())) {
    return (label: 'expired_label'.tr(context), color: Hp.danger, bg: Hp.dangerBg);
  }
  if (end != null && end.difference(DateTime.now()).inDays <= 7) {
    return (label: 'expiring_label'.tr(context), color: Hp.warn, bg: Hp.warnBg);
  }
  return (label: 'coach_active'.tr(context), color: Hp.goodText, bg: Hp.goodBg);
}
