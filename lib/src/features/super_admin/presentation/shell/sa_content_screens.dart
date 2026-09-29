import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../gym/models/exercise_search.dart';
import '../../data/super_admin_service.dart';
import 'sa_ui.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Content the whole platform shares: workout templates and the exercise
// library. Same collections and the same field shapes the web panel writes —
// coachWorkoutTemplates (createdByRole / visibleToGyms / coachId sentinel) and
// exercises (Name / NameAr / VideoLink / Aliases).
// ─────────────────────────────────────────────────────────────────────────────

/// The coachId the web panel stamps on staff templates: a uid nobody has, so
/// the rule `coachId == request.auth.uid` refuses every coach's write.
const _kSuperCoachId = '__super_admin__';

const _slotAr = {
  'SAT': 'السبت',
  'SUN': 'الأحد',
  'MON': 'الإثنين',
  'TUE': 'الثلاثاء',
  'WED': 'الأربعاء',
  'THU': 'الخميس',
  'FRI': 'الجمعة',
};
const _slotOrder = ['SAT', 'SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI'];

final _saTemplatesProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      return FirebaseFirestore.instance
          .collection('coachWorkoutTemplates')
          .limit(500)
          .snapshots()
          .map((s) => s.docs.map((d) => {...d.data(), 'id': d.id}).toList());
    });

class SaTemplatesScreen extends ConsumerStatefulWidget {
  const SaTemplatesScreen({super.key});

  @override
  ConsumerState<SaTemplatesScreen> createState() => _SaTemplatesScreenState();
}

class _SaTemplatesScreenState extends ConsumerState<SaTemplatesScreen> {
  bool _staff = true;

  CollectionReference<Map<String, dynamic>> get _col =>
      FirebaseFirestore.instance.collection('coachWorkoutTemplates');

  Future<void> _run(Future<void> Function() f, {String ok = 'تم ✅'}) async {
    try {
      await f();
      if (mounted) AppSnackbar.auto(context, ok);
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, 'ما زبط: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_saTemplatesProvider);
    final all = async.asData?.value ?? const <Map<String, dynamic>>[];
    final staff = all.where((t) => t['createdByRole'] == 'super_admin').toList();
    final coaches = all.where((t) => t['createdByRole'] != 'super_admin').toList();
    final list = (_staff ? staff : coaches)
      ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));

    final users = ref.watch(saAllUsersProvider).asData?.value ?? const [];
    final nameOf = {for (final u in users) u['uid'] as String: saUserName(u)};
    final gyms = ref.watch(allGymsStreamProvider).asData?.value ?? const [];
    final gymName = {for (final g in gyms) g['id'] as String: g['name'] as String? ?? ''};

    return Scaffold(
      backgroundColor: Ax.ground,
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: SaHero(
            title: 'قوالب التمارين',
            subtitle: '${staff.length} من الإدارة · ${coaches.length} من المدربين',
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            child: Row(children: [
              _seg('من الإدارة', _staff, () => setState(() => _staff = true)),
              SizedBox(width: 2.w),
              _seg('من المدربين', !_staff, () => setState(() => _staff = false)),
            ]),
          ),
        ),
        if (async.isLoading)
          const SliverFillRemaining(
              child: Center(child: CircularProgressIndicator(color: Ax.orange)))
        else if (list.isEmpty)
          SliverFillRemaining(
            child: Center(
              child: Text(_staff
                  ? 'ما في قوالب إدارة لسا.\nمن تبويب المدربين بتقدر تنشر قالب مدرب لكل الأندية.'
                  : 'ما في قوالب مدربين',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Ax.muted, fontSize: 13.sp)),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 6.h),
            sliver: SliverList.builder(
              itemCount: list.length,
              itemBuilder: (_, i) => _card(list[i], nameOf, gymName, gyms),
            ),
          ),
      ]),
    );
  }

  Widget _seg(String t, bool on, VoidCallback tap) => Expanded(
    child: GestureDetector(
      onTap: tap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.h),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? Ax.orange : Ax.heroRaised,
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: Text(t,
            style: TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5.sp)),
      ),
    ),
  );

  String _visibility(Map<String, dynamic> t, Map<String, String> gymName) {
    final v = ((t['visibleToGyms'] as List?) ?? const []).map((e) => '$e').toList();
    if (v.contains('*')) return 'لكل الأندية';
    if (v.isEmpty) return 'خاص بالمدرب';
    return v.map((g) => gymName[g] ?? g).join('، ');
  }

  Widget _card(Map<String, dynamic> t, Map<String, String> nameOf,
      Map<String, String> gymName, List<Map<String, dynamic>> gyms) {
    final days = (t['days'] is Map) ? Map<String, dynamic>.from(t['days'] as Map) : <String, dynamic>{};
    final slots = _slotOrder.where(days.containsKey).toList();
    final isStaff = t['createdByRole'] == 'super_admin';
    final coach = nameOf[t['coachId']] ?? '';
    return Padding(
      padding: EdgeInsets.only(bottom: 1.2.h),
      child: Container(
        decoration: Ax.card,
        padding: EdgeInsets.all(3.5.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text('${t['name'] ?? '—'}',
                    style: TextStyle(
                        fontSize: 14.5.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
              ),
              SaPill(_visibility(t, gymName),
                  color: isStaff ? Ax.blueText : Ax.muted),
            ]),
            if (!isStaff)
              Text(
                [
                  if (coach.isNotEmpty) coach,
                  if ((gymName[t['gymId']] ?? '').isNotEmpty) gymName[t['gymId']]!,
                ].join(' · '),
                style: TextStyle(fontSize: 12.sp, color: Ax.muted),
              ),
            SizedBox(height: 0.8.h),
            for (final s in slots)
              Builder(builder: (_) {
                final d = days[s];
                final m = d is Map ? d : const {};
                final n = (m['exercises'] as List?)?.length ?? 0;
                return Padding(
                  padding: EdgeInsets.only(bottom: 0.3.h),
                  child: Text(
                    '${_slotAr[s]}: ${m['routineName'] ?? ''} ($n تمرين)',
                    style: TextStyle(fontSize: 12.5.sp, color: Ax.inkSoft),
                  ),
                );
              }),
            SizedBox(height: 0.8.h),
            Wrap(spacing: 2.w, runSpacing: 0.6.h, children: [
              if (isStaff)
                OutlinedButton.icon(
                  icon: const Icon(Icons.visibility_rounded, size: 18),
                  label: const Text('مين بيشوفه'),
                  onPressed: () async {
                    final v = await _pickScope(gyms);
                    if (v == null) return;
                    await _run(() => _col.doc(t['id'] as String).update({
                          'visibleToGyms': v,
                          'gymId': v.first == '*' ? '' : v.first,
                          'updatedAt': FieldValue.serverTimestamp(),
                        }));
                  },
                )
              else
                OutlinedButton.icon(
                  icon: const Icon(Icons.publish_rounded, size: 18),
                  label: const Text('انشره كقالب إدارة'),
                  onPressed: () async {
                    final v = await _pickScope(gyms);
                    if (v == null) return;
                    // A copy, so the coach keeps full ownership of the original.
                    await _run(
                      () => _col.add({
                        'name': t['name'] ?? '',
                        'days': days,
                        'visibleToGyms': v,
                        'createdByRole': 'super_admin',
                        'coachId': _kSuperCoachId,
                        'gymId': v.first == '*' ? '' : v.first,
                        'createdAt': FieldValue.serverTimestamp(),
                        'updatedAt': FieldValue.serverTimestamp(),
                      }),
                      ok: 'انتشر ✅',
                    );
                  },
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: Ax.danger),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('حذف'),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('حذف القالب؟'),
                      content: Text(isStaff
                          ? 'بيختفي من كل الأندية. اللاعبين اللي أخدوا خطة منه ما بيتأثروا.'
                          : 'هاد قالب المدرب $coach. بيختفي من قوالبه.'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('إلغاء')),
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('احذف',
                                style: TextStyle(color: Ax.danger))),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await _run(() => _col.doc(t['id'] as String).delete(),
                        ok: 'انحذف');
                  }
                },
              ),
            ]),
          ],
        ),
      ),
    );
  }

  /// ['*'] for every gym, or [gymId].
  Future<List<String>?> _pickScope(List<Map<String, dynamic>> gyms) {
    return showModalBottomSheet<List<String>>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
            leading: const Icon(Icons.public_rounded, color: Ax.orangeText),
            title: const Text('كل الأندية'),
            onTap: () => Navigator.pop(ctx, const ['*']),
          ),
          const Divider(height: 1),
          for (final g in gyms)
            ListTile(
              title: Text(g['name'] as String? ?? g['id'] as String),
              onTap: () => Navigator.pop(ctx, [g['id'] as String]),
            ),
        ]),
      ),
    );
  }
}

// ── Exercise library ─────────────────────────────────────────────────────────

final _saExercisesProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      return FirebaseFirestore.instance
          .collection('exercises')
          .snapshots()
          .map((s) => s.docs.map((d) => {...d.data(), 'id': d.id}).toList());
    });

class SaLibraryScreen extends ConsumerStatefulWidget {
  const SaLibraryScreen({super.key});

  @override
  ConsumerState<SaLibraryScreen> createState() => _SaLibraryScreenState();
}

class _SaLibraryScreenState extends ConsumerState<SaLibraryScreen> {
  String _q = '';
  bool _missingVideo = false;

  static bool _noVideo(Map<String, dynamic> e) {
    final v = '${e['VideoLink'] ?? e['videoLink'] ?? ''}'.trim();
    return v.isEmpty || v == 'None';
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_saExercisesProvider);
    final all = async.asData?.value ?? const <Map<String, dynamic>>[];
    final noVideo = all.where(_noVideo).length;
    final q = normalizeForSearch(_q);
    final list = all.where((e) {
      if (_missingVideo && !_noVideo(e)) return false;
      if (q.isEmpty) return true;
      final hay = normalizeForSearch([
        e['Name'] ?? e['name'],
        e['NameAr'] ?? e['nameAr'],
        e['TargetMuscleGroup'] ?? e['targetMuscleGroup'],
        ...((e['Aliases'] ?? e['aliases']) as List? ?? const []),
      ].whereType<Object>().join(' '));
      return hay.contains(q);
    }).toList()
      ..sort((a, b) => '${a['Name'] ?? a['name']}'.compareTo('${b['Name'] ?? b['name']}'));

    return Scaffold(
      backgroundColor: Ax.ground,
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: SaHero(
            title: 'مكتبة التمارين',
            subtitle: '${all.length} تمرين · $noVideo بدون فيديو',
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            child: Column(children: [
              SaSearchField(
                hint: 'دوّر بالاسم أو العضلة (عربي أو إنجليزي)',
                onChanged: (v) => setState(() => _q = v),
              ),
              SizedBox(height: 1.h),
              Row(children: [
                FilterChip(
                  label: const Text('بدون فيديو بس'),
                  selected: _missingVideo,
                  selectedColor: Ax.orange.withValues(alpha: 0.3),
                  onSelected: (v) => setState(() => _missingVideo = v),
                ),
              ]),
            ]),
          ),
        ),
        if (async.isLoading)
          const SliverFillRemaining(
              child: Center(child: CircularProgressIndicator(color: Ax.orange)))
        else if (all.isEmpty)
          SliverFillRemaining(
            child: Center(
              child: Text('المكتبة مش مرفوعة على Firebase —\nالتطبيق شغّال من الملف المدمج.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Ax.muted, fontSize: 13.sp)),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 6.h),
            sliver: SliverList.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final e = list[i];
                final ar = '${e['NameAr'] ?? e['nameAr'] ?? ''}';
                return Padding(
                  padding: EdgeInsets.only(bottom: 1.h),
                  child: Container(
                    decoration: Ax.card,
                    child: SaTile(
                      icon: _noVideo(e)
                          ? Icons.videocam_off_rounded
                          : Icons.play_circle_rounded,
                      color: _noVideo(e) ? Ax.warn : Ax.goodText,
                      title: '${e['Name'] ?? e['name'] ?? '—'}',
                      subtitle: [
                        if (ar.isNotEmpty) ar,
                        '${e['TargetMuscleGroup'] ?? e['targetMuscleGroup'] ?? ''}',
                      ].join(' · '),
                      onTap: () => _edit(e),
                    ),
                  ),
                );
              },
            ),
          ),
      ]),
    );
  }

  /// Only the fields a person fixes by hand: the Arabic name, the video and
  /// the other names people search by. Written with the keys this document
  /// already uses (PascalCase from the upload script, camelCase otherwise).
  Future<void> _edit(Map<String, dynamic> e) async {
    String key(String pascal, String camel) =>
        e.containsKey(camel) && !e.containsKey(pascal) ? camel : pascal;
    final kAr = key('NameAr', 'nameAr');
    final kVid = key('VideoLink', 'videoLink');
    final kAl = key('Aliases', 'aliases');

    final ar = TextEditingController(text: '${e[kAr] ?? ''}');
    final vid = TextEditingController(
        text: _noVideo(e) ? '' : '${e[kVid] ?? ''}');
    final al = TextEditingController(
        text: ((e[kAl] as List?) ?? const []).join('، '));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${e['Name'] ?? e['name'] ?? ''}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: ar, decoration: const InputDecoration(labelText: 'الاسم بالعربي')),
            TextField(
                controller: vid,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'رابط الفيديو')),
            TextField(
                controller: al,
                decoration: const InputDecoration(
                    labelText: 'أسماء تانية للبحث',
                    helperText: 'زي ما بيسمّوه بالنادي، افصل بفاصلة')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await FirebaseFirestore.instance
          .collection('exercises')
          .doc(e['id'] as String)
          .update({
            kAr: ar.text.trim(),
            kVid: vid.text.trim().isEmpty ? 'None' : vid.text.trim(),
            kAl: al.text
                .split(RegExp('[,،]'))
                .map((x) => x.trim())
                .where((x) => x.isNotEmpty)
                .toList(),
          });
      if (mounted) AppSnackbar.auto(context, 'انحفظ ✅ — بيبين عند الكل بأول فتح جديد');
    } catch (err) {
      if (mounted) AppSnackbar.auto(context, 'ما زبط: $err');
    }
  }
}
