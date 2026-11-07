import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/utils/image_decode.dart';
import '../shell/sa_actions.dart';
import '../shell/sa_ui.dart';
import '../shell/sa_user_screen.dart';
import 'sa_data_views.dart';

/// The community across every gym (or one, with [gymId]): posts and their
/// comments, challenges, and Spot requests — to read, remove, pin, and to
/// stop someone from posting.
class SaCommunityScreen extends StatefulWidget {
  const SaCommunityScreen({super.key, this.gymId, this.gymName});
  final String? gymId;
  final String? gymName;

  @override
  State<SaCommunityScreen> createState() => _SaCommunityScreenState();
}

class _SaCommunityScreenState extends State<SaCommunityScreen> {
  String _tab = 'posts';
  String _q = '';

  bool get _scoped => (widget.gymId ?? '').isNotEmpty;

  Query<Map<String, dynamic>> _col(String c) {
    Query<Map<String, dynamic>> q = FirebaseFirestore.instance.collection(c);
    if (_scoped) q = q.where('gymId', isEqualTo: widget.gymId);
    return q;
  }

  late final _posts = _col('communityPosts');
  late final _challenges = _col('challenges');
  late final _spots = _col('spotRequests');

  @override
  Widget build(BuildContext context) {
    final chips = SaChips(
      value: _tab,
      onChanged: (v) => setState(() => _tab = v),
      options: {
        'posts': L.t('Posts', 'المنشورات'),
        'challenges': L.t('Challenges', 'التحديات'),
        'spot': L.t('Spot requests', 'طلبات Spot'),
      },
    );
    bool match(Map<String, dynamic> d) {
      final q = _q.trim().toLowerCase();
      if (q.isEmpty) return true;
      return '${d['userName'] ?? ''} ${d['content'] ?? ''} ${d['title'] ?? ''} ${d['requesterName'] ?? ''} ${d['exercise'] ?? ''} ${d['gymName'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }

    return SaPage(
      title: _scoped ? L.t("${widget.gymName ?? ''} community", 'مجتمع ${widget.gymName ?? ''}') : L.t('Community', 'المجتمع'),
      subtitle: _scoped ? null : L.t('All clubs', 'كل الأندية'),
      heroChild: SaSearchField(
        hint: L.t('Search by name or text', 'ابحث بالاسم أو النص'),
        onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
      ),
      actions: [
        if (_tab == 'challenges')
          IconButton(
            tooltip: L.t('New challenge', 'تحدي جديد'),
            icon: const Icon(Icons.add_rounded, color: Colors.white),
            onPressed: () => _newChallenge(context),
          ),
      ],
      body: switch (_tab) {
        'challenges' => SaLiveList(
            key: const ValueKey('challenges'),
            query: _challenges,
            filter: match,
            header: chips,
            tile: (context, doc) => _challengeTile(context, doc),
          ),
        'spot' => SaLiveList(
            key: const ValueKey('spot'),
            query: _spots,
            filter: match,
            header: chips,
            tile: (context, doc) {
              final d = doc.data() ?? const {};
              return SaTile(
                icon: Icons.handshake_rounded,
                title:
                    '${d['requesterName'] ?? ''} · ${d['exercise'] ?? ''} ${d['weight'] ?? ''}',
                subtitle: [
                  '${d['status'] ?? ''}',
                  if (d['acceptedByName'] != null) L.t("Accepted by ${d['acceptedByName']}", 'قبله ${d['acceptedByName']}'),
                  if (d['rating'] != null) '⭐ ${d['rating']}',
                  saWhen(saDocTime(d)),
                ].join(' · '),
                onTap: () => saPush(context,
                    SaDocScreen(title: L.t('Spot request', 'طلب Spot'), ref: doc.reference, allowDelete: true)),
              );
            },
          ),
        _ => SaLiveList(
            key: const ValueKey('posts'),
            query: _posts,
            filter: match,
            header: chips,
            tile: (context, doc) => _postTile(context, doc),
          ),
      },
    );
  }

  Widget _postTile(
      BuildContext context, DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    final text = '${d['content'] ?? ''}'.trim().isNotEmpty
        ? '${d['content']}'
        : '${d['workoutTitle'] ?? d['prTitle'] ?? ''}';
    return SaTile(
      icon: d['isPinned'] == true ? Icons.push_pin_rounded : Icons.article_rounded,
      color: d['isPrivate'] == true ? Ax.muted : Ax.blueText,
      title: '${d['userName'] ?? ''}${_scoped ? '' : ' · ${d['gymName'] ?? d['gymId'] ?? ''}'}',
      subtitle: [
        text,
        '❤ ${d['likesCount'] ?? 0} · 💬 ${d['commentsCount'] ?? 0}',
        if (d['isPrivate'] == true) L.t('Hidden', 'مخفي'),
        if ((d['imageUrl'] ?? '').toString().isNotEmpty) '🖼',
        saAgo(saDocTime(d)),
      ].join(' · '),
      onTap: () => saPush(context, _SaPostScreen(ref: doc.reference)),
    );
  }

  Widget _challengeTile(
      BuildContext context, DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    final active = (d['status'] ?? 'active') == 'active';
    return SaTile(
      icon: Icons.emoji_events_rounded,
      color: active ? Ax.orangeText : Ax.muted,
      title: '${d['title'] ?? ''}',
      subtitle: [
        if (!_scoped) '${d['gymId'] ?? ''}',
        L.t("${d['participantsCount'] ?? 0} participants", '${d['participantsCount'] ?? 0} مشارك'),
        '${saDay(saDate(d['startDate']))} → ${saDay(saDate(d['endDate']))}',
        active ? L.t('Running', 'شغّال') : '${d['status']}',
        '${d['createdByName'] ?? ''}',
      ].join(' · '),
      onTap: () => saPush(
        context,
        SaDocScreen(
          title: '${d['title'] ?? 'تحدي'}',
          ref: doc.reference,
          allowDelete: true,
          actions: [
            if (active)
              (L.t('End the challenge', 'إنهاء التحدي'), Icons.flag_rounded, (ctx) async {
                await saRun(ctx, () async {
                  await doc.reference.update({'status': 'ended'});
                  unawaited(SaAudit.log(
                      action: 'challenge.update',
                      targetType: 'challenge',
                      targetId: doc.id,
                      targetLabel: '${d['title'] ?? ''}',
                      gymId: '${d['gymId'] ?? ''}',
                      details: {'status': 'ended'}));
                });
              })
            else
              (L.t('Restart it', 'إعادة تشغيله'), Icons.play_arrow_rounded, (ctx) async {
                await saRun(ctx, () => doc.reference.update({'status': 'active'}));
              }),
          ],
        ),
      ),
    );
  }

  Future<void> _newChallenge(BuildContext context) async {
    var gymId = widget.gymId ?? '';
    if (gymId.isEmpty) {
      final v = await saAskText(context, L.t('Club ID (gymId)', 'معرّف النادي (gymId)'));
      if (v == null || v.isEmpty || !context.mounted) return;
      gymId = v;
    }
    final title = await saAskText(context, L.t('Challenge title', 'عنوان التحدي'));
    if (title == null || title.isEmpty || !context.mounted) return;
    final desc = await saAskText(context, L.t('Description', 'الوصف'), maxLines: 3);
    if (desc == null || !context.mounted) return;
    final days = await saAskText(context, L.t('Length in days', 'مدته بالأيام'), initial: '7',
        keyboard: TextInputType.number);
    if (days == null || !context.mounted) return;
    final n = int.tryParse(days) ?? 7;
    final now = DateTime.now();
    await saRun(context, () async {
      final ref = await FirebaseFirestore.instance.collection('challenges').add({
        'gymId': gymId,
        'title': title,
        'description': desc,
        'createdAt': Timestamp.fromDate(now),
        'startDate': Timestamp.fromDate(now),
        'endDate': Timestamp.fromDate(now.add(Duration(days: n))),
        'status': 'active',
        'participantsCount': 0,
        'createdByUid': 'nexus',
        'createdByName': 'NEXUS',
        'createdByRole': 'super_admin',
      });
      unawaited(SaAudit.log(
          action: 'challenge.update',
          targetType: 'challenge',
          targetId: ref.id,
          targetLabel: title,
          gymId: gymId,
          details: {'created': true}));
    }, ok: L.t('Challenge created ✅', 'انعمل التحدي ✅'));
  }
}

class _SaPostScreen extends StatelessWidget {
  const _SaPostScreen({required this.ref});
  final DocumentReference<Map<String, dynamic>> ref;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: ref.snapshots(),
      builder: (context, snap) {
        final d = snap.data?.data();
        if (snap.hasData && d == null) {
          return SaPage(title: L.t('Post', 'منشور'), body: Center(child: Text(L.t('Deleted', 'انحذف'))));
        }
        if (d == null) {
          return SaPage(
              title: L.t('Post', 'منشور'),
              body: const Center(child: CircularProgressIndicator(color: Ax.orange)));
        }
        final author = '${d['userId'] ?? ''}';
        final label = '${d['userName'] ?? ''}: ${'${d['content'] ?? ''}'.characters.take(60)}';
        return SaPage(
          title: '${d['userName'] ?? 'منشور'}',
          subtitle: '${d['gymName'] ?? d['gymId'] ?? ''} · ${saWhen(saDocTime(d))}',
          body: ListView(
            padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 6.h),
            children: [
              Container(
                padding: EdgeInsets.all(4.w),
                decoration: Ax.card,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if ('${d['content'] ?? ''}'.trim().isNotEmpty)
                      Text('${d['content']}',
                          style: TextStyle(fontSize: 15.sp, color: Ax.ink)),
                    if ((d['imageUrl'] ?? '').toString().isNotEmpty) ...[
                      SizedBox(height: 1.h),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3.w),
                        child: Image(image: netImage('${d['imageUrl']}'),
                            errorBuilder: (_, _, _) => Text(L.t("The image didn't open", 'الصورة ما فتحت'))),
                      ),
                    ],
                    SizedBox(height: 1.h),
                    Text('❤ ${d['likesCount'] ?? 0} · 💬 ${d['commentsCount'] ?? 0}',
                        style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
                  ],
                ),
              ),
              SaSectionTitle(L.t('Controls', 'تحكم')),
              SaCard(children: [
                SaTile(
                  icon: Icons.person_rounded,
                  title: L.t('Post author', 'صاحب المنشور'),
                  subtitle: '${d['userName'] ?? ''}',
                  onTap: author.isEmpty
                      ? null
                      : () => saPush(context, SaUserScreen(uid: author)),
                ),
                SaTile(
                  icon: Icons.push_pin_rounded,
                  title: d['isPinned'] == true ? L.t('Unpin', 'فك التثبيت') : L.t('Pin to top', 'تثبيت فوق'),
                  onTap: () => saRun(context,
                      () => ref.update({'isPinned': d['isPinned'] != true})),
                ),
                SaTile(
                  icon: Icons.visibility_off_rounded,
                  title: d['isPrivate'] == true ? L.t('Show it to the club', 'إظهاره للنادي') : L.t('Hide it from the club', 'إخفاؤه عن النادي'),
                  subtitle: L.t('Stays visible to its author only', 'بيضل ظاهر لصاحبه بس'),
                  onTap: () => saRun(context,
                      () => ref.update({'isPrivate': d['isPrivate'] != true})),
                ),
                if (author.isNotEmpty)
                  SaTile(
                    icon: Icons.block_rounded,
                    color: Ax.danger,
                    title: L.t('Ban the author from posting', 'امنع صاحبه من النشر'),
                    subtitle: L.t("They can't post or comment after this (lift it from their page)", 'ما بيقدر ينشر ولا يعلّق بعدها (بتفكّه من صفحته)'),
                    onTap: () async {
                      if (!await saConfirm(context, L.t('Ban from the community?', 'منع من المجتمع؟'),
                          L.t("${d['userName'] ?? ''} won't be able to post or comment.", '${d['userName'] ?? ''} ما رح يقدر ينشر أو يعلّق.'),
                          yes: L.t('Ban', 'امنعه'), danger: true)) {
                        return;
                      }
                      if (!context.mounted) return;
                      await saRun(context,
                          () => SaActions.setFlag(author, 'communityBanned', true));
                    },
                  ),
                SaTile(
                  icon: Icons.delete_forever_rounded,
                  color: Ax.danger,
                  title: L.t('Delete the post', 'احذف المنشور'),
                  onTap: () async {
                    if (!await saConfirm(context, L.t('Delete the post?', 'حذف المنشور؟'), L.t('For good.', 'نهائياً.'),
                        yes: L.t('Delete', 'احذف'), danger: true)) {
                      return;
                    }
                    if (!context.mounted) return;
                    final ok = await saRun(context, () async {
                      await ref.delete();
                      unawaited(SaAudit.log(
                          action: 'post.delete',
                          targetType: 'post',
                          targetId: ref.id,
                          targetLabel: label,
                          gymId: '${d['gymId'] ?? ''}'));
                    }, ok: L.t('Deleted ✅', 'انحذف ✅'));
                    if (ok && context.mounted) Navigator.of(context).maybePop();
                  },
                ),
              ]),
              SaSectionTitle(L.t('Comments', 'التعليقات')),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: ref.collection('comments').limit(300).snapshots(),
                builder: (context, cs) {
                  final docs = cs.data?.docs ?? const [];
                  if (docs.isEmpty) {
                    return Text(L.t('No comments', 'ما في تعليقات'),
                        style: TextStyle(fontSize: 14.sp, color: Ax.muted));
                  }
                  final sorted = [...docs]..sort((a, b) =>
                      (saDocTime(a.data()) ?? DateTime(0))
                          .compareTo(saDocTime(b.data()) ?? DateTime(0)));
                  return SaCard(children: [
                    for (final c in sorted)
                      SaTile(
                        icon: Icons.chat_bubble_outline_rounded,
                        title: '${c.data()['userName'] ?? ''}',
                        subtitle:
                            '${c.data()['content'] ?? ''} · ${saAgo(saDocTime(c.data()))}',
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded,
                              color: Ax.danger),
                          onPressed: () async {
                            if (!await saConfirm(context, L.t('Delete the comment?', 'حذف التعليق؟'),
                                '${c.data()['content'] ?? ''}',
                                yes: L.t('Delete', 'احذف'), danger: true)) {
                              return;
                            }
                            if (!context.mounted) return;
                            await saRun(context, () async {
                              await c.reference.delete();
                              await ref.update(
                                  {'commentsCount': FieldValue.increment(-1)});
                              unawaited(SaAudit.log(
                                  action: 'comment.delete',
                                  targetType: 'comment',
                                  targetId: c.reference.path,
                                  targetLabel:
                                      '${c.data()['userName'] ?? ''}: ${c.data()['content'] ?? ''}',
                                  gymId: '${d['gymId'] ?? ''}'));
                            });
                          },
                        ),
                      ),
                  ]);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
