import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../library_submissions/data/library_submissions_repository.dart';
import '../../../library_submissions/presentation/suggest_exercise_screen.dart';
import '../../../library_submissions/presentation/suggest_food_screen.dart';
import 'sa_ui.dart';

/// Exercises and foods players and coaches suggested, waiting for the super
/// admin. Nothing here is in the shared library yet: approving publishes it
/// (reviewLibrarySubmission), rejecting tells the author why.
class SaLibrarySubmissionsScreen extends ConsumerWidget {
  const SaLibrarySubmissionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(pendingSubmissionsProvider);
    final list = async.asData?.value ?? const <LibrarySubmission>[];
    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        SaHero(
          title: L.t('Library suggestions', 'اقتراحات المكتبة'),
          subtitle: list.isEmpty
              ? L.t('No suggestions waiting', 'ما في اقتراحات بتستنّى')
              : L.t('${list.length} suggestions waiting for your approval', '${list.length} اقتراح بستنّى موافقتك'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              tooltip: L.t('Banned words', 'الكلمات الممنوعة'),
              icon: const Icon(Icons.block_rounded, color: Colors.white),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                useSafeArea: true,
                isScrollControlled: true,
                backgroundColor: Colors.white,
                builder: (_) => const _BlockedWordsSheet(),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ]),
        ),
        Expanded(
          child: async.isLoading
              ? const SkeletonListPage()
              : list.isEmpty
                  ? Center(
                      child: Text(L.t('All clear ✅', 'كل شي تمام ✅'),
                          style: TextStyle(fontSize: 15.sp, color: Ax.muted)))
                  : ListView.builder(
                      padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 6.h),
                      itemCount: list.length,
                      itemBuilder: (_, i) => _Card(list[i]),
                    ),
        ),
      ]),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card(this.s);
  final LibrarySubmission s;

  @override
  Widget build(BuildContext context) {
    final i = s.item;
    final detail = s.isExercise
        ? [i['TargetMuscleGroupAr'], i['EquipmentRequiredAr'], i['ExperienceLevelAr']]
        : [i['servingSize'], L.t("${i['calories']} kcal", '${i['calories']} سعرة'), L.t("Protein ${i['protein']}g", 'بروتين ${i['protein']}غ')];
    final d = s.createdAt;
    return Padding(
      padding: EdgeInsets.only(bottom: 1.2.h),
      child: InkWell(
        borderRadius: BorderRadius.circular(4.w),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => s.isExercise
              ? SuggestExerciseScreen(review: s)
              : SuggestFoodScreen(review: s),
        )),
        child: Container(
          decoration: Ax.card,
          padding: EdgeInsets.all(4.w),
          child: Row(children: [
            Container(
              width: 11.w,
              height: 11.w,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: s.isExercise ? Ax.blueBg : Ax.orangeBg,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Text(
                s.isExercise ? '🏋️' : '${i['emoji'] ?? '🍽️'}',
                style: TextStyle(fontSize: 18.sp),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.displayName(true),
                    style: TextStyle(
                      fontSize: 15.5.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.ink,
                    ),
                  ),
                  Text(
                    detail.whereType<Object>().join(' · '),
                    style: TextStyle(fontSize: 13.sp, color: Ax.muted),
                  ),
                  SizedBox(height: 0.6.h),
                  Row(children: [
                    SaPill(s.isExercise ? L.t('Exercise', 'تمرين') : L.t('Food', 'طعام'),
                        color: s.isExercise ? Ax.blueText : Ax.orangeText),
                    SizedBox(width: 2.w),
                    Expanded(
                      child: Text(
                        [
                          if (s.submitterName.isNotEmpty) s.submitterName,
                          saRoleLabel(s.submitterRole),
                          if (d != null) '${d.day}/${d.month}',
                        ].join(' · '),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: Ax.faint, size: 20.sp),
          ]),
        ),
      ),
    );
  }
}

/// The super admin's own blocked words, on top of the server's built-in list.
/// One per line; a phrase may have spaces. Takes effect within a minute
/// (the server caches the list for that long).
class _BlockedWordsSheet extends ConsumerStatefulWidget {
  const _BlockedWordsSheet();

  @override
  ConsumerState<_BlockedWordsSheet> createState() => _BlockedWordsSheetState();
}

class _BlockedWordsSheetState extends ConsumerState<_BlockedWordsSheet> {
  final _c = TextEditingController();
  bool _loaded = false;
  bool _busy = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final words = _c.text
        .split('\n')
        .map((w) => w.trim())
        .where((w) => w.isNotEmpty && w.length <= 60)
        .toSet()
        .toList();
    setState(() => _busy = true);
    try {
      await ref.read(librarySubmissionsRepositoryProvider).saveBlockedWords(words);
      if (!mounted) return;
      AppSnackbar.auto(context, L.t('Saved ${words.length} words', 'انحفظت ${words.length} كلمة'));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = ref.watch(_blockedWordsProvider);
    if (!_loaded && words.hasValue) {
      _loaded = true;
      _c.text = words.value!.join('\n');
    }
    return Padding(
      padding: EdgeInsets.only(
        left: 5.w,
        right: 5.w,
        top: 2.h,
        bottom: MediaQuery.of(context).viewInsets.bottom + 2.h,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(L.t('Banned words', 'الكلمات الممنوعة'),
              style: TextStyle(
                  fontSize: 17.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
          SizedBox(height: 0.8.h),
          Text(
            L.t('Any suggestion containing one of these words is rejected automatically before it reaches you. One word or phrase per line. A built-in list for swearing and inappropriate content is always on — here you add to it.', 'أي اقتراح فيه وحدة من هالكلمات بينرفض تلقائياً قبل ما يوصلك. '
            'كلمة أو جملة بكل سطر. في قائمة أساسية للشتائم والمحتوى غير اللائق '
            'شغّالة دايماً — هون بتضيف عليها.'),
            style: TextStyle(fontSize: 13.sp, color: Ax.muted, height: 1.5),
          ),
          SizedBox(height: 1.5.h),
          TextField(
            controller: _c,
            minLines: 6,
            maxLines: 12,
            decoration: InputDecoration(
              hintText: L.t('word\nbanned phrase\n…', 'كلمة\nجملة ممنوعة\n…'),
              filled: true,
              fillColor: Ax.fill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(3.w),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          SizedBox(height: 1.5.h),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Ax.orange,
              padding: EdgeInsets.symmetric(vertical: 1.5.h),
            ),
            onPressed: _busy || !words.hasValue ? null : _save,
            child: Text(L.t('Save', 'احفظ'),
                style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }
}

final _blockedWordsProvider = StreamProvider.autoDispose<List<String>>((ref) {
  return ref.watch(librarySubmissionsRepositoryProvider).watchBlockedWords();
});
