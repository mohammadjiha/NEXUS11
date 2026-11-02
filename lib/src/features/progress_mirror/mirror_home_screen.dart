import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import '../../core/widgets/app_snackbar.dart';
import '../auth/data/auth_repository.dart';
import 'mirror_camera_screen.dart';
import 'mirror_compare_screen.dart';
import 'mirror_data.dart';
import 'mirror_save_screen.dart';

/// مرآة التقدّم. With no [uid] it is the signed-in player's own mirror;
/// with a [uid] and [coachView] it is a coach's read-only view of what that
/// player chose to share.
class MirrorHomeScreen extends ConsumerWidget {
  const MirrorHomeScreen({super.key, this.uid, this.coachView = false, this.playerName});
  final String? uid;
  final bool coachView;
  final String? playerName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final owner = uid ?? me?.uid;
    if (owner == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: Hp.orange)));
    }
    final async = ref.watch(mirrorPhotosProvider((uid: owner, coachView: coachView)));
    final photos = async.asData?.value ?? const <MirrorPhoto>[];

    return Scaffold(
      backgroundColor: Hp.ground,
      body: Column(children: [
        _Header(
          photos: photos,
          title: coachView
              ? L.t('${playerName ?? 'Player'}\'s mirror', 'مرآة ${playerName ?? 'اللاعب'}')
              : L.t('Progress mirror', 'مرآة التقدّم'),
          onSettings: coachView ? null : () => _settings(context, ref, owner, photos),
        ),
        Expanded(
          child: async.isLoading
              ? const Center(child: CircularProgressIndicator(color: Hp.orange))
              : async.hasError
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.all(8.w),
                        child: Text(L.t('Could not load the photos.${coachView ? '\nThe player may have stopped sharing.' : ''}', 'ما قدرنا نجيب الصور.${coachView ? '\nيمكن اللاعب وقّف المشاركة.' : ''}'),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 14.sp, color: Hp.muted)),
                      ),
                    )
                  : photos.isEmpty
                      ? _empty(context, ref)
                      : _body(context, ref, owner, photos),
        ),
      ]),
    );
  }

  Future<void> _capture(BuildContext context, List<MirrorPhoto> photos) async {
    final last = <MirrorPose, MirrorPhoto>{};
    for (final p in photos) {
      last[p.pose] = p; // oldest → newest, so the newest wins
    }
    final shot = await Navigator.of(context).push<MirrorShot>(MaterialPageRoute(
      builder: (_) => MirrorCameraScreen(
        initialPose: photos.isEmpty ? MirrorPose.front : photos.last.pose,
        lastByPose: last,
      ),
    ));
    if (shot == null || !context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MirrorSaveScreen(shot: shot),
    ));
  }

  Widget _empty(BuildContext context, WidgetRef ref) => Center(
    child: SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: 9.w),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 22.w,
          height: 22.w,
          decoration: const BoxDecoration(color: Hp.orangeBg, shape: BoxShape.circle),
          child: AppGlyph(PhosphorIconsDuotone.camera, color: Hp.orangeText, size: 32.sp),
        ),
        SizedBox(height: 2.h),
        Text(coachView ? L.t('No shared photos', 'ما في صور مشاركة') : L.t('Start your mirror', 'ابدأ مرآتك'),
            style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
        SizedBox(height: 1.h),
        Text(
          coachView
              ? L.t('This player has not shared photos with you yet.', 'اللاعب ما شارك صوره معك لسا.')
              : L.t('One photo a week, same spot and light. Over time you will see the change even when the scale does not move.\n\nYour photos are private — nobody sees them unless you share them with your coach.', 'صورة وحدة بالأسبوع، بنفس المكان والإضاءة. مع الوقت بتشوف التغيير حتى لو الميزان ما تحرّك.\n\nصورك خاصة إلك — ما حدا بيشوفها إلا إذا إنت شاركتها مع مدربك.'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.sp, color: Hp.muted, height: 1.6),
        ),
        if (!coachView) ...[
          SizedBox(height: 3.h),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Hp.orange,
                padding: EdgeInsets.symmetric(vertical: 1.8.h),
              ),
              onPressed: () => _capture(context, const []),
              icon: const AppGlyph(PhosphorIconsDuotone.camera),
              label: Text(L.t('Take your first photo', 'صوّر أول صورة'),
                  style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900)),
            ),
          ),
        ],
      ]),
    ),
  );

  Widget _body(BuildContext context, WidgetRef ref, String owner, List<MirrorPhoto> photos) {
    // Newest week first.
    final byWeek = <DateTime, List<MirrorPhoto>>{};
    for (final p in photos.reversed) {
      final d = DateTime(p.takenAt.year, p.takenAt.month, p.takenAt.day)
          .subtract(Duration(days: p.takenAt.weekday % 7));
      byWeek.putIfAbsent(d, () => []).add(p);
    }
    final first = photos.first;
    return ListView(
      padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 12.h),
      children: [
        if (!coachView) ...[
          GestureDetector(
            onTap: () => _capture(context, photos),
            child: Container(
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: Hp.orange,
                borderRadius: BorderRadius.circular(4.w),
                boxShadow: Hp.orangeShadow,
              ),
              child: Row(children: [
                AppGlyph(PhosphorIconsDuotone.camera, color: Colors.white, size: 22.sp),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text(L.t('Add this week\'s photo', 'أضف صورة هالأسبوع'),
                      style: TextStyle(color: Colors.white, fontSize: 16.sp, fontWeight: FontWeight.w900)),
                ),
                AppGlyph(L.isAr ? PhosphorIconsDuotone.caretLeft : PhosphorIconsDuotone.caretRight,
                    color: Colors.white, size: 20.sp),
              ]),
            ),
          ),
          SizedBox(height: 1.6.h),
        ],
        if (photos.length >= 2)
          GestureDetector(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => MirrorCompareScreen(uid: owner, photos: photos),
            )),
            child: Container(
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: Hp.hero,
                borderRadius: BorderRadius.circular(4.w),
                boxShadow: Hp.heroShadow,
              ),
              child: Row(children: [
                _thumb(first, 20.w),
                SizedBox(width: 2.w),
                AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true, color: Hp.onHeroAccent, size: 18.sp),
                SizedBox(width: 2.w),
                _thumb(photos.last, 20.w),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(L.t('Compare your journey', 'قارن رحلتك'),
                          style: TextStyle(color: Colors.white, fontSize: 16.sp, fontWeight: FontWeight.w900)),
                      Text(L.t('From ${mirrorDate(first.takenAt)} to today', 'من ${mirrorDate(first.takenAt)} لليوم'),
                          style: TextStyle(color: Hp.onHeroMuted, fontSize: 12.5.sp)),
                      SizedBox(height: 0.6.h),
                      Text(L.t('Slider or side by side →', 'خط سحب أو جنب بعض ←'),
                          style: TextStyle(color: Hp.onHeroAccent, fontSize: 14.sp, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ]),
            ),
          ),
        for (final e in byWeek.entries) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(1.w, 2.2.h, 1.w, 1.h),
            child: Text(L.t('Week of ${mirrorDate(e.key)}', 'أسبوع ${mirrorDate(e.key)}'),
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
          ),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 2.w,
            crossAxisSpacing: 2.w,
            childAspectRatio: 3 / 4.6,
            children: [
              for (final p in e.value)
                GestureDetector(
                  onTap: () => _open(context, owner, photos, p),
                  child: Column(children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3.w),
                        child: SizedBox.expand(child: MirrorImage(p)),
                      ),
                    ),
                    SizedBox(height: 0.4.h),
                    Text(
                      [p.pose.label, if (p.weight != null) L.t('${_f(p.weight!)} kg', '${_f(p.weight!)} كغ')].join(' · '),
                      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                    ),
                  ]),
                ),
            ],
          ),
        ],
      ],
    );
  }

  static String _f(double v) => v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

  Widget _thumb(MirrorPhoto p, double w) => ClipRRect(
    borderRadius: BorderRadius.circular(2.5.w),
    child: SizedBox(width: w, height: w * 4 / 3, child: MirrorImage(p)),
  );

  void _open(BuildContext context, String owner, List<MirrorPhoto> all, MirrorPhoto p) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _PhotoScreen(owner: owner, all: all, photo: p, canDelete: !coachView),
    ));
  }

  Future<void> _settings(
      BuildContext context, WidgetRef ref, String owner, List<MirrorPhoto> photos) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.white,
      builder: (ctx) => Consumer(builder: (ctx, ref, _) {
        final share = ref.watch(mirrorShareProvider).asData?.value ?? false;
        final coach = ref.watch(currentUserModelProvider).asData?.value;
        return Padding(
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 3.h),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L.t('Privacy', 'الخصوصية'),
                style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
            SizedBox(height: 1.h),
            Text(L.t('Your photos are private. Nobody sees them — not the gym, not anyone — except your coach, and only if you turn sharing on.', 'صورك خاصة إلك. ما حدا بيشوفها — لا إدارة النادي ولا غيرها — إلا مدربك وبس إذا شغّلت المشاركة.'),
                style: TextStyle(fontSize: 14.sp, color: Hp.muted, height: 1.5)),
            SizedBox(height: 1.5.h),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeTrackColor: Hp.orange,
              title: Text(L.t('Share my photos with my coach', 'شارك صوري مع مدربي'),
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800)),
              subtitle: Text(
                (coach?.assignedCoachName ?? '').isNotEmpty
                    ? L.t('Your coach: ${coach!.assignedCoachName}', 'مدربك: ${coach.assignedCoachName}')
                    : L.t('You have no assigned coach', 'ما عندك مدرب معيّن'),
                style: TextStyle(fontSize: 12.5.sp),
              ),
              value: share,
              onChanged: (v) async {
                try {
                  await MirrorApi.setShare(owner, v, photos);
                } catch (e) {
                  if (ctx.mounted) AppSnackbar.auto(ctx, L.t('Failed: $e', 'ما زبط: $e'));
                }
              },
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const AppGlyph(PhosphorIconsDuotone.trash, color: Hp.danger),
              title: Text(L.t('Delete all my photos', 'احذف كل صوري'),
                  style: TextStyle(fontSize: 14.sp, color: Hp.danger, fontWeight: FontWeight.w800)),
              subtitle: Text(L.t('Permanent — cannot be undone', 'نهائي — ما بترجع'), style: TextStyle(fontSize: 12.5.sp)),
              onTap: photos.isEmpty
                  ? null
                  : () async {
                      final ok = await showDialog<bool>(
                        context: ctx,
                        builder: (d) => AlertDialog(
                          title: Text(L.t('Delete all photos?', 'تحذف كل الصور؟')),
                          content: Text(L.t('${photos.length} photos will be deleted for good. Your measurements stay in your log.', '${photos.length} صورة رح تنحذف نهائياً. القياسات بسجلّك بتضل.')),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(L.t('No', 'لا'))),
                            TextButton(
                              onPressed: () => Navigator.pop(d, true),
                              child: Text(L.t('Delete', 'احذف'), style: const TextStyle(color: Hp.danger)),
                            ),
                          ],
                        ),
                      );
                      if (ok != true) return;
                      await MirrorApi.deleteAll(owner, photos);
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                        AppSnackbar.auto(ctx, L.t('All photos deleted', 'انحذفت كل الصور'));
                      }
                    },
            ),
          ]),
        );
      }),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.photos, required this.title, this.onSettings});
  final List<MirrorPhoto> photos;
  final String title;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final weeks = photos.isEmpty
        ? 0
        : (photos.last.takenAt.difference(photos.first.takenAt).inDays ~/ 7) + 1;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(3.w, top + 1.h, 4.w, 2.h),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(6.w)),
        boxShadow: Hp.heroShadow,
      ),
      child: Row(children: [
        IconButton(
          // arrow_back mirrors itself in Arabic (points right = back).
          icon: const AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true, color: Colors.white),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: TextStyle(color: Colors.white, fontSize: 19.sp, fontWeight: FontWeight.w900)),
            Text(
              photos.isEmpty ? L.t('A photo a week tells the story', 'صورة بالأسبوع بتحكي القصة') : L.t('${photos.length} photos · $weeks weeks', '${photos.length} صورة · $weeks أسبوع'),
              style: TextStyle(color: Hp.onHeroMuted, fontSize: 14.sp),
            ),
          ]),
        ),
        if (onSettings != null)
          IconButton(
            icon: const AppGlyph(PhosphorIconsDuotone.lockKey, color: Colors.white),
            tooltip: L.t('Privacy', 'الخصوصية'),
            onPressed: onSettings,
          ),
      ]),
    );
  }
}

/// One photo, full screen, with its numbers and note.
class _PhotoScreen extends StatelessWidget {
  const _PhotoScreen({
    required this.owner,
    required this.all,
    required this.photo,
    required this.canDelete,
  });
  final String owner;
  final List<MirrorPhoto> all;
  final MirrorPhoto photo;
  final bool canDelete;

  @override
  Widget build(BuildContext context) {
    String f(double v) => v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);
    final bits = [
      if (photo.weight != null) L.t('Weight ${f(photo.weight!)} kg', 'الوزن ${f(photo.weight!)} كغ'),
      if (photo.waist != null) L.t('Waist ${f(photo.waist!)} cm', 'الخصر ${f(photo.waist!)} سم'),
      if (photo.chest != null) L.t('Chest ${f(photo.chest!)} cm', 'الصدر ${f(photo.chest!)} سم'),
      if (photo.arm != null) L.t('Arm ${f(photo.arm!)} cm', 'الذراع ${f(photo.arm!)} سم'),
      if (photo.hips != null) L.t('Hips ${f(photo.hips!)} cm', 'الورك ${f(photo.hips!)} سم'),
    ];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${mirrorDate(photo.takenAt)} · ${photo.pose.label}',
            style: TextStyle(fontSize: 14.sp, color: Colors.white)),
        actions: [
          if (all.length > 1)
            IconButton(
              tooltip: L.t('Compare', 'قارن'),
              icon: const AppGlyph(PhosphorIconsDuotone.columns),
              onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(
                builder: (_) => MirrorCompareScreen(uid: owner, photos: all, after: photo),
              )),
            ),
          if (canDelete)
            IconButton(
              tooltip: L.t('Delete', 'احذف'),
              icon: const AppGlyph(PhosphorIconsDuotone.trash),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: Text(L.t('Delete this photo?', 'تحذف الصورة؟')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(d, false), child: Text(L.t('No', 'لا'))),
                      TextButton(
                        onPressed: () => Navigator.pop(d, true),
                        child: Text(L.t('Delete', 'احذف'), style: const TextStyle(color: Hp.danger)),
                      ),
                    ],
                  ),
                );
                if (ok != true) return;
                await MirrorApi.delete(owner, photo);
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: InteractiveViewer(
            child: Center(child: MirrorImage(photo, fit: BoxFit.contain)),
          ),
        ),
        if (bits.isNotEmpty || photo.note.isNotEmpty)
          SafeArea(
            top: false,
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.all(4.w),
              color: Colors.black,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (bits.isNotEmpty)
                  Text(bits.join(' · '),
                      style: TextStyle(color: Colors.white, fontSize: 14.sp, fontWeight: FontWeight.w700)),
                if (photo.note.isNotEmpty) ...[
                  SizedBox(height: 0.6.h),
                  Text('“${photo.note}”',
                      style: TextStyle(color: Colors.white70, fontSize: 14.sp)),
                ],
              ]),
            ),
          ),
      ]),
    );
  }
}
