import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../core/design/nexus_athletic.dart';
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
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: Ax.orange)));
    }
    final async = ref.watch(mirrorPhotosProvider((uid: owner, coachView: coachView)));
    final photos = async.asData?.value ?? const <MirrorPhoto>[];

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        _Header(
          photos: photos,
          title: coachView ? 'مرآة ${playerName ?? 'اللاعب'}' : 'مرآة التقدّم',
          onSettings: coachView ? null : () => _settings(context, ref, owner, photos),
        ),
        Expanded(
          child: async.isLoading
              ? const Center(child: CircularProgressIndicator(color: Ax.orange))
              : async.hasError
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.all(8.w),
                        child: Text('ما قدرنا نجيب الصور.\n${coachView ? 'يمكن اللاعب وقّف المشاركة.' : ''}',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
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
          decoration: const BoxDecoration(color: Ax.orangeBg, shape: BoxShape.circle),
          child: Icon(Icons.photo_camera_front_rounded, color: Ax.orangeText, size: 32.sp),
        ),
        SizedBox(height: 2.h),
        Text(coachView ? 'ما في صور مشاركة' : 'ابدأ مرآتك',
            style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
        SizedBox(height: 1.h),
        Text(
          coachView
              ? 'اللاعب ما شارك صوره معك لسا.'
              : 'صورة وحدة بالأسبوع، بنفس المكان والإضاءة. مع الوقت بتشوف التغيير حتى لو الميزان ما تحرّك.\n\nصورك خاصة إلك — ما حدا بيشوفها إلا إذا إنت شاركتها مع مدربك.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.5.sp, color: Ax.muted, height: 1.6),
        ),
        if (!coachView) ...[
          SizedBox(height: 3.h),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Ax.orange,
                padding: EdgeInsets.symmetric(vertical: 1.8.h),
              ),
              onPressed: () => _capture(context, const []),
              icon: const Icon(Icons.photo_camera_rounded),
              label: Text('صوّر أول صورة',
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
                color: Ax.orange,
                borderRadius: BorderRadius.circular(4.w),
                boxShadow: Ax.orangeShadow,
              ),
              child: Row(children: [
                Icon(Icons.add_a_photo_rounded, color: Colors.white, size: 22.sp),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text('أضف صورة هالأسبوع',
                      style: TextStyle(color: Colors.white, fontSize: 16.sp, fontWeight: FontWeight.w900)),
                ),
                Icon(Icons.chevron_left_rounded, color: Colors.white, size: 20.sp),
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
                color: Ax.hero,
                borderRadius: BorderRadius.circular(4.w),
                boxShadow: Ax.heroShadow,
              ),
              child: Row(children: [
                _thumb(first, 20.w),
                SizedBox(width: 2.w),
                Icon(Icons.arrow_back_rounded, color: Ax.orange, size: 18.sp),
                SizedBox(width: 2.w),
                _thumb(photos.last, 20.w),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('قارن رحلتك',
                          style: TextStyle(color: Colors.white, fontSize: 16.sp, fontWeight: FontWeight.w900)),
                      Text('من ${mirrorDate(first.takenAt)} لليوم',
                          style: TextStyle(color: Ax.onHeroMuted, fontSize: 13.sp)),
                      SizedBox(height: 0.6.h),
                      Text('خط سحب أو جنب بعض ←',
                          style: TextStyle(color: Ax.orange, fontSize: 13.5.sp, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ]),
            ),
          ),
        for (final e in byWeek.entries) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(1.w, 2.2.h, 1.w, 1.h),
            child: Text('أسبوع ${mirrorDate(e.key)}',
                style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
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
                      [p.pose.ar, if (p.weight != null) '${_f(p.weight!)} كغ'].join(' · '),
                      style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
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
            Text('الخصوصية',
                style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            SizedBox(height: 1.h),
            Text('صورك خاصة إلك. ما حدا بيشوفها — لا إدارة النادي ولا غيرها — إلا مدربك وبس إذا شغّلت المشاركة.',
                style: TextStyle(fontSize: 14.sp, color: Ax.muted, height: 1.5)),
            SizedBox(height: 1.5.h),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeTrackColor: Ax.orange,
              title: Text('شارك صوري مع مدربي',
                  style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800)),
              subtitle: Text(
                (coach?.assignedCoachName ?? '').isNotEmpty
                    ? 'مدربك: ${coach!.assignedCoachName}'
                    : 'ما عندك مدرب معيّن',
                style: TextStyle(fontSize: 13.sp),
              ),
              value: share,
              onChanged: (v) async {
                try {
                  await MirrorApi.setShare(owner, v, photos);
                } catch (e) {
                  if (ctx.mounted) AppSnackbar.auto(ctx, 'ما زبط: $e');
                }
              },
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.delete_forever_rounded, color: Ax.danger),
              title: Text('احذف كل صوري',
                  style: TextStyle(fontSize: 15.sp, color: Ax.danger, fontWeight: FontWeight.w800)),
              subtitle: Text('نهائي — ما بترجع', style: TextStyle(fontSize: 13.sp)),
              onTap: photos.isEmpty
                  ? null
                  : () async {
                      final ok = await showDialog<bool>(
                        context: ctx,
                        builder: (d) => AlertDialog(
                          title: const Text('تحذف كل الصور؟'),
                          content: Text('${photos.length} صورة رح تنحذف نهائياً. القياسات بسجلّك بتضل.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('لا')),
                            TextButton(
                              onPressed: () => Navigator.pop(d, true),
                              child: const Text('احذف', style: TextStyle(color: Ax.danger)),
                            ),
                          ],
                        ),
                      );
                      if (ok != true) return;
                      await MirrorApi.deleteAll(owner, photos);
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                        AppSnackbar.auto(ctx, 'انحذفت كل الصور');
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
        color: Ax.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(6.w)),
        boxShadow: Ax.heroShadow,
      ),
      child: Row(children: [
        IconButton(
          // arrow_back mirrors itself in Arabic (points right = back).
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: TextStyle(color: Colors.white, fontSize: 20.sp, fontWeight: FontWeight.w900)),
            Text(
              photos.isEmpty ? 'صورة بالأسبوع بتحكي القصة' : '${photos.length} صورة · $weeks أسبوع',
              style: TextStyle(color: Ax.onHeroMuted, fontSize: 13.5.sp),
            ),
          ]),
        ),
        if (onSettings != null)
          IconButton(
            icon: const Icon(Icons.lock_person_rounded, color: Colors.white),
            tooltip: 'الخصوصية',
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
      if (photo.weight != null) 'الوزن ${f(photo.weight!)} كغ',
      if (photo.waist != null) 'الخصر ${f(photo.waist!)} سم',
      if (photo.chest != null) 'الصدر ${f(photo.chest!)} سم',
      if (photo.arm != null) 'الذراع ${f(photo.arm!)} سم',
      if (photo.hips != null) 'الورك ${f(photo.hips!)} سم',
    ];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${mirrorDate(photo.takenAt)} · ${photo.pose.ar}',
            style: TextStyle(fontSize: 15.sp, color: Colors.white)),
        actions: [
          if (all.length > 1)
            IconButton(
              tooltip: 'قارن',
              icon: const Icon(Icons.compare_rounded),
              onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(
                builder: (_) => MirrorCompareScreen(uid: owner, photos: all, after: photo),
              )),
            ),
          if (canDelete)
            IconButton(
              tooltip: 'احذف',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: const Text('تحذف الصورة؟'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('لا')),
                      TextButton(
                        onPressed: () => Navigator.pop(d, true),
                        child: const Text('احذف', style: TextStyle(color: Ax.danger)),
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
                      style: TextStyle(color: Colors.white, fontSize: 14.5.sp, fontWeight: FontWeight.w700)),
                if (photo.note.isNotEmpty) ...[
                  SizedBox(height: 0.6.h),
                  Text('«${photo.note}»',
                      style: TextStyle(color: Colors.white70, fontSize: 14.sp)),
                ],
              ]),
            ),
          ),
      ]),
    );
  }
}
