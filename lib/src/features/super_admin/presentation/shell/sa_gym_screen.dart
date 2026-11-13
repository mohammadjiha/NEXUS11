import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../admin/presentation/screens/club360_screen.dart';
import '../../../admin/presentation/screens/import_players_screen.dart';
import '../../../coach_attendance/admin_coach_attendance_screen.dart';
import '../../../spotter/gym_location_picker_screen.dart';
import '../../data/sa_actions.dart';
import '../../data/super_admin_repository.dart';
import '../../data/super_admin_service.dart';
import '../oversight/sa_gym_oversight.dart';
import 'sa_add_player.dart';
import 'sa_attendance.dart';
import 'sa_ui.dart';
import 'sa_user_screen.dart';

final _saGymDocProvider = StreamProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, gymId) {
      return ref
          .watch(superAdminRepositoryProvider)
          .watchGym(gymId)
          .map((d) => d == null ? null : saNormalizeGym(gymId, d));
    });

/// Everyone whose account points at this gym (players, coaches, admins).
final _saGymPeopleProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, gymId) {
      return ref.watch(superAdminRepositoryProvider).watchGymPeople(gymId);
    });

class SaGymScreen extends ConsumerStatefulWidget {
  const SaGymScreen({super.key, required this.gymId});
  final String gymId;

  @override
  ConsumerState<SaGymScreen> createState() => _SaGymScreenState();
}

class _SaGymScreenState extends ConsumerState<SaGymScreen> {
  String _q = '';
  String _role = 'all';

  String get _id => widget.gymId;

  Future<void> _run(Future<void> Function() f, {String? ok}) async {
    try {
      await f();
      if (mounted) AppSnackbar.auto(context, ok ?? L.t('Done ✅', 'تم ✅'));
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
    }
  }

  void _push(Widget w) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_saGymDocProvider(_id));
    return Scaffold(
      backgroundColor: Ax.ground,
      body: async.when(
        loading: () =>
            const Center(child: CircularProgressIndicator(color: Ax.orange)),
        error: (e, _) => Center(child: Text('$e')),
        data: (g) => g == null
            ? Center(child: Text(L.t("The club doesn't exist", 'النادي مش موجود')))
            : _body(g),
      ),
    );
  }

  Widget _body(Map<String, dynamic> g) {
    final people = ref.watch(_saGymPeopleProvider(_id)).asData?.value ?? const [];
    final players = people.where((u) => (u['role'] ?? 'player') == 'player').toList();
    final coaches = people.where((u) => u['role'] == 'coach').length;
    final activePlayers = players.where((u) => u['isActive'] as bool? ?? true).length;
    final now = DateTime.now();
    final expiring = players.where((u) {
      final e = saDate(u['subscriptionEnd']);
      if (e == null) return false;
      final d = e.difference(now).inDays;
      return d >= 0 && d <= 7;
    }).length;

    final q = _q.trim().toLowerCase();
    final list = people.where((u) {
      final r = (u['role'] as String?) ?? 'player';
      if (_role != 'all' && r != _role) return false;
      if (q.isEmpty) return true;
      final s = '${saUserName(u)} ${u['email'] ?? ''} ${u['phone'] ?? ''}'.toLowerCase();
      return s.contains(q);
    }).toList()
      ..sort((a, b) => saUserName(a).compareTo(saUserName(b)));

    final active = g['isActive'] as bool? ?? true;

    return Column(children: [
SaHero(
            title: g['name'] as String? ?? _id,
            subtitle: [
              if ((g['city'] as String? ?? '').isNotEmpty) g['city'] as String,
              L.t("Code ${g['gymCode'] ?? _id}", 'كود ${g['gymCode'] ?? _id}'),
              if (!active) L.t('Suspended', 'موقوف'),
            ].join(' · '),
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            child: Row(children: [
              SaHeroStat('${players.length}', L.t('players', 'لاعب')),
              SizedBox(width: 2.w),
              SaHeroStat('$activePlayers', 'فعّال'),
              SizedBox(width: 2.w),
              SaHeroStat('$coaches', 'مدرب'),
              SizedBox(width: 2.w),
              SaHeroStat('$expiring', 'بيخلص بأسبوع'),
            ]),
          ),
Expanded(child: CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: 4.w),
          sliver: SliverList.list(children: [
            SaSectionTitle(L.t('Controls', 'التحكم')),
            SaCard(children: [
              _switch(L.t('Club active', 'النادي فعّال'), L.t('Turning it off stops it for everyone', 'لو طفّيته بيوقف عند الكل'), active,
                  (v) => _run(() => SaActions.updateGym(_id, {'isActive': v}))),
              _switch(L.t('Commission', 'العمولة'), L.t('Platform commission on subscriptions', 'عمولة المنصّة على الاشتراكات'),
                  g['commissionEnabled'] as bool? ?? true,
                  (v) => _run(() => ref
                      .read(superAdminServiceProvider)
                      .setGymCommission(_id, v))),
              _switch(L.t('Turn off ads for the club', 'إيقاف الإعلانات للنادي'), null, g['adsDisabled'] == true,
                  (v) => _run(() => SaActions.updateGym(_id, {'adsDisabled': v}))),
            ]),

            // Gym-wide PRO: one switch opens the feature for every member,
            // instead of turning it on player by player. A player also has
            // it if their own switch is on (see proFeatureProvider).
            SaSectionTitle(L.t('PRO features for the whole club', 'ميزات PRO للنادي كامل')),
            SaCard(children: [
              _switch(L.t('Smart coach plan', 'خطة المدرب الذكي'), L.t('For every player in the club', 'لكل لاعبين النادي'),
                  g['proAiCoachPlan'] == true,
                  (v) => _run(() => SaActions.updateGym(_id, {'proAiCoachPlan': v}))),
              _switch(L.t('Food scanner', 'ماسح الطعام'), L.t('For every player in the club', 'لكل لاعبين النادي'),
                  g['proFoodScan'] == true,
                  (v) => _run(() => SaActions.updateGym(_id, {'proFoodScan': v}))),
              _switch(L.t('Form checker', 'فاحص الأداء'), L.t('For every player in the club', 'لكل لاعبين النادي'),
                  g['proFormCheck'] == true,
                  (v) => _run(() => SaActions.updateGym(_id, {'proFormCheck': v}))),
            ]),

            SaSectionTitle(L.t('Tools', 'أدوات')),
            SaCard(children: [
              SaTile(
                icon: Icons.mail_rounded,
                color: Ax.orangeText,
                title: L.t('Message the club owner', 'ابعت رسالة لصاحب النادي'),
                onTap: () => _message(g),
              ),
              SaTile(
                icon: Icons.insights_rounded,
                color: Ax.blueText,
                title: 'Club 360',
                subtitle: L.t('Club numbers and period comparison', 'أرقام النادي ومقارنة الفترات'),
                onTap: () => _push(Club360Screen(gymId: _id)),
              ),
              SaTile(
                icon: Icons.place_rounded,
                color: Ax.goodText,
                title: L.t('Club location on the map', 'موقع النادي على الخريطة'),
                subtitle: g['spotGeo'] == null ? L.t('Not set', 'مش محدّد') : L.t('Set', 'محدّد'),
                onTap: () => _push(GymLocationPickerScreen(gymId: _id)),
              ),
              SaTile(
                icon: Icons.badge_rounded,
                title: L.t('Attendance (automatic)', 'الحضور والانصراف (تلقائي)'),
                subtitle: L.t('Coaches, hours, rules and corrections', 'المدربين، ساعات الدوام، الإعدادات والتصحيحات'),
                onTap: () => _push(AdminCoachAttendanceScreen(gymId: _id)),
              ),
              SaTile(
                icon: Icons.person_add_alt_1_rounded,
                color: Ax.orangeText,
                title: L.t('Add a player', 'إضافة لاعب'),
                subtitle: L.t('Register them now, or allow their email', 'سجّله هلأ، أو اسمح لإيميله ينضم'),
                onTap: () => saAddPlayerToGym(context, ref,
                    gymId: _id, gymName: g['name'] as String? ?? _id),
              ),
              SaTile(
                icon: Icons.upload_file_rounded,
                title: L.t('Import players from a file', 'استيراد لاعبين من ملف'),
                onTap: () => _push(ImportPlayersScreen(overrideGymId: _id)),
              ),
              SaTile(
                icon: Icons.edit_rounded,
                title: L.t('Edit name and city', 'تعديل الاسم والمدينة'),
                onTap: () => _edit(g),
              ),
            ]),

            SaGymOversight(gym: g, people: people),

            SaGymAttendanceToday(gymId: _id),

            SaSectionTitle(L.t('People (${people.length})', 'الأشخاص (${people.length})')),
            TextField(
              onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
              decoration: InputDecoration(
                hintText: L.t('Search by name, email or number', 'دوّر بالاسم أو الإيميل أو الرقم'),
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: Colors.white,
                contentPadding: EdgeInsets.symmetric(vertical: 1.2.h),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.5.w),
                  borderSide: const BorderSide(color: Ax.line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.5.w),
                  borderSide: const BorderSide(color: Ax.line),
                ),
              ),
            ),
            SizedBox(height: 1.h),
            Wrap(spacing: 2.w, children: [
              for (final e in {
                'all': L.t('All', 'الكل'),
                'player': L.t('Players', 'لاعبين'),
                'coach': L.t('Coaches', 'مدربين'),
                'admin': L.t('Admins', 'أدمن'),
                'owner': L.t('Owners', 'أصحاب'),
              }.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: _role == e.key,
                  selectedColor: Ax.orange.withValues(alpha: 0.18),
                  onSelected: (_) => setState(() => _role = e.key),
                ),
            ]),
            SizedBox(height: 1.h),
          ]),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 6.h),
          sliver: list.isEmpty
              ? SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 4.h),
                    child: Center(child: Text(L.t('Nobody', 'ما في حدا'))),
                  ),
                )
              : SliverList.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) => _person(list[i]),
                ),
        ),
      ],
    )),
]);
  }

  Widget _person(Map<String, dynamic> u) {
    final role = u['role'] as String?;
    final active = u['isActive'] as bool? ?? true;
    final end = saDate(u['subscriptionEnd']);
    String? sub;
    if ((role ?? 'player') == 'player' && end != null) {
      final d = end.difference(DateTime.now()).inDays;
      sub = d < 0 ? L.t('Ended ${-d} days ago', 'منتهي من ${-d} يوم') : L.t('$d days left', 'باقي $d يوم');
    }
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Container(
        decoration: Ax.card,
        child: SaTile(
          icon: Icons.person_rounded,
          color: saRoleColor(role),
          title: saUserName(u),
          subtitle: [saRoleLabel(role), ?sub, if (!active) L.t('Suspended', 'موقوف')].join(' · '),
          onTap: () => _push(SaUserScreen(uid: u['uid'] as String)),
        ),
      ),
    );
  }

  Widget _switch(String title, String? sub, bool value, ValueChanged<bool> onChanged) =>
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.6.h),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 15.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
                if (sub != null)
                  Text(sub, style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
              ],
            ),
          ),
          SaSwitch(
              value: value, onChanged: onChanged),
        ]),
      );

  Future<void> _message(Map<String, dynamic> g) async {
    final t = TextEditingController();
    final b = TextEditingController();
    var type = 'info';
    // Who gets it: only the people who run the club, or every member.
    var audience = 'management';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(L.t("Message to ${g['name'] ?? ''}", 'رسالة لـ ${g['name'] ?? ''}')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButton<String>(
              value: type,
              isExpanded: true,
              items: [
                DropdownMenuItem(value: 'info', child: Text(L.t('Info', 'معلومة'))),
                DropdownMenuItem(value: 'update', child: Text(L.t('Update', 'تحديث'))),
                DropdownMenuItem(value: 'warning', child: Text(L.t('Warning', 'تنبيه'))),
                DropdownMenuItem(value: 'alert', child: Text(L.t('Important', 'مهم'))),
              ],
              onChanged: (v) => setD(() => type = v ?? 'info'),
            ),
            DropdownButton<String>(
              value: audience,
              isExpanded: true,
              items: [
                DropdownMenuItem(
                    value: 'management',
                    child: Text(L.t('Owner and admins only', 'صاحب النادي والأدمن بس'))),
                DropdownMenuItem(
                    value: 'all',
                    child: Text(L.t('Everyone in the club', 'كل أعضاء النادي'))),
              ],
              onChanged: (v) => setD(() => audience = v ?? 'management'),
            ),
            TextField(controller: t, decoration: InputDecoration(labelText: L.t('Title', 'العنوان'))),
            TextField(
                controller: b,
                maxLines: 3,
                decoration: InputDecoration(labelText: L.t('Text', 'النص'))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Cancel', 'إلغاء'))),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('Send', 'ابعت'))),
          ],
        ),
      ),
    );
    if (ok != true || t.text.trim().isEmpty) return;
    // Through the broadcastToGym function, which writes the club's inbox
    // copy and a notification for each recipient — the notification is what
    // rings their phone. Writing from here reached the owner only, and
    // nobody at all when the club had no owner on file.
    try {
      final res = await ref
          .read(superAdminRepositoryProvider)
          .callFunction('broadcastToGym', {
        'gymId': _id,
        'title': t.text.trim(),
        'body': b.text.trim(),
        'type': type,
        'audience': audience,
      });
      if (mounted) AppSnackbar.auto(context, gymMessageOutcomeText(res));
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
    }
  }

  Future<void> _edit(Map<String, dynamic> g) async {
    final n = TextEditingController(text: g['name'] as String? ?? '');
    final c = TextEditingController(text: g['city'] as String? ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Edit club', 'تعديل النادي')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: n, decoration: InputDecoration(labelText: L.t('Name', 'الاسم'))),
          TextField(controller: c, decoration: InputDecoration(labelText: L.t('City', 'المدينة'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('Save', 'حفظ'))),
        ],
      ),
    );
    if ((ok ?? false) && n.text.trim().isNotEmpty) {
      await _run(() => SaActions.updateGym(
          _id, {'name': n.text.trim(), 'city': c.text.trim()}));
    }
  }
}
