part of '../super_admin_shell.dart';

class _NavBar extends ConsumerWidget {
  const _NavBar({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = [
      (Icons.space_dashboard_rounded, L.t('Home', 'الرئيسية')),
      (Icons.apartment_rounded, L.t('Clubs', 'الأندية')),
      (Icons.people_alt_rounded, L.t('People', 'الأشخاص')),
      (Icons.restaurant_rounded, L.t('Kitchens', 'المطابخ')),
      (Icons.grid_view_rounded, L.t('More', 'المزيد')),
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
      ('feedback', Icons.support_agent_rounded, L.t('New feedback', 'ملاحظات جديدة'), Ax.blueText,
          () => _push(context, const SuperAdminFeedbackScreen())),
      ('reports', Icons.flag_rounded, L.t('Open reports', 'بلاغات مفتوحة'), Ax.danger,
          () => _push(context, const SuperAdminFeedbackScreen())),
      ('devices', Icons.phonelink_lock_rounded, L.t('Device change requests', 'طلبات تغيير جهاز'), Ax.warn,
          () => _push(context, const SuperAdminDeviceRequestsScreen())),
      ('support', Icons.forum_rounded, L.t('Live support messages', 'رسائل دعم مباشر'), Ax.blueText,
          () => _push(context, const SaSupportInboxScreen())),
      ('pro', Icons.workspace_premium_rounded, L.t('PRO requests', 'طلبات PRO'), Ax.orangeText,
          () => _push(context, const SaProRequestsScreen())),
      ('trials', Icons.science_rounded, L.t('Trial requests', 'طلبات التجربة'), Ax.orangeText,
          () => _push(context, const SaTrialRequestsScreen())),
      ('kitchenReview', Icons.fact_check_rounded, L.t('Kitchens waiting for activation', 'مطابخ بانتظار التفعيل'),
          Ax.orangeText, () => _push(context, const SaKitchenReviewListScreen())),
      ('library', Icons.playlist_add_check_rounded, L.t('Exercise and food suggestions', 'اقتراحات تمارين وأطعمة'),
          Ax.goodText, () => _push(context, const SaLibrarySubmissionsScreen())),
      ('disputes', Icons.report_problem_rounded, L.t('Kitchen order reports', 'بلاغات طلبات المطابخ'),
          Ax.danger, () => onGo(3)),
    ];
    final waiting = attention.where((a) => c(a.$1) > 0).toList();

    return Column(children: [
SaHero(
          title: L.t("Hi ${(me?.firstName ?? '').trim().isEmpty ? '' : me!.firstName}", 'أهلاً ${(me?.firstName ?? '').trim().isEmpty ? '' : me!.firstName}'),
          subtitle: L.t('The whole platform in one place', 'كل المنصة من مكان واحد'),
          child: Column(
            children: [
              Row(children: [
                SaHeroStat('${gyms.length}', L.t('clubs', 'نادي')),
                SizedBox(width: 2.w),
                SaHeroStat('$players', 'لاعب'),
                SizedBox(width: 2.w),
                SaHeroStat('$coaches', 'مدرب'),
              ]),
              SizedBox(height: 1.h),
              Row(children: [
                SaHeroStat('$activeSubs', 'اشتراك فعّال'),
                SizedBox(width: 2.w),
                SaHeroStat('${vendors.length}', L.t('kitchens', 'مطبخ')),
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
                  ? L.t('All clear ✅', 'كل شي تمام ✅')
                  : L.t('Needs your attention (${waiting.length})', 'بدها انتباهك (${waiting.length})')),
              if (waiting.isEmpty)
                Container(
                  padding: EdgeInsets.all(4.w),
                  decoration: Ax.card,
                  child: Text(
                    L.t('No feedback, reports or requests waiting.', 'ما في ملاحظات أو بلاغات أو طلبات بتستنى.'),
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
              SaSectionTitle(L.t('Platform', 'المنصة')),
              SaCard(children: [
                SaTile(
                  icon: Icons.admin_panel_settings_rounded,
                  title: L.t('Club owners and admins', 'أصحاب وأدمنية الأندية'),
                  subtitle: L.t('$owners accounts', '$owners حساب'),
                  color: Ax.orangeText,
                  onTap: () => onGo(2),
                ),
                SaTile(
                  icon: Icons.ac_unit_rounded,
                  title: L.t('Frozen subscriptions', 'اشتراكات مجمّدة'),
                  subtitle: L.t('$frozen players', '$frozen لاعب'),
                  color: Ax.blueText,
                  onTap: () => onGo(2),
                ),
                SaTile(
                  icon: Icons.campaign_rounded,
                  title: L.t('Broadcast', 'إشعار عام'),
                  subtitle: L.t('A message to every user or to one club', 'رسالة لكل المستخدمين أو لنادي'),
                  color: Ax.orangeText,
                  onTap: () => showModalBottomSheet<void>(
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
        label: Text(L.t('New club', 'نادي جديد'),
            style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w900)),
      ),
      body: Column(children: [
SaHero(
              title: L.t('Clubs', 'الأندية'),
              subtitle: L.t('${gymsAsync.asData?.value.length ?? 0} clubs', '${gymsAsync.asData?.value.length ?? 0} نادي'),
              trailing: TextButton.icon(
                onPressed: () => setState(() => _archived = !_archived),
                icon: Icon(
                    _archived ? Icons.apartment_rounded : Icons.archive_rounded,
                    color: Colors.white),
                label: Text(_archived ? L.t('Active', 'الفعّالة') : L.t('Archive', 'الأرشيف'),
                    style: const TextStyle(color: Colors.white)),
              ),
              child: SaSearchField(
                hint: _archived
                    ? L.t('Archived clubs — search', 'الأندية المؤرشفة — ابحث')
                    : L.t('Search by club name, city or code', 'ابحث باسم النادي أو المدينة أو الكود'),
                onChanged: (v) => debounceSetState(this, () => setState(() => _q = v.trim())),
              ),
            ),
Expanded(child: CustomScrollView(
        slivers: [
          if (gymsAsync.isLoading)
            const SliverFillRemaining(
              child: Center(child: CircularProgressIndicator(color: Ax.orange)),
            )
          else ...[
            if (!_archived)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
                sliver: SliverToBoxAdapter(
                  child: Container(
                    decoration: Ax.card,
                    child: SaTile(
                      icon: Icons.person_add_alt_1_rounded,
                      color: Ax.orangeText,
                      title: L.t('Add a player by club code', 'إضافة لاعب بكود النادي'),
                      subtitle: L.t('Type the code, confirm the club, then add', 'اكتب الكود، تأكد من النادي، وضيف'),
                      onTap: () => saAddPlayerByCode(context, ref),
                    ),
                  ),
                ),
              ),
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
                          L.t("Code ${g['gymCode'] ?? id}", 'كود ${g['gymCode'] ?? id}'),
                          L.t('${perGym[id] ?? 0} players', '${perGym[id] ?? 0} لاعب'),
                          if (!active) L.t('Suspended', 'موقوف'),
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

  static Map<String, String> get _roles => {
    'all': L.t('All', 'الكل'),
    'player': L.t('Players', 'لاعبين'),
    'coach': L.t('Coaches', 'مدربين'),
    'owner': L.t('Owners/admins', 'أصحاب/أدمن'),
    'vendor': L.t('Kitchens', 'مطابخ'),
    'frozen': L.t('Frozen', 'مجمّدين'),
    'pro': 'PRO',
    'trial': L.t('Trial', 'تجربة'),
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
            title: L.t('People', 'الأشخاص'),
            subtitle: L.t('${async.asData?.value.length ?? 0} accounts', '${async.asData?.value.length ?? 0} حساب'),
            child: SaSearchField(
              hint: L.t('Search by name, email or number', 'ابحث بالاسم أو الإيميل أو الرقم'),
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
            child: Text(L.t('${list.length} results', '${list.length} نتيجة'),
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
                        if (u['isFrozen'] == true) L.t('Frozen', 'مجمّد'),
                        if (u['isActive'] == false) L.t('Suspended', 'موقوف'),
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
