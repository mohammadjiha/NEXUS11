import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../gym/models/exercise_search.dart';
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
const _slotEn = {
  'SAT': 'Saturday',
  'SUN': 'Sunday',
  'MON': 'Monday',
  'TUE': 'Tuesday',
  'WED': 'Wednesday',
  'THU': 'Thursday',
  'FRI': 'Friday',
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

  Future<void> _run(Future<void> Function() f, {String? ok}) async {
    try {
      await f();
      if (mounted) AppSnackbar.auto(context, ok ?? L.t('Done ✅', 'تم ✅'));
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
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
    final gyms = ref.watch(saGymsProvider).asData?.value ?? const [];
    final gymName = {for (final g in gyms) g['id'] as String: g['name'] as String? ?? ''};

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
SaHero(
            title: L.t('Workout templates', 'قوالب التمارين'),
            subtitle: L.t('${staff.length} from the admin team · ${coaches.length} from coaches', '${staff.length} من الإدارة · ${coaches.length} من المدربين'),
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            child: Row(children: [
              _seg(L.t('From the admin team', 'من الإدارة'), _staff, () => setState(() => _staff = true)),
              SizedBox(width: 2.w),
              _seg(L.t('From coaches', 'من المدربين'), !_staff, () => setState(() => _staff = false)),
            ]),
          ),
Expanded(child: CustomScrollView(slivers: [
        if (async.isLoading)
          const SliverFillRemaining(
              child: SkeletonListPage())
        else if (list.isEmpty)
          SliverFillRemaining(
            child: Center(
              child: Text(_staff
                  ? L.t("No admin templates yet.\nFrom the coaches tab you can publish a coach's template to every club.", 'ما في قوالب إدارة لسا.\nمن تبويب المدربين بتقدر تنشر قالب مدرب لكل الأندية.')
                  : L.t('No coach templates', 'ما في قوالب مدربين'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Ax.muted, fontSize: 14.5.sp)),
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
      ])),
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
                color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.sp)),
      ),
    ),
  );

  String _visibility(Map<String, dynamic> t, Map<String, String> gymName) {
    final v = ((t['visibleToGyms'] as List?) ?? const []).map((e) => '$e').toList();
    if (v.contains('*')) return L.t('Every club', 'لكل الأندية');
    if (v.isEmpty) return L.t('Coach only', 'خاص بالمدرب');
    return v.map((g) => gymName[g] ?? g).join(L.t(', ', '، '));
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
                        fontSize: 15.5.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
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
                style: TextStyle(fontSize: 13.5.sp, color: Ax.muted),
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
                    L.t("${_slotEn[s]}: ${m['routineName'] ?? ''} ($n exercises)", '${_slotAr[s]}: ${m['routineName'] ?? ''} ($n تمرين)'),
                    style: TextStyle(fontSize: 14.sp, color: Ax.inkSoft),
                  ),
                );
              }),
            SizedBox(height: 0.8.h),
            Wrap(spacing: 2.w, runSpacing: 0.6.h, children: [
              if (isStaff)
                OutlinedButton.icon(
                  icon: const Icon(Icons.visibility_rounded, size: 18),
                  label: Text(L.t('Who sees it', 'مين بيشوفه')),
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
                  label: Text(L.t('Publish as an admin template', 'انشره كقالب إدارة')),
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
                      ok: L.t('Published ✅', 'انتشر ✅'),
                    );
                  },
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: Ax.danger),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: Text(L.t('Delete', 'حذف')),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(L.t('Delete the template?', 'حذف القالب؟')),
                      content: Text(isStaff
                          ? L.t("It disappears from every club. Players who got a plan from it aren't affected.", 'بيختفي من كل الأندية. اللاعبين اللي أخدوا خطة منه ما بيتأثروا.')
                          : L.t("This is coach $coach's template. It disappears from their templates.", 'هاد قالب المدرب $coach. بيختفي من قوالبه.')),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(L.t('Cancel', 'إلغاء'))),
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(L.t('Delete', 'احذف'),
                                style: const TextStyle(color: Ax.danger))),
                      ],
                    ),
                  );
                  if (ok ?? false) {
                    await _run(() => _col.doc(t['id'] as String).delete(),
                        ok: L.t('Deleted', 'انحذف'));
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
            title: Text(L.t('All clubs', 'كل الأندية')),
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
      body: Column(children: [
SaHero(
            title: L.t('Exercise library', 'مكتبة التمارين'),
            subtitle: L.t('${all.length} exercises · $noVideo without video', '${all.length} تمرين · $noVideo بدون فيديو'),
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            child: Column(children: [
              SaSearchField(
                hint: L.t('Search by name or muscle (Arabic or English)', 'دوّر بالاسم أو العضلة (عربي أو إنجليزي)'),
                onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
              ),
              SizedBox(height: 1.h),
              Row(children: [
                FilterChip(
                  label: Text(L.t('Without video only', 'بدون فيديو بس')),
                  selected: _missingVideo,
                  selectedColor: Ax.orange.withValues(alpha: 0.3),
                  onSelected: (v) => setState(() => _missingVideo = v),
                ),
              ]),
            ]),
          ),
Expanded(child: CustomScrollView(slivers: [
        if (async.isLoading)
          const SliverFillRemaining(
              child: SkeletonListPage())
        else if (all.isEmpty)
          SliverFillRemaining(
            child: Center(
              child: Text(L.t("The library isn't uploaded to Firebase —\nthe app runs from the built-in file.", 'المكتبة مش مرفوعة على Firebase —\nالتطبيق شغّال من الملف المدمج.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Ax.muted, fontSize: 14.5.sp)),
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
      ])),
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
            TextField(controller: ar, decoration: InputDecoration(labelText: L.t('Arabic name', 'الاسم بالعربي'))),
            TextField(
                controller: vid,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(labelText: L.t('Video link', 'رابط الفيديو'))),
            TextField(
                controller: al,
                decoration: InputDecoration(
                    labelText: L.t('Other search names', 'أسماء تانية للبحث'),
                    helperText: L.t('What people call it at the club, comma separated', 'زي ما بيسمّوه بالنادي، افصل بفاصلة'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('Save', 'حفظ'))),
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
      if (mounted) AppSnackbar.auto(context, L.t('Saved ✅ — everyone sees it the next time they open the app', 'انحفظ ✅ — بيبين عند الكل بأول فتح جديد'));
    } catch (err) {
      if (mounted) AppSnackbar.auto(context, L.t("Didn't work: $err", 'ما زبط: $err'));
    }
  }
}
