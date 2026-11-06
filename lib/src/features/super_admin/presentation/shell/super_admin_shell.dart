import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../machines/presentation/sa_machine_types_screen.dart';
import '../../../payment/super_admin_invoices_screen.dart';
import '../oversight/sa_ai_usage_screen.dart';
import '../oversight/sa_app_settings_screen.dart';
import '../oversight/sa_audit_log_screen.dart';
import '../oversight/sa_chats_screen.dart';
import '../oversight/sa_community_screen.dart';
import '../oversight/sa_finance_screen.dart';
import '../oversight/sa_home_insights.dart';
import '../oversight/sa_shop_orders_screen.dart';
import '../screens/create_gym_screen.dart';
import '../screens/shop_products_screen.dart';
import '../screens/super_admin_consents_screen.dart';
import '../screens/super_admin_dashboard_screen.dart';
import '../screens/super_admin_device_requests_screen.dart';
import '../screens/super_admin_feedback_screen.dart';
import '../screens/super_admin_sent_messages_screen.dart';
import 'sa_content_screens.dart';
import 'sa_exercise_review_screen.dart';
import 'sa_gym_screen.dart';
import 'sa_kitchen_review_screen.dart';
import 'sa_kitchen_screen.dart';
import 'sa_library_submissions_screen.dart';
import 'sa_pro_requests_screen.dart';
import 'sa_support_screens.dart';
import 'sa_trial_requests_screen.dart';
import 'sa_trophy_recompute_sheet.dart';
import 'sa_ui.dart';
import 'sa_user_screen.dart';

/// The Super Admin's home inside the app — the same reach as the web panel,
/// in the player's look. Five tabs: home, gyms, people, kitchens, more.
class SuperAdminShell extends ConsumerStatefulWidget {
  const SuperAdminShell({super.key, this.linkOpen, this.linkId});

  /// From a tapped notification (`/super_admin?open=…&id=…`, see
  /// notification_links.dart): the inbox to open on top of the shell, and
  /// for support, which conversation.
  final String? linkOpen;
  final String? linkId;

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
  void initState() {
    super.initState();
    _followLink();
  }

  @override
  void didUpdateWidget(covariant SuperAdminShell old) {
    super.didUpdateWidget(old);
    if (widget.linkOpen != old.linkOpen || widget.linkId != old.linkId) {
      _followLink();
    }
  }

  /// Opens the inbox a notification is about — the new suggestion, the
  /// support message, the device request — instead of leaving the super
  /// admin on the home tab to find it.
  void _followLink() {
    final id = (widget.linkId ?? '').trim();
    final Widget? page = switch (widget.linkOpen) {
      'feedback' => const SuperAdminFeedbackScreen(),
      'support' => id.isEmpty
          ? const SaSupportInboxScreen()
          : SaSupportChatScreen(ticketId: id),
      'devices' => const SuperAdminDeviceRequestsScreen(),
      'pro' => const SaProRequestsScreen(),
      'trials' => const SaTrialRequestsScreen(),
      'kitchens' => const SaKitchenReviewListScreen(),
      'library' => const SaLibrarySubmissionsScreen(),
      _ => null,
    };
    if (page == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Plain URL again, so the same kind of notification opens next time.
      GoRouter.of(context).go('/super_admin');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _push(context, page);
      });
    });
  }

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
                            fontSize: 13.5.sp,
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
    final gyms = ref.watch(saGymsProvider).asData?.value ?? const [];
    final vendors = ref.watch(saVendorsProvider).asData?.value ?? const [];

    int role(String r) => users
        .where((u) => ((u['role'] as String?) ?? 'player').toLowerCase() == r)
        .length;
    final players = role('player');
    final coaches = role('coach');
    final owners = role('owner') + role('admin');
    final now = DateTime.now();
    final activeSubs = users.where((u) {
      final d = saDate(u['subscriptionEnd']);
      return d != null && d.isAfter(now);
    }).length;
    final pro = users
        .where((u) =>
            u['proFoodScan'] == true ||
            u['proFormCheck'] == true ||
            u['proAiCoachPlan'] == true)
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
      ('support', Icons.forum_rounded, 'رسائل دعم مباشر', Ax.blueText,
          () => _push(context, const SaSupportInboxScreen())),
      ('pro', Icons.workspace_premium_rounded, 'طلبات PRO', Ax.orangeText,
          () => _push(context, const SaProRequestsScreen())),
      ('trials', Icons.science_rounded, 'طلبات التجربة', Ax.orangeText,
          () => _push(context, const SaTrialRequestsScreen())),
      ('kitchenReview', Icons.fact_check_rounded, 'مطابخ بانتظار التفعيل',
          Ax.orangeText, () => _push(context, const SaKitchenReviewListScreen())),
      ('library', Icons.playlist_add_check_rounded, 'اقتراحات تمارين وأطعمة',
          Ax.goodText, () => _push(context, const SaLibrarySubmissionsScreen())),
      ('disputes', Icons.report_problem_rounded, 'بلاغات طلبات المطابخ',
          Ax.danger, () => onGo(3)),
    ];
    final waiting = attention.where((a) => c(a.$1) > 0).toList();

    return Column(children: [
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
Expanded(child: ListView(
      padding: EdgeInsets.zero,
      children: [
        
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
                    style: TextStyle(fontSize: 14.5.sp, color: Ax.muted),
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
              const SaHomeInsights(),
            ],
          ),
        ),
      ],
    )),
]);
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
  bool _archived = false;

  @override
  Widget build(BuildContext context) {
    final gymsAsync = ref.watch(saGymsProvider);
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
          // Archived gyms live behind their own switch, out of the way.
          if ((g['archived'] == true) != _archived) return false;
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
            style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w900)),
      ),
      body: Column(children: [
SaHero(
              title: 'الأندية',
              subtitle: '${gymsAsync.asData?.value.length ?? 0} نادي',
              trailing: TextButton.icon(
                onPressed: () => setState(() => _archived = !_archived),
                icon: Icon(
                    _archived ? Icons.apartment_rounded : Icons.archive_rounded,
                    color: Colors.white),
                label: Text(_archived ? 'الفعّالة' : 'الأرشيف',
                    style: const TextStyle(color: Colors.white)),
              ),
              child: SaSearchField(
                hint: _archived
                    ? 'الأندية المؤرشفة — ابحث'
                    : 'ابحث باسم النادي أو المدينة أو الكود',
                onChanged: (v) => debounceSetState(this, () => setState(() => _q = v.trim())),
              ),
            ),
Expanded(child: CustomScrollView(
        slivers: [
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
                        // The diagonal dumbbell read as two arrows at this
                        // size; a building matches the الأندية tab icon.
                        icon: Icons.apartment_rounded,
                        color: active ? Ax.orangeText : Ax.danger,
                        title: g['name'] as String? ?? id,
                        subtitle: [
                          if ((g['city'] as String? ?? '').isNotEmpty) g['city'],
                          'كود ${g['gymCode'] ?? id}',
                          '${perGym[id] ?? 0} لاعب',
                          if (!active) 'موقوف',
                        ].join(' · '),
                        onTap: () =>
                            _push(context, SaGymScreen(gymId: id)),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      )),
]),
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
    'trial': 'تجربة',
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
      case 'trial':
        if (u['accountType'] != 'trial') return false;
      case 'pro':
        if (u['proFoodScan'] != true &&
            u['proFormCheck'] != true &&
            u['proAiCoachPlan'] != true) {
          return false;
        }
    }
    if (_q.isEmpty) return true;
    final s = '${saUserName(u)} ${u['email'] ?? ''} ${u['phone'] ?? ''}'
        .toLowerCase();
    return s.contains(_q.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(saAllUsersProvider);
    final gyms = ref.watch(saGymsProvider).asData?.value ?? const [];
    final gymName = {
      for (final g in gyms) g['id'] as String? ?? '': g['name'] as String? ?? '',
    };
    final list = (async.asData?.value ?? const <Map<String, dynamic>>[])
        .where(_match)
        .toList()
      ..sort((a, b) => saUserName(a).compareTo(saUserName(b)));

    return Column(children: [
SaHero(
            title: 'الأشخاص',
            subtitle: '${async.asData?.value.length ?? 0} حساب',
            child: SaSearchField(
              hint: 'ابحث بالاسم أو الإيميل أو الرقم',
              onChanged: (v) => debounceSetState(this, () => setState(() => _q = v.trim())),
            ),
          ),
Expanded(child: CustomScrollView(
      slivers: [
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
                            fontSize: 14.sp,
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
                style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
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
                      onTap: () => _push(context, SaUserScreen(uid: u['uid'] as String)),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    )),
]);
  }
}

// ── Kitchens ─────────────────────────────────────────────────────────────────

class _KitchensTab extends ConsumerWidget {
  const _KitchensTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(saVendorsProvider);
    final disputes = ref.watch(saCountProvider('disputes')).asData?.value ?? 0;
    final reviews = ref.watch(saCountProvider('kitchenReview')).asData?.value ?? 0;
    final list = async.asData?.value ?? const <Map<String, dynamic>>[];
    return Column(children: [
SaHero(
            title: 'المطابخ',
            subtitle: '${list.length} مطبخ',
            trailing: IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: Ax.orange),
              icon: const Icon(Icons.add_rounded, color: Colors.white),
              tooltip: 'مطبخ جديد',
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                useSafeArea: true,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => const SaNewKitchenSheet(),
              ),
            ),
          ),
Expanded(child: CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
          sliver: SliverToBoxAdapter(
            child: SaCard(children: [
              SaTile(
                icon: Icons.fact_check_rounded,
                color: Ax.orangeText,
                title: 'طلبات تفعيل المطابخ',
                subtitle: 'بياناتهم، دوامهم، قائمتهم وموافقتهم — وقرار التفعيل',
                badge: reviews,
                onTap: () => _push(context, const SaKitchenReviewListScreen()),
              ),
              SaTile(
                icon: Icons.report_rounded,
                color: Ax.danger,
                title: 'بلاغات الطلبات',
                subtitle: 'طلبات اللاعب بيقول ما وصلت',
                badge: disputes,
                onTap: () => _push(context, const SaDisputesScreen()),
              ),
            ]),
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
                final status = v['status'] as String? ?? '';
                final count = (v['ratingCount'] as num?)?.toInt() ?? 0;
                final sum = (v['ratingSum'] as num?)?.toDouble() ?? 0;
                final rating = count == 0 ? null : sum / count;
                return Padding(
                  padding: EdgeInsets.only(bottom: 1.2.h),
                  child: Container(
                    decoration: Ax.card,
                    child: SaTile(
                      icon: Icons.restaurant_menu_rounded,
                      color: status == 'pending_review'
                          ? Ax.orangeText
                          : (active ? Ax.goodText : Ax.danger),
                      badge: status == 'pending_review' ? 1 : null,
                      onTap: () => _push(
                          context, SaKitchenScreen(vendorId: v['id'] as String)),
                      title: v['name'] as String? ?? '—',
                      subtitle: [
                        switch (status) {
                          'pending_setup' => 'بيعبّي بياناته',
                          'pending_review' => 'بانتظار تفعيلك',
                          'rejected' => 'رجع للتعديل',
                          _ => active ? 'مفعّل' : 'موقوف',
                        },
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
    )),
]);
  }
}

// ── More ─────────────────────────────────────────────────────────────────────

class _MoreTab extends ConsumerWidget {
  const _MoreTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    int c(String k) => ref.watch(saCountProvider(k)).asData?.value ?? 0;
    return Column(children: [
const SaHero(title: 'المزيد', subtitle: 'الأدوات والإعدادات'),
Expanded(child: ListView(
      padding: EdgeInsets.zero,
      children: [
        
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 4.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Seeing and controlling everything — the oversight screens.
              const SaSectionTitle('اطلاع ورقابة'),
              SaCard(children: [
                SaTile(
                  icon: Icons.history_edu_rounded,
                  color: Ax.blueText,
                  title: 'سجل الحركات',
                  subtitle: 'كل تعديل عمله أي أدمن أو مدرب أو إنت — مين ومتى وشو',
                  onTap: () => _push(context, const SaAuditLogScreen()),
                ),
                SaTile(
                  icon: Icons.account_balance_rounded,
                  color: Ax.goodText,
                  title: 'المال والاشتراكات',
                  subtitle: 'إيرادات كل الأندية، الديون، اللي بتخلص، المتجر',
                  onTap: () => _push(context, const SaFinanceScreen()),
                ),
                SaTile(
                  icon: Icons.chat_rounded,
                  title: 'المحادثات',
                  subtitle: 'مدربين ولاعبين — قراءة فقط، وكل فتح بينسجّل',
                  onTap: () => _push(context, const SaChatsScreen()),
                ),
                SaTile(
                  icon: Icons.dynamic_feed_rounded,
                  title: 'المجتمع',
                  subtitle: 'منشورات كل الأندية، تعليقات، تحديات، Spot',
                  onTap: () => _push(context, const SaCommunityScreen()),
                ),
                SaTile(
                  icon: Icons.smart_toy_rounded,
                  title: 'استهلاك الذكاء الاصطناعي',
                  subtitle: 'مين بيستعمله وقديش، وإيقافه لشخص',
                  onTap: () => _push(context, const SaAiUsageScreen()),
                ),
                SaTile(
                  icon: Icons.tune_rounded,
                  color: Ax.orangeText,
                  title: 'إعدادات التطبيق',
                  subtitle: 'الصيانة، التحديث الإجباري، مفاتيح المنصة',
                  onTap: () => _push(context, const SaAppSettingsScreen()),
                ),
              ]),
              const SaSectionTitle('التواصل'),
              SaCard(children: [
                SaTile(
                  icon: Icons.forum_rounded,
                  title: 'الدعم المباشر',
                  subtitle: 'محادثات اللاعبين والأدمن معك',
                  color: Ax.blueText,
                  badge: c('support'),
                  onTap: () => _push(context, const SaSupportInboxScreen()),
                ),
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
                  icon: Icons.lock_rounded,
                  title: 'قفل الحساب على جهاز واحد',
                  subtitle: (ref.watch(saDeviceLockProvider).asData?.value ?? false)
                      ? 'شغّال لكل التطبيق'
                      : 'مطفّى — ما في ربط بالأجهزة',
                  color: Ax.blueText,
                  trailing: SaSwitch(
                    value: ref.watch(saDeviceLockProvider).asData?.value ?? false,
                    onChanged: (v) => saSetDeviceLock(v),
                  ),
                ),
                SaTile(
                  icon: Icons.workspace_premium_rounded,
                  title: 'طلبات PRO',
                  color: Ax.orangeText,
                  badge: c('pro'),
                  onTap: () => _push(context, const SaProRequestsScreen()),
                ),
                SaTile(
                  icon: Icons.science_rounded,
                  title: 'طلبات التجربة',
                  subtitle: 'تجربة NEXUS بدون نادي — موافقتك فقط',
                  color: Ax.orangeText,
                  badge: c('trials'),
                  onTap: () => _push(context, const SaTrialRequestsScreen()),
                ),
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
                SaTile(
                  icon: Icons.emoji_events_rounded,
                  title: 'إعادة حساب الكؤوس',
                  subtitle: 'كؤوس كل اللاعبين من سجلّهم بالقواعد الجديدة',
                  color: Ax.orangeText,
                  onTap: () => SaTrophyRecomputeSheet.show(context),
                ),
              ]),
              const SaSectionTitle('المحتوى'),
              SaCard(children: [
                SaTile(
                  icon: Icons.view_week_rounded,
                  title: 'قوالب التمارين',
                  subtitle: 'انشر قالب لكل الأندية أو لنادي واحد',
                  color: Ax.blueText,
                  onTap: () => _push(context, const SaTemplatesScreen()),
                ),
                SaTile(
                  icon: Icons.playlist_add_check_rounded,
                  title: 'اقتراحات المكتبة',
                  subtitle: 'تمارين وأطعمة من اللاعبين والمدربين — ما بتظهر لحدا قبل موافقتك',
                  color: Ax.goodText,
                  badge: c('library'),
                  onTap: () => _push(context, const SaLibrarySubmissionsScreen()),
                ),
                SaTile(
                  icon: Icons.menu_book_rounded,
                  title: 'مكتبة التمارين',
                  subtitle: 'الأسماء بالعربي، الفيديوهات، أسماء البحث',
                  color: Ax.orangeText,
                  onTap: () => _push(context, const SaLibraryScreen()),
                ),
                SaTile(
                  icon: Icons.verified_rounded,
                  title: 'مراجعة التمارين (مدرب)',
                  subtitle: 'وظيفة المفصل، المهارة، الهدف، البدائل، السلامة — المحرك بيستعمل المعتمد بس',
                  color: Ax.goodText,
                  onTap: () => _push(context, const SaExerciseReviewScreen()),
                ),
                SaTile(
                  icon: Icons.qr_code_scanner_rounded,
                  title: 'مكتبة الأجهزة (NEXUS Scan)',
                  subtitle: 'أنواع الأجهزة وتعليماتها الافتراضية — الأندية بتضيف أجهزتها منها',
                  color: Ax.orangeText,
                  onTap: () => _push(context, const SaMachineTypesScreen()),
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
                  subtitle: 'المنتجات',
                  onTap: () => _push(context, const ShopProductsScreen()),
                ),
                SaTile(
                  icon: Icons.shopping_bag_rounded,
                  title: 'طلبات المتجر',
                  onTap: () => _push(context, const SaShopOrdersScreen()),
                ),
              ]),
              const SaSectionTitle('النظام'),
              SaCard(children: [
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
    )),
]);
  }
}
