import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../payment/super_admin_invoices_screen.dart';
import '../../data/super_admin_service.dart';
import '../screens/create_gym_screen.dart';
import '../screens/shop_products_screen.dart';
import '../screens/super_admin_consents_screen.dart';
import '../screens/super_admin_dashboard_screen.dart';
import '../screens/super_admin_device_requests_screen.dart';
import '../screens/super_admin_feedback_screen.dart';
import '../screens/super_admin_gym_detail_screen.dart';
import '../screens/super_admin_sent_messages_screen.dart';
import 'sa_ui.dart';

/// The Super Admin's home inside the app — the same reach as the web panel,
/// in the player's look. Five tabs: home, gyms, people, kitchens, more.
class SuperAdminShell extends ConsumerStatefulWidget {
  const SuperAdminShell({super.key});

  @override
  ConsumerState<SuperAdminShell> createState() => _SuperAdminShellState();
}

class _SuperAdminShellState extends ConsumerState<SuperAdminShell> {
  int _tab = 0;
  final _visited = <int>{0};

  void _go(int i) => setState(() {
    _tab = i;
    _visited.add(i);
  });

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      _HomeTab(onGo: _go),
      const _GymsTab(),
      const _PeopleTab(),
      const _KitchensTab(),
      const _MoreTab(),
    ];
    return Scaffold(
      backgroundColor: Ax.ground,
      body: IndexedStack(
        index: _tab,
        children: [
          for (var i = 0; i < pages.length; i++)
            _visited.contains(i) ? pages[i] : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: _NavBar(index: _tab, onTap: _go),
    );
  }
}

class _NavBar extends ConsumerWidget {
  const _NavBar({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = [
      (Icons.space_dashboard_rounded, 'الرئيسية'),
      (Icons.apartment_rounded, 'الأندية'),
      (Icons.people_alt_rounded, 'الأشخاص'),
      (Icons.restaurant_rounded, 'المطابخ'),
      (Icons.grid_view_rounded, 'المزيد'),
    ];
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Ax.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 0.8.h),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTap(i),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 3.5.w, vertical: 0.5.h),
                          decoration: BoxDecoration(
                            color: i == index ? Ax.orangeBg : Colors.transparent,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Icon(
                            items[i].$1,
                            size: 19.sp,
                            color: i == index ? Ax.orangeText : Ax.muted,
                          ),
                        ),
                        SizedBox(height: 0.3.h),
                        Text(
                          items[i].$2,
                          style: TextStyle(
                            fontSize: 11.sp,
                            fontWeight:
                                i == index ? FontWeight.w900 : FontWeight.w600,
                            color: i == index ? Ax.ink : Ax.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

void _push(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

// ── Home ─────────────────────────────────────────────────────────────────────

class _HomeTab extends ConsumerWidget {
  const _HomeTab({required this.onGo});
  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final users = ref.watch(saAllUsersProvider).asData?.value ?? const [];
    final gyms = ref.watch(allGymsStreamProvider).asData?.value ?? const [];
    final vendors = ref.watch(saVendorsProvider).asData?.value ?? const [];

    int role(String r) => users
        .where((u) => ((u['role'] as String?) ?? 'player').toLowerCase() == r)
        .length;
    final players = role('player');
    final coaches = role('coach');
    final owners = role('owner') + role('admin');
    final now = DateTime.now();
    final activeSubs = users.where((u) {
      final end = u['subscriptionEnd'];
      final d = end is DateTime ? end : (end as dynamic)?.toDate?.call();
      return d is DateTime && d.isAfter(now);
    }).length;
    final pro = users
        .where((u) => u['proFoodScan'] == true || u['proFormCheck'] == true)
        .length;
    final frozen = users.where((u) => u['isFrozen'] == true).length;

    int c(String k) => ref.watch(saCountProvider(k)).asData?.value ?? 0;
    final attention = [
      ('feedback', Icons.support_agent_rounded, 'ملاحظات جديدة', Ax.blueText,
          () => _push(context, const SuperAdminFeedbackScreen())),
      ('reports', Icons.flag_rounded, 'بلاغات مفتوحة', Ax.danger,
          () => _push(context, const SuperAdminFeedbackScreen())),
      ('devices', Icons.phonelink_lock_rounded, 'طلبات تغيير جهاز', Ax.warn,
          () => _push(context, const SuperAdminDeviceRequestsScreen())),
      ('pro', Icons.workspace_premium_rounded, 'طلبات PRO', Ax.orangeText,
          () => onGo(2)),
      ('disputes', Icons.report_problem_rounded, 'بلاغات طلبات المطابخ',
          Ax.danger, () => onGo(3)),
    ];
    final waiting = attention.where((a) => c(a.$1) > 0).toList();

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        SaHero(
          title: 'أهلاً ${(me?.firstName ?? '').trim().isEmpty ? '' : me!.firstName}',
          subtitle: 'كل المنصة من مكان واحد',
          child: Column(
            children: [
              Row(children: [
                SaHeroStat('${gyms.length}', 'نادي'),
                SizedBox(width: 2.w),
                SaHeroStat('$players', 'لاعب'),
                SizedBox(width: 2.w),
                SaHeroStat('$coaches', 'مدرب'),
              ]),
              SizedBox(height: 1.h),
              Row(children: [
                SaHeroStat('$activeSubs', 'اشتراك فعّال'),
                SizedBox(width: 2.w),
                SaHeroStat('${vendors.length}', 'مطبخ'),
                SizedBox(width: 2.w),
                SaHeroStat('$pro', 'PRO'),
              ]),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 4.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SaSectionTitle(waiting.isEmpty
                  ? 'كل شي تمام ✅'
                  : 'بدها انتباهك (${waiting.length})'),
              if (waiting.isEmpty)
                Container(
                  padding: EdgeInsets.all(4.w),
                  decoration: Ax.card,
                  child: Text(
                    'ما في ملاحظات أو بلاغات أو طلبات بتستنى.',
                    style: TextStyle(fontSize: 13.sp, color: Ax.muted),
                  ),
                )
              else
                SaCard(children: [
                  for (final a in waiting)
                    SaTile(
                      icon: a.$2,
                      title: a.$3,
                      color: a.$4,
                      badge: c(a.$1),
                      onTap: a.$5,
                    ),
                ]),
              const SaSectionTitle('المنصة'),
              SaCard(children: [
                SaTile(
                  icon: Icons.admin_panel_settings_rounded,
                  title: 'أصحاب وأدمنية الأندية',
                  subtitle: '$owners حساب',
                  color: Ax.orangeText,
                  onTap: () => onGo(2),
                ),
                SaTile(
                  icon: Icons.ac_unit_rounded,
                  title: 'اشتراكات مجمّدة',
                  subtitle: '$frozen لاعب',
                  color: Ax.blueText,
                  onTap: () => onGo(2),
                ),
                SaTile(
                  icon: Icons.campaign_rounded,
                  title: 'إشعار عام',
                  subtitle: 'رسالة لكل المستخدمين أو لنادي',
                  color: Ax.orangeText,
                  onTap: () => showModalBottomSheet(
                    context: context,
                    useSafeArea: true,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const SuperAdminBroadcastSheet(),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Gyms ─────────────────────────────────────────────────────────────────────

class _GymsTab extends ConsumerStatefulWidget {
  const _GymsTab();

  @override
  ConsumerState<_GymsTab> createState() => _GymsTabState();
}

class _GymsTabState extends ConsumerState<_GymsTab> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final gymsAsync = ref.watch(allGymsStreamProvider);
    final users = ref.watch(saAllUsersProvider).asData?.value ?? const [];
    final perGym = <String, int>{};
    for (final u in users) {
      final g = u['gymId'] as String?;
      if (g != null && ((u['role'] as String?) ?? 'player') == 'player') {
        perGym[g] = (perGym[g] ?? 0) + 1;
      }
    }
    final gyms = (gymsAsync.asData?.value ?? const <Map<String, dynamic>>[])
        .where((g) {
          if (_q.isEmpty) return true;
          final s = '${g['name'] ?? ''} ${g['city'] ?? ''} ${g['gymCode'] ?? g['id']}'
              .toLowerCase();
          return s.contains(_q.toLowerCase());
        })
        .toList();

    return Scaffold(
      backgroundColor: Ax.ground,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'sa_new_gym',
        backgroundColor: Ax.orange,
        foregroundColor: Ax.onOrange,
        onPressed: () => _push(context, const CreateGymScreen()),
        icon: const Icon(Icons.add_rounded),
        label: Text('نادي جديد',
            style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w900)),
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SaHero(
              title: 'الأندية',
              subtitle: '${gymsAsync.asData?.value.length ?? 0} نادي',
              child: SaSearchField(
                hint: 'ابحث باسم النادي أو المدينة أو الكود',
                onChanged: (v) => setState(() => _q = v.trim()),
              ),
            ),
          ),
          if (gymsAsync.isLoading)
            const SliverFillRemaining(
              child: Center(child: CircularProgressIndicator(color: Ax.orange)),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 12.h),
              sliver: SliverList.builder(
                itemCount: gyms.length,
                itemBuilder: (_, i) {
                  final g = gyms[i];
                  final id = g['id'] as String? ?? '';
                  final active = g['isActive'] as bool? ?? true;
                  return Padding(
                    padding: EdgeInsets.only(bottom: 1.2.h),
                    child: Container(
                      decoration: Ax.card,
                      child: SaTile(
                        icon: Icons.fitness_center_rounded,
                        color: active ? Ax.ink : Ax.danger,
                        title: g['name'] as String? ?? id,
                        subtitle: [
                          if ((g['city'] as String? ?? '').isNotEmpty) g['city'],
                          'كود ${g['gymCode'] ?? id}',
                          '${perGym[id] ?? 0} لاعب',
                          if (!active) 'موقوف',
                        ].join(' · '),
                        onTap: () =>
                            _push(context, SuperAdminGymDetailScreen(gym: g)),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

// ── People ───────────────────────────────────────────────────────────────────

class _PeopleTab extends ConsumerStatefulWidget {
  const _PeopleTab();

  @override
  ConsumerState<_PeopleTab> createState() => _PeopleTabState();
}

class _PeopleTabState extends ConsumerState<_PeopleTab> {
  String _q = '';
  String _role = 'all';

  static const _roles = {
    'all': 'الكل',
    'player': 'لاعبين',
    'coach': 'مدربين',
    'owner': 'أصحاب/أدمن',
    'vendor': 'مطابخ',
    'frozen': 'مجمّدين',
    'pro': 'PRO',
  };

  bool _match(Map<String, dynamic> u) {
    final r = ((u['role'] as String?) ?? 'player').toLowerCase();
    switch (_role) {
      case 'player':
        if (r != 'player') return false;
      case 'coach':
        if (r != 'coach') return false;
      case 'owner':
        if (!{'owner', 'admin', 'gym_admin'}.contains(r)) return false;
      case 'vendor':
        if (r != 'vendor') return false;
      case 'frozen':
        if (u['isFrozen'] != true) return false;
      case 'pro':
        if (u['proFoodScan'] != true && u['proFormCheck'] != true) return false;
    }
    if (_q.isEmpty) return true;
    final s = '${saUserName(u)} ${u['email'] ?? ''} ${u['phone'] ?? ''}'
        .toLowerCase();
    return s.contains(_q.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(saAllUsersProvider);
    final gyms = ref.watch(allGymsStreamProvider).asData?.value ?? const [];
    final gymName = {
      for (final g in gyms) g['id'] as String? ?? '': g['name'] as String? ?? '',
    };
    final list = (async.asData?.value ?? const <Map<String, dynamic>>[])
        .where(_match)
        .toList()
      ..sort((a, b) => saUserName(a).compareTo(saUserName(b)));

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SaHero(
            title: 'الأشخاص',
            subtitle: '${async.asData?.value.length ?? 0} حساب',
            child: SaSearchField(
              hint: 'ابحث بالاسم أو الإيميل أو الرقم',
              onChanged: (v) => setState(() => _q = v.trim()),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 6.h,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(4.w, 1.4.h, 4.w, 0),
              children: [
                for (final e in _roles.entries)
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: 2.w),
                    child: GestureDetector(
                      onTap: () => setState(() => _role = e.key),
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 3.5.w),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _role == e.key ? Ax.ink : Colors.white,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: Ax.line),
                        ),
                        child: Text(
                          e.value,
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w800,
                            color: _role == e.key ? Colors.white : Ax.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(5.w, 1.4.h, 5.w, 0.6.h),
            child: Text('${list.length} نتيجة',
                style: TextStyle(fontSize: 12.sp, color: Ax.muted)),
          ),
        ),
        if (async.isLoading)
          const SliverFillRemaining(
            child: Center(child: CircularProgressIndicator(color: Ax.orange)),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 4.h),
            sliver: SliverList.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final u = list[i];
                final role = u['role'] as String?;
                final gym = gymName[u['gymId'] as String? ?? ''] ?? '';
                return Padding(
                  padding: EdgeInsets.only(bottom: 1.h),
                  child: Container(
                    decoration: Ax.card,
                    child: SaTile(
                      icon: Icons.person_rounded,
                      color: saRoleColor(role),
                      title: saUserName(u),
                      subtitle: [
                        saRoleLabel(role),
                        if (gym.isNotEmpty) gym,
                        if (u['isFrozen'] == true) 'مجمّد',
                        if (u['isActive'] == false) 'موقوف',
                      ].join(' · '),
                      onTap: () => _showUser(context, u, gym),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  /// Phase 1: who they are. Full control (edit, freeze, PRO, device…) comes
  /// in the user page of phase 2.
  void _showUser(BuildContext context, Map<String, dynamic> u, String gym) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (_) => Padding(
        padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 4.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(saUserName(u),
                style: TextStyle(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.ink)),
            SizedBox(height: 0.8.h),
            Wrap(spacing: 2.w, runSpacing: 0.6.h, children: [
              SaPill(saRoleLabel(u['role'] as String?),
                  color: saRoleColor(u['role'] as String?)),
              if (gym.isNotEmpty) SaPill(gym, color: Ax.inkSoft),
              if (u['isFrozen'] == true) const SaPill('مجمّد', color: Ax.blueText),
              if (u['proFoodScan'] == true || u['proFormCheck'] == true)
                const SaPill('PRO', color: Ax.orangeText),
            ]),
            SizedBox(height: 1.6.h),
            for (final (k, v) in [
              ('الإيميل', u['email']),
              ('الهاتف', u['phone']),
              ('الاشتراك', u['subscriptionPlan']),
              ('المتبقّي', u['amountRemaining']),
            ])
              if (v != null && '$v'.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(bottom: 0.6.h),
                  child: Row(children: [
                    SizedBox(
                      width: 22.w,
                      child: Text(k,
                          style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
                    ),
                    Expanded(
                      child: Text('⁦$v⁩',
                          style: TextStyle(fontSize: 13.5.sp, color: Ax.ink)),
                    ),
                  ]),
                ),
          ],
        ),
      ),
    );
  }
}

// ── Kitchens ─────────────────────────────────────────────────────────────────

class _KitchensTab extends ConsumerWidget {
  const _KitchensTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(saVendorsProvider);
    final disputes = ref.watch(saCountProvider('disputes')).asData?.value ?? 0;
    final list = async.asData?.value ?? const <Map<String, dynamic>>[];
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SaHero(
            title: 'المطابخ',
            subtitle: disputes > 0
                ? '${list.length} مطبخ · $disputes بلاغ على طلبات'
                : '${list.length} مطبخ',
          ),
        ),
        if (async.isLoading)
          const SliverFillRemaining(
            child: Center(child: CircularProgressIndicator(color: Ax.orange)),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 4.h),
            sliver: SliverList.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final v = list[i];
                final active = v['isActive'] as bool? ?? true;
                final count = (v['ratingCount'] as num?)?.toInt() ?? 0;
                final sum = (v['ratingSum'] as num?)?.toDouble() ?? 0;
                final rating = count == 0 ? null : sum / count;
                return Padding(
                  padding: EdgeInsets.only(bottom: 1.2.h),
                  child: Container(
                    decoration: Ax.card,
                    child: SaTile(
                      icon: Icons.restaurant_menu_rounded,
                      color: active ? Ax.goodText : Ax.danger,
                      title: v['name'] as String? ?? '—',
                      subtitle: [
                        active ? 'مفعّل' : 'موقوف',
                        'عمولة ${(v['commissionPercent'] as num?) ?? 0}%',
                        if (rating != null) '⭐ ${rating.toStringAsFixed(1)} ($count)',
                      ].join(' · '),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

// ── More ─────────────────────────────────────────────────────────────────────

class _MoreTab extends ConsumerWidget {
  const _MoreTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    int c(String k) => ref.watch(saCountProvider(k)).asData?.value ?? 0;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        const SaHero(title: 'المزيد', subtitle: 'الأدوات والإعدادات'),
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 4.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SaSectionTitle('التواصل'),
              SaCard(children: [
                SaTile(
                  icon: Icons.support_agent_rounded,
                  title: 'الملاحظات والبلاغات',
                  color: Ax.blueText,
                  badge: c('feedback') + c('reports'),
                  onTap: () => _push(context, const SuperAdminFeedbackScreen()),
                ),
                SaTile(
                  icon: Icons.campaign_rounded,
                  title: 'إشعار عام',
                  color: Ax.orangeText,
                  onTap: () => showModalBottomSheet(
                    context: context,
                    useSafeArea: true,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const SuperAdminBroadcastSheet(),
                  ),
                ),
                SaTile(
                  icon: Icons.outbox_rounded,
                  title: 'الرسائل المرسلة',
                  onTap: () =>
                      _push(context, const SuperAdminSentMessagesScreen()),
                ),
              ]),
              const SaSectionTitle('الحسابات'),
              SaCard(children: [
                SaTile(
                  icon: Icons.phonelink_lock_rounded,
                  title: 'طلبات تغيير الجهاز',
                  color: Ax.warn,
                  badge: c('devices'),
                  onTap: () =>
                      _push(context, const SuperAdminDeviceRequestsScreen()),
                ),
                SaTile(
                  icon: Icons.fact_check_rounded,
                  title: 'الموافقات',
                  onTap: () => _push(context, const SuperAdminConsentsScreen()),
                ),
              ]),
              const SaSectionTitle('المال والمتجر'),
              SaCard(children: [
                SaTile(
                  icon: Icons.receipt_long_rounded,
                  title: 'فواتير العمولة',
                  onTap: () => _push(context, const SuperAdminInvoicesScreen()),
                ),
                SaTile(
                  icon: Icons.storefront_rounded,
                  title: 'متجر NEXUS',
                  onTap: () => _push(context, const ShopProductsScreen()),
                ),
              ]),
              const SaSectionTitle('النظام'),
              SaCard(children: [
                SaTile(
                  icon: Icons.history_rounded,
                  title: 'اللوحة القديمة',
                  subtitle: 'لحد ما تكمل كل الأقسام الجديدة',
                  onTap: () => _push(context, const SuperAdminDashboardScreen()),
                ),
                SaTile(
                  icon: Icons.logout_rounded,
                  title: 'تسجيل الخروج',
                  color: Ax.danger,
                  onTap: () => ref.read(authRepositoryProvider).signOut(),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}
