import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../core/design/app_glyph.dart';
import '../../core/design/nexus_athletic.dart';
import '../../core/widgets/app_snackbar.dart';
import '../auth/data/auth_repository.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Live support chat — any signed-in user ↔ the super admin.
//
//   supportTickets/{id}            uid, userName, userRole, userGymId, phone,
//                                  status open|closed, lastMessage, lastSender,
//                                  unreadForAdmin, unreadForUser, createdAt,
//                                  updatedAt, closedAt
//   supportTickets/{id}/messages   sender user|admin|system, senderUid, text,
//                                  createdAt
//
// Realtime through Firestore snapshots; pushes come from the
// onSupportMessageCreated Cloud Function. Rules: firestore.rules → supportTickets.
// ─────────────────────────────────────────────────────────────────────────────

final _db = FirebaseFirestore.instance;
CollectionReference<Map<String, dynamic>> get supportTickets =>
    _db.collection('supportTickets');

class SupportMessage {
  const SupportMessage({
    required this.id,
    required this.sender,
    required this.text,
    this.at,
  });
  final String id;
  final String sender; // user | admin | system
  final String text;
  final DateTime? at;

  factory SupportMessage.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    final ts = m['createdAt'];
    return SupportMessage(
      id: d.id,
      sender: m['sender'] as String? ?? 'user',
      text: m['text'] as String? ?? '',
      at: ts is Timestamp ? ts.toDate() : null,
    );
  }
}

/// This user's tickets, newest first (sorted here — no composite index).
final mySupportTicketsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      final uid = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.uid));
      if (uid == null) return Stream.value(const []);
      return supportTickets.where('uid', isEqualTo: uid).snapshots().map(
            (s) => s.docs.map((d) => {...d.data(), 'id': d.id}).toList()
              ..sort((a, b) => _ms(b['updatedAt']).compareTo(_ms(a['updatedAt']))),
          );
    });

int _ms(Object? v) => v is Timestamp ? v.millisecondsSinceEpoch : 1 << 62;

final supportMessagesProvider = StreamProvider.autoDispose
    .family<List<SupportMessage>, String>((ref, ticketId) {
      return supportTickets
          .doc(ticketId)
          .collection('messages')
          .orderBy('createdAt')
          .limitToLast(300)
          .snapshots()
          .map((s) => s.docs.map(SupportMessage.fromDoc).toList());
    });

class SupportApi {
  SupportApi._();

  static String _clip(String t) => t.length > 120 ? '${t.substring(0, 120)}…' : t;

  /// Opens a ticket with its first message. Returns the ticket id.
  static Future<String> open({
    required String uid,
    required String userName,
    required String role,
    required String gymId,
    required String phone,
    required String text,
  }) async {
    final ref = supportTickets.doc();
    await ref.set({
      'uid': uid,
      'userName': userName,
      'userRole': role,
      'userGymId': gymId,
      'phone': phone,
      'status': 'open',
      'lastMessage': _clip(text),
      'lastSender': 'user',
      'unreadForAdmin': true,
      'unreadForUser': false,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await ref.collection('messages').add({
      'sender': 'user',
      'senderUid': uid,
      'text': text,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  static Future<void> sendAsUser(String ticketId, String uid, String text) async {
    final ref = supportTickets.doc(ticketId);
    await ref.collection('messages').add({
      'sender': 'user',
      'senderUid': uid,
      'text': text,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await ref.update({
      'lastMessage': _clip(text),
      'lastSender': 'user',
      'unreadForAdmin': true,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> sendAsAdmin(String ticketId, String uid, String text) async {
    final ref = supportTickets.doc(ticketId);
    await ref.collection('messages').add({
      'sender': 'admin',
      'senderUid': uid,
      'text': text,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await ref.update({
      'lastMessage': _clip(text),
      'lastSender': 'admin',
      'unreadForUser': true,
      'unreadForAdmin': false,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> markRead(String ticketId, {required bool admin}) =>
      supportTickets
          .doc(ticketId)
          .update({admin ? 'unreadForAdmin' : 'unreadForUser': false});

  /// Closing leaves a note in the thread so the user sees why it ended.
  static Future<void> setClosed(String ticketId, String adminUid, bool closed) async {
    final ref = supportTickets.doc(ticketId);
    final note = closed
        ? 'انحلّت المشكلة وانسكّرت المحادثة. إذا احتجت إشي تاني افتح محادثة جديدة.'
        : 'انفتحت المحادثة من جديد.';
    await ref.collection('messages').add({
      'sender': 'system',
      'senderUid': adminUid,
      'text': note,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await ref.update({
      'status': closed ? 'closed' : 'open',
      if (closed) 'closedAt': FieldValue.serverTimestamp(),
      'lastMessage': note,
      'lastSender': 'system',
      'unreadForUser': true,
      'unreadForAdmin': false,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}

// ── Shared widgets ───────────────────────────────────────────────────────────

String _hm(DateTime? d) => d == null
    ? ''
    : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// The thread. [mine] is the sender value drawn on the "own" side.
class SupportThread extends ConsumerStatefulWidget {
  const SupportThread({super.key, required this.ticketId, required this.mine});
  final String ticketId;
  final String mine;

  @override
  ConsumerState<SupportThread> createState() => _SupportThreadState();
}

class _SupportThreadState extends ConsumerState<SupportThread> {
  @override
  Widget build(BuildContext context) {
    final msgs = ref.watch(supportMessagesProvider(widget.ticketId)).asData?.value ??
        const <SupportMessage>[];
    // Newest at the bottom, and the list opens there.
    final list = msgs.reversed.toList();
    return ListView.builder(
      reverse: true,
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.5.h),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final m = list[i];
        if (m.sender == 'system') {
          return Padding(
            padding: EdgeInsets.symmetric(vertical: 1.h),
            child: Center(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
                decoration: BoxDecoration(
                  color: Ax.goodBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(m.text,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5.sp, color: Ax.goodText)),
              ),
            ),
          );
        }
        final own = m.sender == widget.mine;
        return Align(
          // RTL: start is the right edge — own messages sit there.
          alignment: own ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
          child: Container(
            constraints: BoxConstraints(maxWidth: 75.w),
            margin: EdgeInsets.only(bottom: 0.8.h),
            padding: EdgeInsets.fromLTRB(3.5.w, 1.1.h, 3.5.w, 0.8.h),
            decoration: BoxDecoration(
              color: own ? Ax.ink : Colors.white,
              borderRadius: BorderRadius.circular(4.w),
              boxShadow: own ? null : Ax.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(m.text,
                    style: TextStyle(
                        fontSize: 14.sp,
                        height: 1.4,
                        color: own ? Colors.white : Ax.ink)),
                SizedBox(height: 0.3.h),
                Text(_hm(m.at),
                    style: TextStyle(
                        fontSize: 12.5.sp,
                        color: own ? Ax.onHeroMuted : Ax.muted)),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Text box + send button.
class SupportComposer extends StatefulWidget {
  const SupportComposer({super.key, required this.onSend, this.hint});
  final Future<void> Function(String text) onSend;
  final String? hint;

  @override
  State<SupportComposer> createState() => _SupportComposerState();
}

class _SupportComposerState extends State<SupportComposer> {
  final _c = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = _c.text.trim();
    if (t.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.onSend(t.length > 2000 ? t.substring(0, 2000) : t);
      _c.clear();
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, 'ما انبعتت: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: EdgeInsets.fromLTRB(3.w, 1.h, 3.w, 1.h),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Ax.line)),
        ),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _c,
              minLines: 1,
              maxLines: 5,
              textInputAction: TextInputAction.newline,
              style: TextStyle(fontSize: 14.sp, color: Ax.ink),
              decoration: InputDecoration(
                hintText: widget.hint ?? 'اكتب رسالتك…',
                hintStyle: TextStyle(fontSize: 14.sp, color: Ax.muted),
                filled: true,
                fillColor: Ax.fill,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6.w),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          SizedBox(width: 2.w),
          GestureDetector(
            onTap: _send,
            child: Container(
              width: 12.w,
              height: 12.w,
              decoration: const BoxDecoration(
                color: Ax.orange,
                shape: BoxShape.circle,
              ),
              child: _busy
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : AppGlyph(PhosphorIconsDuotone.paperPlaneRight, matchTextDirection: true, color: Colors.white, size: 18.sp),
            ),
          ),
        ]),
      ),
    );
  }
}

// ── The user's screen ────────────────────────────────────────────────────────

class SupportChatScreen extends ConsumerStatefulWidget {
  const SupportChatScreen({super.key});

  @override
  ConsumerState<SupportChatScreen> createState() => _SupportChatScreenState();
}

class _SupportChatScreenState extends ConsumerState<SupportChatScreen> {
  /// Set when the user chooses to start over after a closed conversation.
  bool _startNew = false;
  String? _lastMarked;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final tickets = ref.watch(mySupportTicketsProvider);
    final latest = (tickets.asData?.value ?? const []).firstOrNull;
    final open = latest != null && latest['status'] == 'open' && !_startNew
        ? latest
        : null;
    final closed = latest != null && latest['status'] != 'open' && !_startNew
        ? latest
        : null;
    final shown = open ?? closed;

    // Opening the chat reads the admin's replies.
    if (shown != null && shown['unreadForUser'] == true && _lastMarked != shown['id']) {
      _lastMarked = shown['id'] as String;
      SupportApi.markRead(_lastMarked!, admin: false).catchError((_) {});
    }

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        _header(context),
        Expanded(
          child: tickets.isLoading
              ? const Center(child: CircularProgressIndicator(color: Ax.orange))
              : shown == null
                  ? _intro()
                  : SupportThread(ticketId: shown['id'] as String, mine: 'user'),
        ),
        if (closed != null)
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 1.5.h),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Ax.orange,
                    padding: EdgeInsets.symmetric(vertical: 1.6.h),
                  ),
                  onPressed: () => setState(() => _startNew = true),
                  child: Text('ابدأ محادثة جديدة',
                      style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
          )
        else if (me != null)
          SupportComposer(
            hint: open == null ? 'احكيلنا شو المشكلة…' : null,
            onSend: (t) async {
              if (open != null) {
                await SupportApi.sendAsUser(open['id'] as String, me.uid, t);
              } else {
                await SupportApi.open(
                  uid: me.uid,
                  userName: '${me.firstName ?? ''} ${me.lastName ?? ''}'.trim().isEmpty
                      ? me.email
                      : '${me.firstName ?? ''} ${me.lastName ?? ''}'.trim(),
                  role: me.role ?? 'player',
                  gymId: me.gymId ?? '',
                  phone: me.phone ?? '',
                  text: t,
                );
                if (mounted) setState(() => _startNew = false);
              }
            },
          ),
      ]),
    );
  }

  Widget _header(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(4.w, top + 1.2.h, 4.w, 2.h),
      decoration: BoxDecoration(
        color: Ax.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(6.w)),
        boxShadow: Ax.heroShadow,
      ),
      child: Row(children: [
        IconButton(
          // arrow_back mirrors itself in Arabic (points right = back).
          icon: const AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true, color: Colors.white),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        SizedBox(width: 1.w),
        Container(
          width: 11.w,
          height: 11.w,
          decoration: const BoxDecoration(color: Ax.orange, shape: BoxShape.circle),
          child: AppGlyph(PhosphorIconsDuotone.headset, color: Colors.white, size: 18.sp),
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('الدعم المباشر',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 19.sp,
                      fontWeight: FontWeight.w900)),
              Text('فريق NEXUS بيرد عليك هون',
                  style: TextStyle(color: Ax.onHeroMuted, fontSize: 12.5.sp)),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _intro() => Center(
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 10.w),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 20.w,
          height: 20.w,
          decoration: const BoxDecoration(color: Ax.orangeBg, shape: BoxShape.circle),
          child: AppGlyph(PhosphorIconsDuotone.chats, color: Ax.orangeText, size: 30.sp),
        ),
        SizedBox(height: 2.h),
        Text('كيف فينا نساعدك؟',
            style: TextStyle(
                fontSize: 19.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
        SizedBox(height: 1.h),
        Text(
          'اكتب مشكلتك تحت وبيوصلك الرد هون وكإشعار. المحادثة بتضل مفتوحة لحد ما تنحل.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.sp, color: Ax.muted, height: 1.5),
        ),
      ]),
    ),
  );
}
