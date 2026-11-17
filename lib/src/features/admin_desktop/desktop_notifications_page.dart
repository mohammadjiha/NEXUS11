import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/localization/app_localizations.dart';
import '../../core/design/home_palette.dart';
import '../admin/data/admin_repository.dart';
import '../admin/presentation/views/admin_notifications_view.dart'
    show adminNotifHistoryProvider;
import '../user/models/user_model.dart';
import 'desktop_widgets.dart';

const _titleMax = 60;
const _bodyMax = 240;

/// A message type: its label, icon and colours, shared by the type picker,
/// the preview and the history table.
class _Type {
  const _Type(this.icon, this.fg, this.bg, this.en, this.ar);
  final IconData icon;
  final Color fg;
  final Color bg;
  final String en;
  final String ar;
  String get label => L.t(en, ar);
}

const _types = <String, _Type>{
  'general': _Type(
    Icons.notifications_none,
    Hp.blueText,
    Hp.blueBg,
    'General',
    'عام',
  ),
  'alert': _Type(Icons.warning_amber, Hp.warn, Hp.warnBg, 'Alert', 'تنبيه'),
  'payment': _Type(
    Icons.payments_outlined,
    Hp.goodText,
    Hp.goodBg,
    'Payment',
    'دفع',
  ),
  'event': _Type(
    Icons.event_outlined,
    Hp.orangeText,
    Hp.orangeBg,
    'Event',
    'فعالية',
  ),
};

String _groupLabel(String g) => switch (g) {
  'all_players' => L.t('All players', 'كل اللاعبين'),
  'active' => L.t('Active players', 'اللاعبين الفعّالين'),
  'expiring' => L.t('Ending within 7 days', 'بينتهي اشتراكهم خلال ٧ أيام'),
  'all_coaches' => L.t('All coaches', 'كل الكوتشات'),
  'specific' => L.t('Specific people', 'أشخاص محددين'),
  _ => g,
};

/// «الإشعارات» on the desktop: the composer and a live preview side by
/// side, then the sent history and the messages from NEXUS as tables.
class DesktopNotificationsPage extends ConsumerStatefulWidget {
  const DesktopNotificationsPage({super.key, required this.user});

  final UserModel user;

  @override
  ConsumerState<DesktopNotificationsPage> createState() =>
      _DesktopNotificationsPageState();
}

class _DesktopNotificationsPageState
    extends ConsumerState<DesktopNotificationsPage> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final Set<String> _groups = {'all_players'};
  final List<UserModel> _people = [];
  String _type = 'general';
  bool _sending = false;
  int _tab = 0; // 0 = sent, 1 = from NEXUS

  String get _gymId => widget.user.gymId ?? '';

  @override
  void initState() {
    super.initState();
    _title.addListener(_redraw);
    _body.addListener(_redraw);
  }

  void _redraw() => setState(() {});

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  /// Who each group reaches, resolved the way the server resolves it
  /// (active = not switched off, expiring = ends within 7 days).
  Map<String, Set<String>> _audience(
    List<UserModel> players,
    List<UserModel> coaches,
  ) {
    final now = DateTime.now();
    final in7d = now.add(const Duration(days: 7));
    Set<String> ids(Iterable<UserModel> u) => u.map((e) => e.uid).toSet();
    return {
      'all_players': ids(players),
      'active': ids(players.where((p) => p.isActive)),
      'expiring': ids(
        players.where((p) {
          final end = p.subscriptionEnd;
          return end != null && !end.isBefore(now) && !end.isAfter(in7d);
        }),
      ),
      'all_coaches': ids(coaches),
      'specific': ids(_people),
    };
  }

  Future<void> _send(int total) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String m) => messenger.showSnackBar(SnackBar(content: Text(m)));
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) {
      say(L.t('Write a title and a message.', 'اكتب عنوان ونص الرسالة.'));
      return;
    }
    if (_groups.isEmpty || total == 0) {
      say(L.t('Choose who gets it.', 'اختار مين بدها توصله.'));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Send to $total people?', 'إرسال لـ $total شخص؟')),
        content: Text(
          L.t(
            'It goes out straight away and cannot be taken back.',
            'رح توصلهم فوراً وما بتنرجع.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Hp.ink),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Send', 'إرسال')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _sending = true);
    try {
      final sent = await ref
          .read(adminRepositoryProvider)
          .broadcastGymNotification(
            gymId: _gymId,
            title: _title.text.trim(),
            body: _body.text.trim(),
            type: _type,
            targetGroups: _groups.toList(),
            specificUids: _groups.contains('specific')
                ? _people.map((p) => p.uid).toList()
                : const [],
          );
      _title.clear();
      _body.clear();
      say(L.t('Sent to $sent people.', 'انبعتت لـ $sent شخص.'));
    } catch (e) {
      say('${L.t('Could not send', 'ما انبعتت')}: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final players =
        ref.watch(adminPlayersProvider(_gymId)).asData?.value ??
        const <UserModel>[];
    final coaches =
        ref.watch(adminCoachesProvider(_gymId)).asData?.value ??
        const <UserModel>[];
    final inbox =
        ref.watch(superAdminMessagesProvider(_gymId)).asData?.value ??
        const <Map<String, dynamic>>[];
    final unread = inbox.where((m) => m['read'] != true).length;

    final audience = _audience(players, coaches);
    final total = {for (final g in _groups) ...?audience[g]}.length;

    return DesktopPage(
      title: L.t('Notifications', 'الإشعارات'),
      subtitle: L.t(
        'Send a message to your players and coaches',
        'ابعت رسالة للاعبين والكوتشات',
      ),
      children: [
        LayoutBuilder(
          builder: (context, c) {
            final composer = _composer(audience, players, coaches, total);
            final preview = _preview(total);
            if (c.maxWidth < 1000) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [composer, const SizedBox(height: 16), preview],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: composer),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: preview),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        DesktopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    selectedBackgroundColor: Hp.ink,
                    selectedForegroundColor: Colors.white,
                    foregroundColor: Hp.ink,
                  ),
                  segments: [
                    ButtonSegment(
                      value: 0,
                      icon: const Icon(Icons.outbox_outlined),
                      label: Text(L.t('Sent', 'المرسلة')),
                    ),
                    ButtonSegment(
                      value: 1,
                      icon: const Icon(Icons.inbox_outlined),
                      label: Text(
                        unread > 0
                            ? L.t(
                                'From NEXUS ($unread new)',
                                'من NEXUS ($unread جديد)',
                              )
                            : L.t('From NEXUS', 'من NEXUS'),
                      ),
                    ),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first),
                ),
              ),
              const SizedBox(height: 16),
              if (_tab == 0) _history() else _inbox(inbox),
            ],
          ),
        ),
      ],
    );
  }

  // ── Composer ───────────────────────────────────────────────────────────────

  Widget _composer(
    Map<String, Set<String>> audience,
    List<UserModel> players,
    List<UserModel> coaches,
    int total,
  ) {
    InputDecoration deco(String hint) => InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: Hp.ground,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
    );

    return DesktopCard(
      title: L.t('New message', 'رسالة جديدة'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _label(L.t('To', 'إلى')),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final g in const [
                'all_players',
                'active',
                'expiring',
                'all_coaches',
                'specific',
              ])
                FilterChip(
                  label: Text(
                    g == 'specific' && _people.isEmpty
                        ? _groupLabel(g)
                        : '${_groupLabel(g)}  ${audience[g]?.length ?? 0}',
                  ),
                  selected: _groups.contains(g),
                  selectedColor: Hp.orangeBg,
                  checkmarkColor: Hp.orangeText,
                  side: BorderSide(
                    color: _groups.contains(g) ? Hp.orange : Hp.line,
                  ),
                  backgroundColor: Hp.surface,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _groups.contains(g) ? Hp.orangeText : Hp.ink,
                  ),
                  onSelected: (on) => setState(() {
                    if (on) {
                      _groups.add(g);
                    } else {
                      _groups.remove(g);
                    }
                  }),
                ),
            ],
          ),
          if (_groups.contains('specific')) ...[
            const SizedBox(height: 12),
            _peoplePicker(players, coaches),
          ],
          const SizedBox(height: 20),
          _label(L.t('Type', 'النوع')),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in _types.entries)
                ChoiceChip(
                  avatar: Icon(
                    e.value.icon,
                    size: 18,
                    color: _type == e.key ? e.value.fg : Hp.muted,
                  ),
                  label: Text(e.value.label),
                  selected: _type == e.key,
                  showCheckmark: false,
                  selectedColor: e.value.bg,
                  backgroundColor: Hp.surface,
                  side: BorderSide(
                    color: _type == e.key ? e.value.fg : Hp.line,
                  ),
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _type == e.key ? e.value.fg : Hp.ink,
                  ),
                  onSelected: (_) => setState(() => _type = e.key),
                ),
            ],
          ),
          const SizedBox(height: 20),
          _label(L.t('Title', 'العنوان')),
          TextField(
            controller: _title,
            maxLength: _titleMax,
            decoration: deco(
              L.t(
                'e.g. The gym is closed on Friday',
                'مثلاً: النادي مسكّر يوم الجمعة',
              ),
            ),
          ),
          const SizedBox(height: 8),
          _label(L.t('Message', 'نص الرسالة')),
          TextField(
            controller: _body,
            maxLength: _bodyMax,
            minLines: 4,
            maxLines: 8,
            decoration: deco(L.t('Write the message…', 'اكتب الرسالة…')),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  total == 0
                      ? L.t('Nobody chosen yet', 'لسا ما اخترت حدا')
                      : L.t('Goes to $total people', 'رح توصل لـ $total شخص'),
                  style: const TextStyle(
                    color: Hp.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Hp.orange,
                  foregroundColor: Hp.onOrange,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28,
                    vertical: 18,
                  ),
                ),
                onPressed: _sending ? null : () => _send(total),
                icon: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
                label: Text(L.t('Send', 'إرسال')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _label(String s) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      s,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        color: Hp.inkSoft,
      ),
    ),
  );

  Widget _peoplePicker(List<UserModel> players, List<UserModel> coaches) {
    final coachIds = coaches.map((c) => c.uid).toSet();
    final everyone = [...players, ...coaches];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Autocomplete<UserModel>(
          displayStringForOption: playerName,
          optionsBuilder: (v) {
            final q = v.text.trim().toLowerCase();
            if (q.isEmpty) return const Iterable<UserModel>.empty();
            return everyone
                .where(
                  (u) =>
                      !_people.any((p) => p.uid == u.uid) &&
                      (playerName(u).toLowerCase().contains(q) ||
                          (u.phone ?? '').contains(q)),
                )
                .take(10);
          },
          onSelected: (u) => setState(() => _people.add(u)),
          fieldViewBuilder: (context, ctrl, focus, onSubmit) => TextField(
            controller: ctrl,
            focusNode: focus,
            onSubmitted: (_) => onSubmit(),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.person_search),
              hintText: L.t(
                'Type a name or phone, then pick',
                'اكتب اسم أو رقم واختار',
              ),
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          optionsViewBuilder: (context, onSelected, options) => Align(
            alignment: AlignmentDirectional.topStart,
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 420,
                  maxHeight: 320,
                ),
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  shrinkWrap: true,
                  children: [
                    for (final u in options)
                      ListTile(
                        dense: true,
                        title: Text(playerName(u)),
                        subtitle: u.phone == null
                            ? null
                            : Text(u.phone!, textDirection: TextDirection.ltr),
                        trailing: Text(
                          coachIds.contains(u.uid)
                              ? L.t('Coach', 'كوتش')
                              : L.t('Player', 'لاعب'),
                          style: const TextStyle(color: Hp.muted),
                        ),
                        onTap: () => onSelected(u),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_people.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final u in _people)
                InputChip(
                  label: Text(playerName(u)),
                  onDeleted: () => setState(
                    () => _people.removeWhere((p) => p.uid == u.uid),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  // ── Preview ────────────────────────────────────────────────────────────────

  Widget _preview(int total) {
    final t = _types[_type]!;
    final title = _title.text.trim();
    final body = _body.text.trim();
    return DesktopCard(
      title: L.t('How it will look', 'هيك رح تبين'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Hp.ground,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Hp.line),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: t.bg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(t.icon, color: t.fg),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title.isEmpty ? L.t('Title', 'العنوان') : title,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: title.isEmpty ? Hp.muted : Hp.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        body.isEmpty
                            ? L.t(
                                'The message shows here.',
                                'نص الرسالة بيبين هون.',
                              )
                            : body,
                        style: TextStyle(
                          color: body.isEmpty ? Hp.muted : Hp.inkSoft,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _fact(Icons.group_outlined, L.t('Recipients', 'المستلمين'), '$total'),
          _fact(
            Icons.label_outline,
            L.t('Groups', 'المجموعات'),
            _groups.isEmpty ? '—' : _groups.map(_groupLabel).join('، '),
          ),
          _fact(t.icon, L.t('Type', 'النوع'), t.label),
        ],
      ),
    );
  }

  Widget _fact(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Hp.muted),
        const SizedBox(width: 10),
        SizedBox(
          width: 110,
          child: Text(label, style: const TextStyle(color: Hp.muted)),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700, color: Hp.ink),
          ),
        ),
      ],
    ),
  );

  // ── Sent history ───────────────────────────────────────────────────────────

  Widget _history() {
    final async = ref.watch(adminNotifHistoryProvider(_gymId));
    return async.when(
      loading: () => const LoadingBox(),
      error: (e, _) => ErrorBox(e),
      data: (docs) => DesktopTable(
        columns: [
          (L.t('Type', 'النوع'), 2),
          (L.t('Title', 'العنوان'), 4),
          (L.t('Message', 'الرسالة'), 6),
          (L.t('To', 'إلى'), 3),
          (L.t('Sent', 'انبعتت'), 3),
          ('', 1),
        ],
        emptyText: L.t(
          'Nothing sent in the last 30 days.',
          'ما انبعت إشي آخر ٣٠ يوم.',
        ),
        rows: [
          for (final d in docs)
            [
              _typeChip(d['type'] as String?),
              cellText(d['title'] as String? ?? '', bold: true),
              cellText(d['body'] as String? ?? '', color: Hp.inkSoft),
              cellText(
                ((d['targetGroups'] as List?) ?? const [])
                    .map((g) => _groupLabel('$g'))
                    .join('، '),
              ),
              cellText(_when(d['sentAt'])),
              IconButton(
                tooltip: L.t('Delete from history', 'حذف من السجل'),
                icon: const Icon(Icons.delete_outline, color: Hp.muted),
                onPressed: () => _deleteHistory(d['id'] as String?),
              ),
            ],
        ],
        onRowTap: (i) => _openMessage(docs[i]),
      ),
    );
  }

  Future<void> _deleteHistory(String? id) async {
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Delete from history?', 'حذف من السجل؟')),
        content: Text(
          L.t(
            'Only removes it from your list. People who got it keep it.',
            'بينحذف من سجلك بس. اللي وصلتهم بتضل عندهم.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Hp.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Delete', 'حذف')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref
        .read(adminRepositoryProvider)
        .deleteNotificationHistoryItem(_gymId, id);
  }

  // ── From NEXUS ─────────────────────────────────────────────────────────────

  Widget _inbox(List<Map<String, dynamic>> msgs) {
    return DesktopTable(
      columns: [
        ('', 1),
        (L.t('Title', 'العنوان'), 4),
        (L.t('Message', 'الرسالة'), 8),
        (L.t('Date', 'التاريخ'), 3),
      ],
      emptyText: L.t('No messages from NEXUS.', 'ما في رسائل من NEXUS.'),
      rows: [
        for (final m in msgs)
          [
            m['read'] == true
                ? const SizedBox.shrink()
                : Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Hp.orange,
                      shape: BoxShape.circle,
                    ),
                  ),
            cellText(m['title'] as String? ?? '', bold: m['read'] != true),
            cellText(m['body'] as String? ?? '', color: Hp.inkSoft),
            cellText(_when(m['sentAt'])),
          ],
      ],
      onRowTap: (i) {
        final m = msgs[i];
        final id = m['id'] as String?;
        if (m['read'] != true && id != null) {
          ref
              .read(adminRepositoryProvider)
              .markSuperAdminMessageRead(_gymId, id);
        }
        _openMessage(m);
      },
    );
  }

  // ── Shared bits ────────────────────────────────────────────────────────────

  Widget _typeChip(String? type) {
    final t = _types[type] ?? _types['general']!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(t.icon, size: 14, color: t.fg),
          const SizedBox(width: 4),
          Text(
            t.label,
            style: TextStyle(
              color: t.fg,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  String _when(Object? ts) {
    if (ts is! Timestamp) return '—';
    return DateFormat('dd/MM/yyyy  HH:mm', 'en').format(ts.toDate());
  }

  void _openMessage(Map<String, dynamic> m) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(m['title'] as String? ?? ''),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _when(m['sentAt']),
                  style: const TextStyle(color: Hp.muted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                SelectableText(
                  m['body'] as String? ?? '',
                  style: const TextStyle(height: 1.5, fontSize: 15),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(L.t('Close', 'إغلاق')),
          ),
        ],
      ),
    );
  }
}
