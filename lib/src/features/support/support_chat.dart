import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import '../../core/widgets/app_snackbar.dart';
import '../../core/widgets/pressable.dart';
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
        ? L.t('The issue is solved and the chat is closed. If you need anything else, start a new chat.', 'انحلّت المشكلة وانسكّرت المحادثة. إذا احتجت إشي تاني افتح محادثة جديدة.')
        : L.t('The chat has been reopened.', 'انفتحت المحادثة من جديد.');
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
  /// A tail on the top corner by the sender, like the AI coach chat.
  BorderRadius _bubbleRadius(bool own) => BorderRadiusDirectional.only(
        topStart: Radius.circular(own ? 6 : 20),
        topEnd: Radius.circular(own ? 20 : 6),
        bottomStart: const Radius.circular(20),
        bottomEnd: const Radius.circular(20),
      ).resolve(Directionality.of(context));

  @override
  Widget build(BuildContext context) {
    final msgs = ref.watch(supportMessagesProvider(widget.ticketId)).asData?.value ??
        const <SupportMessage>[];
    // Newest at the bottom, and the list opens there.
    final list = msgs.reversed.toList();
    return ListView.builder(
      reverse: true,
      padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 2.h),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final m = list[i];
        if (m.sender == 'system') {
          return Padding(
            padding: EdgeInsets.symmetric(vertical: 1.4.h),
            child: Center(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.8.h),
                decoration: BoxDecoration(
                  color: Hp.surface,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: Hp.line),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  AppGlyph(PhosphorIconsDuotone.checkCircle, color: Hp.good, size: 14.sp),
                  SizedBox(width: 1.5.w),
                  Flexible(
                    child: Text(m.text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w600,
                            color: Hp.muted)),
                  ),
                ]),
              ),
            ),
          );
        }
        final own = m.sender == widget.mine;
        return Padding(
          padding: EdgeInsets.only(bottom: 1.4.h),
          child: Column(
            // RTL: start is the right edge — own messages sit there.
            crossAxisAlignment:
                own ? CrossAxisAlignment.start : CrossAxisAlignment.end,
            children: [
              Container(
                constraints: BoxConstraints(maxWidth: 75.w),
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.3.h),
                decoration: BoxDecoration(
                  // Indigo, the home screen's accent: "this side is you".
                  color: own ? Hp.orange : Hp.surface,
                  borderRadius: _bubbleRadius(own),
                  boxShadow: [
                    BoxShadow(
                      color: own
                          ? Hp.orange.withValues(alpha: 0.22)
                          : Hp.ink.withValues(alpha: 0.05),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: SelectableText(m.text,
                    style: TextStyle(
                        fontSize: 15.sp,
                        height: 1.5,
                        fontWeight: own ? FontWeight.w600 : FontWeight.w500,
                        color: own ? Hp.onOrange : Hp.ink)),
              ),
              SizedBox(height: 0.5.h),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 2.w),
                child: Text(
                    // Isolated LTR so the time never reads backwards.
                    '\u2066${_hm(m.at)}\u2069',
                    style: TextStyle(
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.muted)),
              ),
            ],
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
      if (mounted) AppSnackbar.auto(context, L.t('Not sent: $e', 'ما انبعتت: $e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Hp.ink.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(3.w, 1.4.h, 3.w, 1.4.h),
          child: Container(
            padding: EdgeInsetsDirectional.only(start: 4.w, end: 1.2.w),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _c,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.ink),
                    decoration: InputDecoration(
                      hintText: widget.hint ?? L.t('Write your message…', 'اكتب رسالتك…'),
                      hintStyle: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w600,
                          color: Hp.muted),
                      // Must stay false: the app theme fills inputs white,
                      // which would paint a block over this pill.
                      filled: false,
                      border: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 1.5.h),
                    ),
                  ),
                ),
                SizedBox(width: 1.5.w),
                Padding(
                  padding: EdgeInsets.only(bottom: 0.7.h),
                  // Indigo when there is something to send, grey otherwise.
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _c,
                    builder: (context, value, _) {
                      final ready = value.text.trim().isNotEmpty && !_busy;
                      return Pressable(
                        onTap: _send,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 11.w,
                          height: 11.w,
                          decoration: BoxDecoration(
                            color: ready || _busy ? Hp.orange : Hp.faint,
                            shape: BoxShape.circle,
                            boxShadow: ready ? Hp.orangeShadow : null,
                          ),
                          alignment: Alignment.center,
                          child: _busy
                              ? SizedBox(
                                  width: 5.w,
                                  height: 5.w,
                                  child: const CircularProgressIndicator(
                                      strokeWidth: 2, color: Hp.onOrange),
                                )
                              : AppGlyph(PhosphorIconsDuotone.arrowRight,
                                  matchTextDirection: true,
                                  color: Hp.onOrange,
                                  size: 19.sp),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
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
      backgroundColor: Hp.ground,
      body: Column(children: [
        _header(context),
        Expanded(
          child: tickets.isLoading
              ? const Center(child: CircularProgressIndicator(color: Hp.orange))
              : shown == null
                  ? _intro()
                  : SupportThread(ticketId: shown['id'] as String, mine: 'user'),
        ),
        if (closed != null)
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 1.5.h),
              child: Pressable(
                onTap: () => setState(() => _startNew = true),
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(vertical: 1.8.h),
                  decoration: BoxDecoration(
                    color: Hp.orange,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: Hp.orangeShadow,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppGlyph(PhosphorIconsDuotone.chats,
                          color: Hp.onOrange, size: 17.sp),
                      SizedBox(width: 2.w),
                      Text(L.t('Start a new chat', 'ابدأ محادثة جديدة'),
                          style: TextStyle(
                              color: Hp.onOrange,
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ),
            ),
          )
        else if (me != null)
          SupportComposer(
            hint: open == null ? L.t('Tell us what the problem is…', 'احكيلنا شو المشكلة…') : null,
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

  /// White header with a soft line under it, like the AI coach chat.
  Widget _header(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(3.w, top + 1.h, 4.w, 1.4.h),
      decoration: const BoxDecoration(
        color: Hp.surface,
        border: Border(bottom: BorderSide(color: Hp.line)),
      ),
      child: Row(children: [
        Pressable(
          onTap: () => Navigator.of(context).maybePop(),
          child: Container(
            width: 10.w,
            height: 10.w,
            decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
            alignment: Alignment.center,
            // Carries matchTextDirection, so it points right in Arabic.
            child: AppGlyph(PhosphorIconsDuotone.arrowLeft,
                matchTextDirection: true, color: Hp.ink, size: 18.sp),
          ),
        ),
        SizedBox(width: 3.w),
        // The team's face, with a green "online" dot on its corner.
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 11.w,
              height: 11.w,
              decoration:
                  const BoxDecoration(color: Hp.orangeBg, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: AppGlyph(PhosphorIconsDuotone.headset,
                  color: Hp.orangeText, size: 18.sp),
            ),
            PositionedDirectional(
              end: -0.4.w,
              bottom: -0.4.w,
              child: Container(
                width: 3.4.w,
                height: 3.4.w,
                decoration: BoxDecoration(
                  color: Hp.good,
                  shape: BoxShape.circle,
                  border: Border.all(color: Hp.surface, width: 2),
                ),
              ),
            ),
          ],
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(L.t('Live support', 'الدعم المباشر'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: Hp.ink,
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.3)),
              SizedBox(height: 0.2.h),
              Text(L.t('The NEXUS team replies to you here', 'فريق NEXUS بيرد عليك هون'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: Hp.goodText,
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700)),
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
          decoration: const BoxDecoration(color: Hp.orangeBg, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: AppGlyph(PhosphorIconsDuotone.chats, color: Hp.orangeText, size: 30.sp),
        ),
        SizedBox(height: 2.h),
        Text(L.t('How can we help?', 'كيف فينا نساعدك؟'),
            style: TextStyle(
                fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
        SizedBox(height: 1.h),
        Text(
          L.t("Write your issue below and the reply reaches you here and as a notification. The chat stays open until it's solved.", 'اكتب مشكلتك تحت وبيوصلك الرد هون وكإشعار. المحادثة بتضل مفتوحة لحد ما تنحل.'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.sp, color: Hp.muted, height: 1.5),
        ),
      ]),
    ),
  );
}
