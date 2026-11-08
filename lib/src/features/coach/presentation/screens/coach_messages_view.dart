import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/utils/intl_formatter.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coaching/data/chat_repository.dart';
import '../../../coaching/models/chat_room_model.dart';
import '../../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../coaching/providers/chat_provider.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../user/models/user_model.dart';
import '../../data/coach_repository.dart';

/// «الرسائل» — the coach's chats, in the player's clean-athletic look.
///
/// UX changes, and why:
///   • Starting a chat was an unlabelled blue "+" floating over the list. It
///     is now a named button in the header, «محادثة جديدة», and the same
///     button sits in the empty state where a new coach lands first.
///   • Deleting a chat was a long-press nobody could guess. Long-press still
///     works, and every row now also has a "⋯" that offers the same delete.
///   • Unread chats stand out: bold name, orange count, a tinted row.
///   • Picking who to talk to has a search box — one name among forty.
///
/// Same chats stream, same chat ids, same delete call.
class CoachMessagesView extends ConsumerWidget {
  const CoachMessagesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coachUid = ref.watch(currentUserModelProvider.select((u) => u.value?.uid));

    if (coachUid == null) {
      return const SkeletonListPage(count: 5);
    }

    final activeChatsAsync = ref.watch(activeChatsProvider(coachUid));
    final chats = activeChatsAsync.asData?.value ?? const <ChatRoomModel>[];
    final unread = chats.where((c) => (c.unreadCounts[coachUid] ?? 0) > 0).length;

    return ColoredBox(
      color: Hp.ground,
      child: Column(
        children: [
          _header(context, ref, coachUid, unread),
          Expanded(
            child: activeChatsAsync.when(
              loading: () => const SkeletonListPage(count: 5),
              error: (error, _) => Center(
                child: Text('${'error_prefix'.tr(context)} $error',
                    style: Hp.caption.copyWith(color: Hp.danger)),
              ),
              data: (chats) {
                if (chats.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: EdgeInsets.all(NxSpace.xl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 20.w,
                            height: 20.w,
                            decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
                            child: AppGlyph(PhosphorIconsDuotone.chatsCircle, size: NxIconSize.lg, color: Hp.muted),
                          ),
                          SizedBox(height: NxSpace.md),
                          Text('no_active_conversations'.tr(context),
                              textAlign: TextAlign.center, style: Hp.body.copyWith(color: Hp.muted)),
                          SizedBox(height: NxSpace.lg),
                          _newChatButton(context, ref, coachUid, big: true),
                        ],
                      ),
                    ),
                  );
                }
                return ListView(
                  padding: EdgeInsets.fromLTRB(NxSpace.gutter, NxSpace.md, NxSpace.gutter, 14.h),
                  children: [
                    Container(
                      decoration: Hp.card,
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < chats.length; i++) ...[
                            if (i > 0) Divider(height: 1, thickness: 1, color: Hp.line, indent: 19.w),
                            _chatRow(context, ref, chats[i], coachUid),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(height: NxSpace.sm),
                    Text(
                      L.t('Tip: press and hold a chat (or tap ⋯) to delete it.',
                          'تلميح: اضغط مطوّل على المحادثة (أو ⋯) لحذفها.'),
                      textAlign: TextAlign.center,
                      style: Hp.caption,
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, WidgetRef ref, String coachUid, int unread) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(
          NxSpace.gutter,
          MediaQuery.paddingOf(context).top + NxSpace.sm,
          NxSpace.gutter,
          NxSpace.md,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadiusDirectional.only(
            bottomStart: Radius.circular(NxRadius.sheet),
            bottomEnd: Radius.circular(NxRadius.sheet),
          ),
          boxShadow: Hp.cardShadow,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('coach_messages'.tr(context), style: NxType.display.copyWith(color: Hp.ink)),
                  Text(
                    unread == 0
                        ? L.t('All caught up', 'كله مقروء')
                        : L.t('$unread unread', '$unread غير مقروءة'),
                    style: Hp.caption.copyWith(
                      color: unread == 0 ? Hp.muted : Hp.orangeText,
                      fontWeight: NxType.emphasis,
                    ),
                  ),
                ],
              ),
            ),
            _newChatButton(context, ref, coachUid),
          ],
        ),
      ),
    );
  }

  Widget _newChatButton(BuildContext context, WidgetRef ref, String coachUid, {bool big = false}) {
    return Pressable(
      onTap: () => _showNewChatModal(context, ref, coachUid),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: big ? NxSpace.lg : NxSpace.sm,
          vertical: big ? NxSpace.sm : NxSpace.xs,
        ),
        decoration: BoxDecoration(
          color: Hp.orange,
          borderRadius: NxRadius.pillAll,
          boxShadow: big ? Hp.orangeShadow : null,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          AppGlyph(PhosphorIconsDuotone.chatCircleText, size: NxIconSize.sm, color: Hp.onOrange),
          SizedBox(width: NxSpace.xxs),
          Text(L.t('New chat', 'محادثة جديدة'),
              style: (big ? NxType.body : NxType.caption).copyWith(fontWeight: NxType.strong, color: Hp.onOrange)),
        ]),
      ),
    );
  }

  Widget _chatRow(BuildContext context, WidgetRef ref, ChatRoomModel chat, String coachUid) {
    final playerUid = chat.participants.firstWhere((uid) => uid != coachUid, orElse: () => '');
    final name = chat.participantNames[playerUid] ?? 'player_label'.tr(context);
    final initials = name.isNotEmpty ? name[0].toUpperCase() : 'P';
    final unreadCount = chat.unreadCounts[coachUid] ?? 0;
    final hasUnread = unreadCount > 0;

    String timeStr = '';
    if (chat.lastMessageTime != null) {
      final now = DateTime.now();
      timeStr = now.difference(chat.lastMessageTime!).inDays == 0
          ? AppIntl.time(context, chat.lastMessageTime!)
          : AppIntl.shortDate(context, chat.lastMessageTime!);
    }

    return Material(
      color: hasUnread ? Hp.orangeBg.withValues(alpha: 0.45) : Colors.transparent,
      child: InkWell(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => HumanCoachChatScreen(
                chatId: chat.id,
                participantName: name,
                isCoachView: true,
              ),
            ),
          );
        },
        onLongPress: () => _confirmDeleteChat(context, ref, chat.id, name),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(NxSpace.md, NxSpace.sm, NxSpace.xxs, NxSpace.sm),
          child: Row(
            children: [
              Container(
                width: 12.w,
                height: 12.w,
                decoration: const BoxDecoration(color: Hp.blueBg, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Text(initials, style: Hp.heading.copyWith(color: Hp.blueText)),
              ),
              SizedBox(width: NxSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Hp.heading.copyWith(
                              fontWeight: hasUnread ? FontWeight.w900 : NxType.emphasis,
                            ),
                          ),
                        ),
                        if (timeStr.isNotEmpty)
                          Text(
                            timeStr,
                            style: NxType.caption.copyWith(
                              color: hasUnread ? Hp.orangeText : Hp.muted,
                              fontWeight: hasUnread ? NxType.strong : FontWeight.w500,
                            ),
                          ),
                      ],
                    ),
                    SizedBox(height: NxSpace.xxs * 0.5),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            chat.lastMessage ?? 'started_a_chat'.tr(context),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Hp.body.copyWith(
                              color: hasUnread ? Hp.ink : Hp.muted,
                              fontWeight: hasUnread ? NxType.emphasis : FontWeight.w500,
                            ),
                          ),
                        ),
                        if (hasUnread)
                          Container(
                            margin: EdgeInsetsDirectional.only(start: NxSpace.xs),
                            constraints: BoxConstraints(minWidth: 6.w),
                            height: 6.w,
                            padding: EdgeInsets.symmetric(horizontal: 1.2.w),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: Hp.orange, borderRadius: NxRadius.pillAll),
                            child: Text(
                              unreadCount > 9 ? '9+' : '$unreadCount',
                              style: NxType.caption.copyWith(fontWeight: FontWeight.w900, color: Hp.ink, height: 1),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'delete'.tr(context),
                onPressed: () => _confirmDeleteChat(context, ref, chat.id, name),
                icon: AppGlyph(PhosphorIconsDuotone.dotsThreeVertical, color: Hp.faint, size: NxIconSize.sm),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteChat(
    BuildContext context,
    WidgetRef ref,
    String chatId,
    String name,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: NxRadius.lgAll),
        title: Text('delete_chat_q'.tr(context), style: Hp.title),
        content: Text('${'delete_chat_desc'.tr(context)} ($name)', style: Hp.body.copyWith(color: Hp.muted)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('cancel'.tr(context), style: Hp.body.copyWith(color: Hp.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('delete'.tr(context),
                style: Hp.body.copyWith(color: Hp.danger, fontWeight: NxType.strong)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final deleted = 'chat_deleted'.tr(context);
    final errPrefix = 'error_prefix'.tr(context);
    try {
      await ref.read(chatRepositoryProvider).deleteChat(chatId);
      messenger.showSnackBar(SnackBar(content: Text(deleted)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$errPrefix$e')));
    }
  }

  void _showNewChatModal(BuildContext context, WidgetRef ref, String coachUid) {
    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _NewChatSheet(coachUid: coachUid),
    );
  }
}

class _NewChatSheet extends ConsumerStatefulWidget {
  final String coachUid;
  const _NewChatSheet({required this.coachUid});

  @override
  ConsumerState<_NewChatSheet> createState() => _NewChatSheetState();
}

class _NewChatSheetState extends ConsumerState<_NewChatSheet> {
  String _q = '';

  String _name(UserModel p) => (p.firstName?.isNotEmpty ?? false)
      ? '${p.firstName} ${p.lastName ?? ""}'.trim()
      : p.email;

  @override
  Widget build(BuildContext context) {
    final playersAsync = ref.watch(coachMembersProvider);

    return Container(
      height: 80.h,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(NxRadius.sheet)),
      ),
      child: Column(
        children: [
          SizedBox(height: NxSpace.sm),
          Container(
            width: 12.w,
            height: 1.2.w,
            decoration: BoxDecoration(color: Hp.line, borderRadius: NxRadius.pillAll),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(NxSpace.gutter, NxSpace.md, NxSpace.gutter, NxSpace.sm),
            child: Row(
              children: [
                Expanded(child: Text('coach_start_new_chat'.tr(context), style: Hp.title)),
                Pressable(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 10.w,
                    height: 10.w,
                    decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
                    child: AppGlyph(PhosphorIconsDuotone.x, size: NxIconSize.sm, color: Hp.ink),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: NxSpace.gutter),
            child: TextField(
              style: Hp.body,
              onChanged: (v) => debounceSetState(this, () => setState(() => _q = v.trim().toLowerCase())),
              decoration: InputDecoration(
                hintText: 'search_player'.tr(context),
                hintStyle: Hp.body.copyWith(color: Hp.muted),
                prefixIcon: AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Hp.muted, size: NxIconSize.sm),
                filled: true,
                fillColor: Hp.fill,
                contentPadding: EdgeInsets.symmetric(vertical: NxSpace.sm),
                border: OutlineInputBorder(borderRadius: NxRadius.mdAll, borderSide: BorderSide.none),
              ),
            ),
          ),
          SizedBox(height: NxSpace.xs),
          Expanded(
            child: playersAsync.when(
              loading: () => const SkeletonListPage(count: 5),
              error: (err, _) => Center(child: Text('${'error_prefix'.tr(context)}$err', style: Hp.caption)),
              data: (players) {
                if (players.isEmpty) {
                  return Center(child: Text('no_players_assigned_yet'.tr(context), style: Hp.caption));
                }
                final shown = _q.isEmpty ? players : players.where((p) => _name(p).toLowerCase().contains(_q)).toList();
                if (shown.isEmpty) {
                  return Center(
                    child: Text('${'no_results_found_for'.tr(context)} "$_q"', style: Hp.caption),
                  );
                }
                return ListView.separated(
                  padding: EdgeInsets.only(bottom: NxSpace.xl),
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: Hp.line, indent: 19.w),
                  itemBuilder: (context, index) {
                    final player = shown[index];
                    final name = _name(player);
                    final initials = name.isNotEmpty ? name[0].toUpperCase() : 'P';
                    return InkWell(
                      onTap: () {
                        Navigator.pop(context); // close the sheet
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => HumanCoachChatScreen(
                              chatId: '${player.uid.trim()}_${widget.coachUid.trim()}',
                              participantName: name,
                              isCoachView: true,
                            ),
                          ),
                        );
                      },
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: NxSpace.gutter, vertical: NxSpace.sm),
                        child: Row(
                          children: [
                            ClipOval(
                              child: SizedBox(
                                width: 11.w,
                                height: 11.w,
                                child: UserAvatar(
                                  size: 11.w,
                                  shape: BoxShape.rectangle,
                                  photoUrl: player.photoUrl,
                                  avatarId: player.avatarId,
                                  initials: initials,
                                ),
                              ),
                            ),
                            SizedBox(width: NxSpace.sm),
                            Expanded(child: Text(name, style: Hp.heading)),
                            AppGlyph(PhosphorIconsDuotone.chatCircle, color: Hp.blueText, size: NxIconSize.sm),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
