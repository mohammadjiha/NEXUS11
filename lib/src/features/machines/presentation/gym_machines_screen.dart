import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../admin/data/admin_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../gym/data/exercises_repository.dart';
import '../../gym/models/exercise_model.dart';
import '../../smart_workout/presentation/screens/gym_training_screen.dart'
    show pickLibraryExercises;
import '../data/machines_repository.dart';
import '../models/machine_models.dart';
import 'machine_exercise_editor.dart';
import 'machine_stickers.dart';

String machineStatusLabel(MachineStatus s) => switch (s) {
      MachineStatus.available => L.t('Available', 'متاح'),
      MachineStatus.maintenance => L.t('Under maintenance', 'تحت الصيانة'),
      MachineStatus.outOfService => L.t('Out of service', 'خارج الخدمة'),
    };

(Color, Color) machineStatusColors(MachineStatus s) => switch (s) {
      MachineStatus.available => (Ax.goodText, Ax.goodBg),
      MachineStatus.maintenance => (Ax.orangeText, Ax.orangeBg),
      MachineStatus.outOfService => (Ax.danger, Ax.warnBg),
    };

String machineTypeName(MachineType? t) =>
    t == null ? '' : (L.isAr ? t.ar : t.en);

/// «أجهزة النادي» (NEXUS Scan) — the gym's actual machines: add one from the
/// library, give it a name, place and exercises, set its status, print its
/// QR sticker. For the owner and admins, and coaches the owner allowed.
class GymMachinesScreen extends ConsumerWidget {
  const GymMachinesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = me?.gymId ?? '';
    final canManage = ref.watch(canManageMachinesProvider);
    final machines =
        ref.watch(gymMachinesProvider).asData?.value ?? const <GymMachine>[];
    final types = ref.watch(machineTypesProvider).asData?.value;
    final reports = ref.watch(openMachineReportsProvider).asData?.value ??
        const <MachineReport>[];
    final gymName =
        '${ref.watch(gymInfoProvider(gymId)).asData?.value['name'] ?? ''}';
    // Loaded for «مين بيدير الأجهزة».
    if (canGrantMachines(me) && gymId.isNotEmpty) {
      ref.watch(adminCoachesProvider(gymId));
    }

    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        elevation: 0,
        foregroundColor: Ax.ink,
        title: Text(
          L.t('Gym machines · NEXUS Scan', 'أجهزة النادي · NEXUS Scan'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
        ),
        actions: [
          if (canManage && machines.isNotEmpty)
            IconButton(
              tooltip: L.t('Print all stickers', 'اطبع كل الملصقات'),
              icon: const Icon(Icons.print_rounded),
              onPressed: () =>
                  printMachineStickers(machines, gymName: gymName),
            ),
          if (canGrantMachines(me))
            IconButton(
              tooltip: L.t('Who manages machines', 'مين بيدير الأجهزة'),
              icon: const Icon(Icons.admin_panel_settings_rounded),
              onPressed: () => _pickManagers(context, ref, gymId),
            ),
        ],
      ),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              backgroundColor: Ax.orange,
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const MachineEditScreen(),
              )),
              icon: const Icon(Icons.add_rounded, color: Ax.onOrange),
              label: Text(
                L.t('Add a machine', 'أضف جهاز'),
                style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.onOrange),
              ),
            )
          : null,
      body: !canManage
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(8.w),
                child: Text(
                  L.t(
                    "The gym's owner decides who manages its machines.",
                    'صاحب النادي هو اللي بيحدد مين بيدير الأجهزة.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14.sp, color: Ax.muted),
                ),
              ),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 12.h),
              children: [
                if (reports.isNotEmpty) ...[
                  _ReportsCard(reports: reports, machines: machines),
                  SizedBox(height: 1.6.h),
                ],
                if (machines.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 6.h),
                    child: Text(
                      L.t(
                        'No machines yet. Add each one on the floor — two leg presses are two machines, each with its own QR.',
                        'لسا ما في أجهزة. ضيف كل جهاز موجود — جهازين ضغط أرجل يعني جهازين، كل واحد إله QR.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14.sp, color: Ax.muted, height: 1.5),
                    ),
                  ),
                for (final m in machines)
                  _MachineTile(
                    machine: m,
                    type: machineTypeOf(types, m.typeId),
                    reports:
                        reports.where((r) => r.machineId == m.id).length,
                  ),
              ],
            ),
    );
  }

  Future<void> _pickManagers(
      BuildContext context, WidgetRef ref, String gymId) async {
    final me = ref.read(currentUserModelProvider).asData?.value;
    if (me == null || gymId.isEmpty) return;
    final coaches =
        ref.read(adminCoachesProvider(gymId)).asData?.value ?? const [];
    final current = {...?ref.read(machineManagersProvider).asData?.value};
    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (ctx) {
        final sel = {...current};
        return StatefulBuilder(
          builder: (ctx, setS) => Padding(
            padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  L.t('Coaches who manage machines', 'المدربين اللي بيديروا الأجهزة'),
                  style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.ink),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  L.t('They can add machines, edit them and print QR codes.',
                      'بيقدروا يضيفوا أجهزة ويعدّلوها ويطبعوا الـQR.'),
                  style: TextStyle(fontSize: 13.sp, color: Ax.muted),
                ),
                SizedBox(height: 1.h),
                if (coaches.isEmpty)
                  Text(L.t('No coaches in this gym', 'ما في مدربين بالنادي'),
                      style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final c in coaches)
                        CheckboxListTile(
                          activeColor: Ax.orange,
                          contentPadding: EdgeInsets.zero,
                          value: sel.contains(c.uid),
                          title: Text(
                            '${c.firstName ?? ''} ${c.lastName ?? ''}'.trim(),
                            style: TextStyle(
                                fontSize: 14.sp, fontWeight: FontWeight.w700),
                          ),
                          onChanged: (v) => setS(() =>
                              (v ?? false) ? sel.add(c.uid) : sel.remove(c.uid)),
                        ),
                    ],
                  ),
                ),
                SizedBox(height: 1.h),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Ax.orange),
                  onPressed: () => Navigator.pop(ctx, sel),
                  child: Text(L.t('Save', 'حفظ'),
                      style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w900,
                          color: Ax.onOrange)),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked == null) return;
    try {
      await ref
          .read(machinesRepositoryProvider)
          .setManagers(gymId, me.uid, picked);
      if (context.mounted) AppSnackbar.success(context, L.t('Saved', 'انحفظ'));
    } catch (_) {
      if (context.mounted) {
        AppSnackbar.error(context, L.t("Couldn't save", 'ما انحفظ'));
      }
    }
  }
}

class _ReportsCard extends ConsumerWidget {
  const _ReportsCard({required this.reports, required this.machines});
  final List<MachineReport> reports;
  final List<GymMachine> machines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final byId = {for (final m in machines) m.id: m};
    final ids = {for (final r in reports) r.machineId};
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Ax.warnBg,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            L.t('Fault reports', 'بلاغات أعطال'),
            style: TextStyle(
                fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.warn),
          ),
          for (final id in ids)
            if (byId[id] case final m?)
              Padding(
                padding: EdgeInsets.only(top: 1.h),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${m.name} · ${m.code} — ${reports.where((r) => r.machineId == id).length} ${L.t('reports', 'بلاغ')}',
                            style: TextStyle(
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w800,
                                color: Ax.ink),
                          ),
                          for (final r in reports.where(
                              (r) => r.machineId == id && r.note.isNotEmpty))
                            Text('“${r.note}”',
                                style: TextStyle(
                                    fontSize: 12.5.sp, color: Ax.inkSoft)),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert_rounded),
                      onSelected: (v) async {
                        final me =
                            ref.read(currentUserModelProvider).asData?.value;
                        final gymId = me?.gymId ?? '';
                        if (me == null || gymId.isEmpty) return;
                        final repo = ref.read(machinesRepositoryProvider);
                        try {
                          if (v == 'maint') {
                            await repo.setStatus(
                                gymId, me.uid, id, MachineStatus.maintenance);
                          } else {
                            await repo.resolveReports(gymId, me.uid, id);
                          }
                        } catch (_) {
                          if (context.mounted) {
                            AppSnackbar.error(
                                context, L.t("Couldn't save", 'ما انحفظ'));
                          }
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'maint',
                          child: Text(L.t('Mark under maintenance',
                              'حطّه تحت الصيانة')),
                        ),
                        PopupMenuItem(
                          value: 'ok',
                          child: Text(L.t('Checked — it works',
                              'اتأكدت — شغّال')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _MachineTile extends StatelessWidget {
  const _MachineTile({
    required this.machine,
    required this.type,
    required this.reports,
  });
  final GymMachine machine;
  final MachineType? type;
  final int reports;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = machineStatusColors(machine.status);
    return Container(
      margin: EdgeInsets.only(bottom: 1.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.5.w),
        border: Border.all(color: Ax.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(3.5.w),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => MachineEditScreen(machine: machine),
        )),
        child: Padding(
          padding: EdgeInsets.all(3.5.w),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.8.h),
                decoration: BoxDecoration(
                  color: Ax.fill,
                  borderRadius: BorderRadius.circular(2.w),
                ),
                child: Text(
                  machine.code,
                  style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.ink,
                      letterSpacing: 1),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(machine.name,
                        style: TextStyle(
                            fontSize: 14.5.sp,
                            fontWeight: FontWeight.w800,
                            color: Ax.ink)),
                    Text(
                      [
                        machineTypeName(type),
                        if (machine.location.isNotEmpty) machine.location,
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: TextStyle(fontSize: 12.sp, color: Ax.muted),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding:
                        EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.4.h),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(machineStatusLabel(machine.status),
                        style: TextStyle(
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w800,
                            color: fg)),
                  ),
                  if (reports > 0 || machine.flagged)
                    Padding(
                      padding: EdgeInsets.only(top: 0.4.h),
                      child: Text(
                        L.t('⚠ $reports reports', '⚠ $reports بلاغ'),
                        style: TextStyle(
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w800,
                            color: Ax.warn),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Add or edit one machine.
class MachineEditScreen extends ConsumerStatefulWidget {
  const MachineEditScreen({super.key, this.machine});
  final GymMachine? machine;

  @override
  ConsumerState<MachineEditScreen> createState() => _MachineEditScreenState();
}

class _MachineEditScreenState extends ConsumerState<MachineEditScreen> {
  late final _name = TextEditingController(text: widget.machine?.name ?? '');
  late final _code = TextEditingController(text: widget.machine?.code ?? '');
  late final _location =
      TextEditingController(text: widget.machine?.location ?? '');
  late final _howTo = TextEditingController(text: widget.machine?.howTo ?? '');
  late final _video =
      TextEditingController(text: widget.machine?.videoUrl ?? '');
  late String _typeId = widget.machine?.typeId ?? '';
  late List<String> _exercises = [...?widget.machine?.exercises];
  late List<MachineExerciseDetail> _details = [...?widget.machine?.details];
  late MachineStatus _status = widget.machine?.status ?? MachineStatus.available;
  late String _token = widget.machine?.qrToken ?? newMachineToken();
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _code, _location, _howTo, _video]) {
      c.dispose();
    }
    super.dispose();
  }

  List<ExerciseModel> get _catalog => [
        for (final g in [...?ref.read(allExercisesProvider).asData?.value])
          ...g.exercises,
      ];

  Future<void> _pickType() async {
    final types = ref.read(machineTypesProvider).asData?.value;
    final list = [...?types]..sort((a, b) =>
        machineTypeName(a).compareTo(machineTypeName(b)));
    final picked = await showModalBottomSheet<MachineType>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 3.h),
          children: [
            Text(L.t('Machine type', 'نوع الجهاز'),
                style: TextStyle(
                    fontSize: 17.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.ink)),
            SizedBox(height: 1.h),
            for (final t in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(machineTypeName(t),
                    style: TextStyle(
                        fontSize: 14.5.sp, fontWeight: FontWeight.w700)),
                subtitle: Text(L.isAr ? t.en : t.ar,
                    style: TextStyle(fontSize: 12.sp, color: Ax.muted)),
                onTap: () => Navigator.pop(ctx, t),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final machines = ref.read(gymMachinesProvider).asData?.value ?? const [];
    final sameType = machines.where((m) => m.typeId == picked.id).length;
    setState(() {
      _typeId = picked.id;
      if (_name.text.trim().isEmpty || widget.machine == null) {
        _name.text = L.t('${picked.en} — machine ${sameType + 1}',
            '${picked.ar} — جهاز ${sameType + 1}');
      }
      if (widget.machine == null) {
        _code.text = nextMachineCode(picked, machines.map((m) => m.code));
        _exercises = [
          for (final e in _catalog)
            if (picked.suits(e.name)) e.name,
        ].take(8).toList();
      }
    });
  }

  Future<void> _pickExercises() async {
    final all = _catalog;
    if (all.isEmpty) return;
    final type = machineTypeOf(
        ref.read(machineTypesProvider).asData?.value, _typeId);
    final chosen = await pickLibraryExercises(
      context,
      all,
      title: L.t('Exercises on this machine', 'التمارين على هالجهاز'),
      selected: _exercises,
      suggestions: [
        if (type != null)
          for (final e in all)
            if (type.suits(e.name)) e,
      ],
      max: 30,
    );
    if (chosen != null && mounted) setState(() => _exercises = chosen);
  }

  GymMachine _current() => GymMachine(
        id: widget.machine?.id ?? '',
        typeId: _typeId,
        name: _name.text.trim(),
        code: _code.text.trim().toUpperCase(),
        qrToken: _token,
        location: _location.text.trim(),
        exercises: _exercises,
        howTo: _howTo.text.trim(),
        videoUrl: _video.text.trim(),
        status: _status,
        flagged: widget.machine?.flagged ?? false,
        details: _details,
      );

  MachineExerciseDetail? _detailOf(String name) {
    for (final d in _details) {
      if (d.exercise.toLowerCase() == name.toLowerCase()) return d;
    }
    return null;
  }

  /// The coach's video, target and notes for [name] on this machine.
  Future<void> _editDetail(String name, String shown) async {
    final d = await editMachineExercise(context,
        exercise: name, title: shown, detail: _detailOf(name));
    if (d == null || !mounted) return;
    setState(() {
      _details = [
        for (final x in _details)
          if (x.exercise.toLowerCase() != name.toLowerCase()) x,
        if (!d.isEmpty) d,
      ];
    });
  }

  String _detailSummary(MachineExerciseDetail? d) {
    if (d == null || d.isEmpty) {
      return L.t('Library video and tips', 'فيديو ونصائح المكتبة');
    }
    return [
      if (d.videoUrl.isNotEmpty) L.t('Your video', 'فيديوك'),
      if (d.sets > 0 || d.reps.isNotEmpty)
        '${d.sets > 0 ? d.sets : 3} × ${d.reps.isNotEmpty ? d.reps : '8-12'}',
      if (d.tips.isNotEmpty) L.t('Notes', 'ملاحظات'),
    ].join(' · ');
  }

  Future<void> _save() async {
    final me = ref.read(currentUserModelProvider).asData?.value;
    final gymId = me?.gymId ?? '';
    final m = _current();
    if (me == null || gymId.isEmpty) return;
    if (m.typeId.isEmpty || m.name.isEmpty || m.code.isEmpty) {
      AppSnackbar.warning(context,
          L.t('Pick a type, a name and a code', 'اختار النوع والاسم والرقم'));
      return;
    }
    final taken = (ref.read(gymMachinesProvider).asData?.value ?? const [])
        .any((x) => x.id != m.id && x.code.toUpperCase() == m.code);
    if (taken) {
      AppSnackbar.warning(context,
          L.t('Another machine has this code', 'في جهاز تاني إله نفس الرقم'));
      return;
    }
    setState(() => _saving = true);
    final repo = ref.read(machinesRepositoryProvider);
    try {
      if (widget.machine == null) {
        await repo.addMachine(gymId, me.uid, m);
      } else {
        await repo.updateMachine(gymId, me.uid, m);
      }
      if (!mounted) return;
      AppSnackbar.success(context, L.t('Saved', 'انحفظ'));
      Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        AppSnackbar.error(context, L.t("Couldn't save", 'ما انحفظ'));
      }
    }
  }

  Future<void> _newCode() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Issue a new QR?', 'نصدر QR جديد؟')),
        content: Text(L.t(
          'The old sticker stops working at once. Print and stick the new one.',
          'الملصق القديم بيبطل يشتغل فوراً. اطبع الجديد والزقه.',
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(L.t('New QR', 'QR جديد'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final me = ref.read(currentUserModelProvider).asData?.value;
    final gymId = me?.gymId ?? '';
    final id = widget.machine?.id;
    if (me == null || gymId.isEmpty || id == null) return;
    try {
      final t = await ref
          .read(machinesRepositoryProvider)
          .newToken(gymId, me.uid, id);
      if (!mounted) return;
      setState(() => _token = t);
      AppSnackbar.success(
          context, L.t('New QR issued', 'انعمل QR جديد — اطبع الملصق'));
    } catch (_) {
      if (mounted) AppSnackbar.error(context, L.t("Couldn't save", 'ما انحفظ'));
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Delete this machine?', 'تحذف هالجهاز؟')),
        content: Text(L.t('Its QR stops working.', 'الـQR تبعه بيبطل يشتغل.')),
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
    if (ok != true || !mounted) return;
    final gymId =
        ref.read(currentUserModelProvider).asData?.value?.gymId ?? '';
    final id = widget.machine?.id;
    if (gymId.isEmpty || id == null) return;
    try {
      await ref.read(machinesRepositoryProvider).deleteMachine(gymId, id);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) AppSnackbar.error(context, L.t("Couldn't delete", 'ما انحذف'));
    }
  }

  Widget _field(TextEditingController c, String label,
          {int lines = 1, String? hint}) =>
      Padding(
        padding: EdgeInsets.only(bottom: 1.4.h),
        child: TextField(
          controller: c,
          maxLines: lines,
          style: TextStyle(fontSize: 14.sp, color: Ax.ink),
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.w),
              borderSide: const BorderSide(color: Ax.line),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final types = ref.watch(machineTypesProvider).asData?.value;
    final type = machineTypeOf(types, _typeId);
    final catalog = {for (final e in _catalog) e.name.toLowerCase(): e};
    final lang = Localizations.localeOf(context).languageCode;
    final gymId =
        ref.watch(currentUserModelProvider).asData?.value?.gymId ?? '';
    final gymName =
        '${ref.watch(gymInfoProvider(gymId)).asData?.value['name'] ?? ''}';

    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        elevation: 0,
        foregroundColor: Ax.ink,
        title: Text(
          widget.machine == null
              ? L.t('New machine', 'جهاز جديد')
              : widget.machine!.name,
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
        ),
        actions: [
          if (widget.machine != null)
            IconButton(
              tooltip: L.t('Delete', 'احذف'),
              icon: const Icon(Icons.delete_outline_rounded, color: Ax.danger),
              onPressed: _delete,
            ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
        children: [
          ListTile(
            tileColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(3.w),
              side: const BorderSide(color: Ax.line),
            ),
            title: Text(
              type == null
                  ? L.t('Pick the machine type', 'اختار نوع الجهاز')
                  : machineTypeName(type),
              style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w800),
            ),
            subtitle: Text(L.t('From the NEXUS library', 'من مكتبة NEXUS'),
                style: TextStyle(fontSize: 12.sp, color: Ax.muted)),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: _pickType,
          ),
          SizedBox(height: 1.6.h),
          _field(_name, L.t('Name players see', 'الاسم اللي بيشوفه اللاعب'),
              hint: L.t('Leg press — machine 2', 'ضغط أرجل — جهاز 2')),
          _field(_code, L.t('Short code on the sticker', 'الرقم القصير على الملصق'),
              hint: 'LP-02'),
          _field(_location, L.t('Where it is', 'موقعه'),
              hint: L.t('Ground floor — legs area', 'الطابق الأرضي — قسم الأرجل')),
          Text(L.t('Status', 'الحالة'),
              style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.ink)),
          SizedBox(height: 0.6.h),
          Wrap(
            spacing: 2.w,
            children: [
              for (final s in MachineStatus.values)
                ChoiceChip(
                  selected: _status == s,
                  selectedColor: machineStatusColors(s).$2,
                  label: Text(machineStatusLabel(s),
                      style: TextStyle(
                          fontSize: 13.sp, fontWeight: FontWeight.w800)),
                  onSelected: (_) => setState(() => _status = s),
                ),
            ],
          ),
          SizedBox(height: 1.8.h),
          Row(
            children: [
              Expanded(
                child: Text(
                  L.t('Exercises on it (${_exercises.length})',
                      'التمارين عليه (${_exercises.length})'),
                  style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.ink),
                ),
              ),
              TextButton(
                onPressed: _pickExercises,
                child: Text(L.t('Edit', 'عدّل'),
                    style: TextStyle(
                        fontSize: 13.sp, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          if (_exercises.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: 0.6.h),
              child: Text(
                L.t('Tap an exercise to add your video, target and notes.',
                    'اضغط على التمرين لترفع فيديو وتحط الهدف وملاحظاتك.'),
                style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
              ),
            ),
          for (final n in _exercises)
            Builder(builder: (context) {
              final shown = catalog[n.toLowerCase()]?.localizedName(lang) ??
                  cleanExerciseName(n);
              final d = _detailOf(n);
              final set = d != null && !d.isEmpty;
              return Padding(
                padding: EdgeInsets.only(bottom: 0.8.h),
                child: ListTile(
                  tileColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w),
                    side: const BorderSide(color: Ax.line),
                  ),
                  leading: Icon(
                    (d?.videoUrl ?? '').isNotEmpty
                        ? Icons.videocam_rounded
                        : Icons.videocam_outlined,
                    color: set ? Ax.orangeText : Ax.faint,
                  ),
                  title: Text(shown,
                      style: TextStyle(
                          fontSize: 14.sp, fontWeight: FontWeight.w700)),
                  subtitle: Text(_detailSummary(d),
                      style: TextStyle(
                          fontSize: 12.sp,
                          color: set ? Ax.goodText : Ax.muted)),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => _editDetail(n, shown),
                ),
              );
            }),
          SizedBox(height: 1.8.h),
          _field(_howTo, L.t('How to use it (optional)', 'طريقة الاستخدام (اختياري)'),
              lines: 4,
              hint: type == null
                  ? null
                  : (L.isAr ? type.howToAr : type.howToEn)),
          _field(_video, L.t('Video link (optional)', 'رابط فيديو (اختياري)'),
              hint: 'https://'),
          SizedBox(height: 1.h),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: Ax.orange,
              padding: EdgeInsets.symmetric(vertical: 1.7.h),
            ),
            child: Text(
              L.t('Save', 'حفظ'),
              style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.onOrange),
            ),
          ),
          if (widget.machine != null) ...[
            SizedBox(height: 1.2.h),
            OutlinedButton.icon(
              onPressed: () =>
                  printMachineStickers([_current()], gymName: gymName),
              icon: const Icon(Icons.qr_code_2_rounded),
              label: Text(L.t('Print the QR sticker', 'اطبع ملصق الـQR'),
                  style: TextStyle(
                      fontSize: 14.sp, fontWeight: FontWeight.w800)),
              style: OutlinedButton.styleFrom(
                foregroundColor: Ax.ink,
                padding: EdgeInsets.symmetric(vertical: 1.4.h),
              ),
            ),
            TextButton.icon(
              onPressed: _newCode,
              icon: const Icon(Icons.autorenew_rounded),
              label: Text(
                L.t('Sticker damaged or copied? Issue a new QR',
                    'الملصق تلف أو انكشف؟ أصدر QR جديد'),
                style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700),
              ),
              style: TextButton.styleFrom(foregroundColor: Ax.warn),
            ),
          ],
        ],
      ),
    );
  }
}

/// The owner's way in (admin "More").
class GymMachinesTile extends ConsumerWidget {
  const GymMachinesTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final machines =
        ref.watch(gymMachinesProvider).asData?.value ?? const <GymMachine>[];
    final down = machines.where((m) => !m.usable).length;
    final reports = ref.watch(openMachineReportsProvider).asData?.value.length ?? 0;
    return InkWell(
      borderRadius: BorderRadius.circular(4.w),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const GymMachinesScreen()),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Icon(Icons.qr_code_2_rounded,
                  color: Ax.orangeText, size: 16.sp),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    L.t('Machines & QR · NEXUS Scan', 'الأجهزة والـQR · NEXUS Scan'),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.ink,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    L.t(
                      '${machines.length} machines · $down down${reports > 0 ? ' · $reports reports' : ''}',
                      '${machines.length} جهاز · $down موقّف${reports > 0 ? ' · $reports بلاغ' : ''}',
                    ),
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: reports > 0 ? Ax.warn : Ax.muted,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_left_rounded, color: Ax.faint, size: 18.sp),
          ],
        ),
      ),
    );
  }
}
