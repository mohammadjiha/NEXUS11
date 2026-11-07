import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../shell/sa_ui.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Building blocks for the super admin's "see everything" screens: a live list
// over any query, and a page that shows every field of any document. They
// read documents as plain maps on purpose — the app's own models skip what
// they don't know, and here nothing may be skipped.
// ─────────────────────────────────────────────────────────────────────────────

String saWhen(DateTime? d) {
  if (d == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

String saDay(DateTime? d) {
  if (d == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// "قبل 3 أيام"-style age of [d].
String saAgo(DateTime? d) {
  if (d == null) return '—';
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 1) return L.t('now', 'هلأ');
  if (m < 60) return L.t('${m}m ago', 'قبل $m د');
  final h = m ~/ 60;
  if (h < 24) return L.t('${h}h ago', 'قبل $h س');
  final days = h ~/ 24;
  if (days < 60) return L.t('$days days ago', 'قبل $days يوم');
  return saDay(d);
}

/// The document's own time, whatever the collection called it.
DateTime? saDocTime(Map<String, dynamic> d) {
  for (final k in const [
    'createdAt', 'timestamp', 'at', 'paymentDate', 'lastMessageTime',
    'lastMessageAt', 'updatedAt', 'timestampIso', 'date', 'addedAt',
    'sentAt', 'checkedInAt', 'firstSeenAt',
  ]) {
    final t = saDate(d[k]);
    if (t != null) return t;
  }
  return null;
}

String saMoney(Object? v) {
  final x = v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
  return x % 1 == 0 ? x.toInt().toString() : x.toStringAsFixed(2);
}

/// One value, readable: dates as dates, lists and maps folded.
String saValueText(Object? v) {
  if (v == null) return '—';
  if (v is Timestamp) return saWhen(v.toDate());
  if (v is DateTime) return saWhen(v);
  if (v is bool) return v ? L.t('Yes', 'نعم') : L.t('No', 'لا');
  if (v is GeoPoint) return '${v.latitude}, ${v.longitude}';
  if (v is DocumentReference) return v.path;
  if (v is List) {
    if (v.isEmpty) return '[]';
    if (v.every((e) => e is! Map && e is! List)) {
      return v.map(saValueText).join(L.t(', ', '، '));
    }
    return L.t('${v.length} items', '${v.length} عنصر');
  }
  if (v is Map) return L.t('${v.length} fields', '${v.length} حقل');
  final s = '$v';
  final iso = s.length >= 10 && s.length <= 32 ? DateTime.tryParse(s) : null;
  if (iso != null && s.contains('-')) return saWhen(iso);
  return s;
}

// ── Audit (client side) ──────────────────────────────────────────────────────

/// A line in the audit log for a super admin action that changes neither a
/// person's nor a gym's document (those the server logs by itself): deleting
/// a post, a message, a config switch…
class SaAudit {
  SaAudit._();

  static Future<void> log({
    required String action,
    required String targetType,
    String targetId = '',
    String targetLabel = '',
    String gymId = '',
    Map<String, dynamic> details = const {},
  }) async {
    final me = FirebaseAuth.instance.currentUser;
    if (me == null) return;
    try {
      await FirebaseFirestore.instance.collection('adminAuditLog').add({
        'action': action,
        'targetType': targetType,
        'targetId': targetId,
        'targetLabel': targetLabel,
        'gymId': gymId,
        'details': details,
        'actorUid': me.uid,
        'actorName': (me.displayName ?? '').trim().isNotEmpty
            ? me.displayName
            : (me.email ?? ''),
        'actorRole': 'super_admin',
        'source': 'client',
        'at': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // The log must never be the reason an action fails.
    }
  }
}

/// Runs [f] with a snackbar for the outcome — the super admin screens' one
/// way of reporting a write.
Future<bool> saRun(BuildContext context, Future<void> Function() f,
    {String? ok}) async {
  try {
    await f();
    if (context.mounted) AppSnackbar.auto(context, ok ?? L.t('Done ✅', 'تم ✅'));
    return true;
  } catch (e) {
    final msg = e is FirebaseException
        ? (e.message ?? e.code)
        : e is StateError
            ? e.message
            : '$e';
    if (context.mounted) AppSnackbar.auto(context, L.t("Didn't work: $msg", 'ما زبط: $msg'));
    return false;
  }
}

Future<bool> saConfirm(BuildContext context, String title, String body,
    {String? yes, bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء'))),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(yes ?? L.t('Confirm', 'تأكيد'),
              style: TextStyle(color: danger ? Ax.danger : Ax.orangeText)),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Asks for one line of text; null when cancelled.
Future<String?> saAskText(BuildContext context, String title,
    {String initial = '', String hint = '', TextInputType? keyboard,
    int maxLines = 1}) async {
  final c = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        keyboardType: keyboard,
        maxLines: maxLines,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: Text(L.t('Cancel', 'إلغاء'))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: Text(L.t('Save', 'حفظ'))),
      ],
    ),
  );
  return r;
}

void saPush(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

// ── Screens ──────────────────────────────────────────────────────────────────

/// A full page: navy hero, then [body].
class SaPage extends StatelessWidget {
  const SaPage({
    super.key,
    required this.title,
    this.subtitle,
    this.heroChild,
    required this.body,
    this.actions,
  });

  final String title;
  final String? subtitle;
  final Widget? heroChild;
  final Widget body;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Ax.ground,
        body: Column(children: [
          SaHero(
            title: title,
            subtitle: subtitle,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              ...?actions,
              IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ]),
            child: heroChild,
          ),
          Expanded(child: body),
        ]),
      );
}

typedef SaDocTileBuilder = Widget Function(
    BuildContext context, DocumentSnapshot<Map<String, dynamic>> doc);

/// Live list over [query]. Without [orderedByQuery] the newest come first by
/// [saDocTime], sorted here — so a collection whose documents don't all carry
/// one ordered field still shows every document.
class SaLiveList extends StatefulWidget {
  const SaLiveList({
    super.key,
    required this.query,
    required this.tile,
    this.limit = 300,
    this.orderedByQuery = false,
    this.filter,
    this.empty,
    this.header,
    this.padding,
  });

  final Query<Map<String, dynamic>> query;
  final SaDocTileBuilder tile;
  final int limit;
  final bool orderedByQuery;
  final bool Function(Map<String, dynamic> data)? filter;
  final String? empty;
  final Widget? header;
  final EdgeInsets? padding;

  @override
  State<SaLiveList> createState() => _SaLiveListState();
}

class _SaLiveListState extends State<SaLiveList> {
  late Stream<QuerySnapshot<Map<String, dynamic>>> _stream;

  @override
  void initState() {
    super.initState();
    _stream = widget.query.limit(widget.limit).snapshots();
  }

  @override
  void didUpdateWidget(covariant SaLiveList old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query || old.limit != widget.limit) {
      _stream = widget.query.limit(widget.limit).snapshots();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) {
          return _message(L.t("Couldn't read: ${snap.error}", 'ما قدرنا نقرا: ${snap.error}'));
        }
        if (!snap.hasData) {
          return const SkeletonListPage();
        }
        var docs = snap.data!.docs.toList();
        if (widget.filter != null) {
          docs = docs.where((d) => widget.filter!(d.data())).toList();
        }
        if (!widget.orderedByQuery) {
          docs.sort((a, b) {
            final x = saDocTime(a.data()), y = saDocTime(b.data());
            if (x == null && y == null) return 0;
            if (x == null) return 1;
            if (y == null) return -1;
            return y.compareTo(x);
          });
        }
        final pad = widget.padding ?? EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 6.h);
        return ListView.builder(
          padding: pad,
          itemCount: docs.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) return widget.header ?? const SizedBox.shrink();
            if (i == 1) {
              return Padding(
                padding: EdgeInsets.only(bottom: 1.h, top: 0.5.h),
                child: Text(
                  docs.isEmpty
                      ? (widget.empty ?? L.t('Nothing here', 'ما في شي'))
                      : L.t("${docs.length}${snap.data!.docs.length >= widget.limit ? '+' : ''} items", '${docs.length}${snap.data!.docs.length >= widget.limit ? '+' : ''} عنصر'),
                  style: TextStyle(fontSize: 13.5.sp, color: Ax.muted),
                ),
              );
            }
            final d = docs[i - 2];
            return Padding(
              padding: EdgeInsets.only(bottom: 1.h),
              child: Container(
                decoration: Ax.card,
                child: widget.tile(context, d),
              ),
            );
          },
        );
      },
    );
  }

  Widget _message(String t) => Center(
        child: Padding(
          padding: EdgeInsets.all(6.w),
          child: Text(t,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
        ),
      );
}

/// A page listing [query] with tiles from [tile] (or a plain default tile that
/// opens [SaDocScreen]).
class SaListScreen extends StatelessWidget {
  const SaListScreen({
    super.key,
    required this.title,
    this.subtitle,
    required this.query,
    this.tile,
    this.itemTitle,
    this.itemSubtitle,
    this.icon = Icons.description_rounded,
    this.allowDelete = false,
    this.orderedByQuery = false,
    this.limit = 300,
    this.filter,
    this.header,
  });

  final String title;
  final String? subtitle;
  final Query<Map<String, dynamic>> query;
  final SaDocTileBuilder? tile;
  final String Function(Map<String, dynamic> d)? itemTitle;
  final String Function(Map<String, dynamic> d)? itemSubtitle;
  final IconData icon;
  final bool allowDelete;
  final bool orderedByQuery;
  final int limit;
  final bool Function(Map<String, dynamic> d)? filter;
  final Widget? header;

  @override
  Widget build(BuildContext context) => SaPage(
        title: title,
        subtitle: subtitle,
        body: SaLiveList(
          query: query,
          orderedByQuery: orderedByQuery,
          limit: limit,
          filter: filter,
          header: header,
          tile: tile ??
              (context, doc) {
                final d = doc.data() ?? const <String, dynamic>{};
                final t = itemTitle?.call(d) ?? doc.id;
                final when = saDocTime(d);
                final sub = itemSubtitle?.call(d) ?? saWhen(when);
                return SaTile(
                  icon: icon,
                  title: t.isEmpty ? doc.id : t,
                  subtitle: sub,
                  onTap: () => saPush(
                    context,
                    SaDocScreen(
                      title: t.isEmpty ? doc.id : t,
                      ref: doc.reference,
                      allowDelete: allowDelete,
                    ),
                  ),
                );
              },
        ),
      );
}

/// Every field of one document, live, with an optional delete.
class SaDocScreen extends StatelessWidget {
  const SaDocScreen({
    super.key,
    required this.title,
    required this.ref,
    this.allowDelete = false,
    this.actions = const [],
  });

  final String title;
  final DocumentReference<Map<String, dynamic>> ref;
  final bool allowDelete;

  /// Extra buttons under the fields: (label, icon, action).
  final List<(String, IconData, Future<void> Function(BuildContext))> actions;

  @override
  Widget build(BuildContext context) {
    return SaPage(
      title: title,
      subtitle: ref.path,
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: ref.snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('${snap.error}'));
          }
          if (!snap.hasData) {
            return const SkeletonListPage();
          }
          final data = snap.data!.data();
          if (data == null) {
            return Center(child: Text(L.t("Deleted or doesn't exist", 'انحذف أو مش موجود')));
          }
          return ListView(
            padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 6.h),
            children: [
              Container(
                padding: EdgeInsets.all(3.5.w),
                decoration: Ax.card,
                child: SaFields(data: data),
              ),
              for (final a in actions) ...[
                SizedBox(height: 1.2.h),
                OutlinedButton.icon(
                  onPressed: () => a.$3(context),
                  icon: Icon(a.$2),
                  label: Text(a.$1),
                ),
              ],
              if (allowDelete) ...[
                SizedBox(height: 2.h),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Ax.danger),
                  icon: const Icon(Icons.delete_forever_rounded),
                  label: Text(L.t('Delete this record', 'حذف هالسجل')),
                  onPressed: () async {
                    if (!await saConfirm(context, L.t('Delete?', 'حذف؟'),
                        L.t('It will be deleted for good ($title).', 'رح ينحذف نهائياً ($title).'),
                        yes: L.t('Delete', 'احذف'), danger: true)) {
                      return;
                    }
                    if (!context.mounted) return;
                    final ok = await saRun(context, () async {
                      await ref.delete();
                      unawaited(SaAudit.log(
                        action: 'doc.delete',
                        targetType: 'doc',
                        targetId: ref.path,
                        targetLabel: title,
                        gymId: '${data['gymId'] ?? ''}',
                      ));
                    }, ok: L.t('Deleted ✅', 'انحذف ✅'));
                    if (ok && context.mounted) Navigator.of(context).maybePop();
                  },
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// A document's fields, sorted, nested maps and lists indented. Long-press a
/// value to copy it.
class SaFields extends StatelessWidget {
  const SaFields({super.key, required this.data, this.depth = 0});
  final Map<String, dynamic> data;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final keys = data.keys.toList()..sort();
    if (keys.isEmpty) {
      return Text(L.t('Empty', 'فاضي'), style: TextStyle(color: Ax.muted, fontSize: 13.sp));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final k in keys) _row(context, k, data[k])],
    );
  }

  Widget _row(BuildContext context, String k, Object? v) {
    final nested = (v is Map && v.isNotEmpty) ||
        (v is List && v.any((e) => e is Map || e is List));
    final label = Text(
      k,
      textDirection: TextDirection.ltr,
      style: TextStyle(
          fontSize: 12.5.sp, color: Ax.muted, fontWeight: FontWeight.w700),
    );
    if (!nested) {
      final text = saValueText(v);
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 0.5.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            label,
            GestureDetector(
              onLongPress: () {
                Clipboard.setData(ClipboardData(text: text));
                AppSnackbar.auto(context, L.t('Copied ✅', 'انسخ ✅'));
              },
              child: Text(text,
                  style: TextStyle(
                      fontSize: 14.sp,
                      color: Ax.ink,
                      fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );
    }
    final Map<String, dynamic> inner = v is Map
        ? v.map((key, value) => MapEntry('$key', value))
        : {
            for (var i = 0; i < (v as List).length; i++) '#${i + 1}': v[i],
          };
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 0.5.h),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsetsDirectional.only(start: 3.w),
        title: label,
        subtitle: Text(saValueText(v),
            style: TextStyle(fontSize: 13.sp, color: Ax.ink)),
        children: [
          depth > 6
              ? Text(saValueText(v))
              : SaFields(data: inner, depth: depth + 1),
        ],
      ),
    );
  }
}

/// "N" from a count() aggregate, or "…" while it loads.
class SaCount extends StatefulWidget {
  const SaCount(this.query, {super.key, this.style});
  final Query<Map<String, dynamic>> query;
  final TextStyle? style;

  @override
  State<SaCount> createState() => _SaCountState();
}

class _SaCountState extends State<SaCount> {
  late final Future<int?> _f =
      widget.query.count().get().then((r) => r.count).catchError((_) => null);

  @override
  Widget build(BuildContext context) => FutureBuilder<int?>(
        future: _f,
        builder: (_, s) => Text(
          s.connectionState != ConnectionState.done
              ? '…'
              : (s.data == null ? '?' : '${s.data}'),
          style: widget.style ??
              TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.ink),
        ),
      );
}

/// A row of filter chips.
class SaChips extends StatelessWidget {
  const SaChips({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final e in options.entries)
            Padding(
              padding: EdgeInsetsDirectional.only(end: 2.w),
              child: ChoiceChip(
                label: Text(e.value),
                selected: value == e.key,
                onSelected: (_) => onChanged(e.key),
                selectedColor: Ax.orange.withValues(alpha: 0.18),
                labelStyle: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w800,
                  color: value == e.key ? Ax.orangeText : Ax.ink,
                ),
              ),
            ),
        ]),
      );
}
