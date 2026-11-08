part of '../super_admin_shell.dart';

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
            title: L.t('Kitchens', 'المطابخ'),
            subtitle: L.t('${list.length} kitchens', '${list.length} مطبخ'),
            trailing: IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: Ax.orange),
              icon: const Icon(Icons.add_rounded, color: Colors.white),
              tooltip: L.t('New kitchen', 'مطبخ جديد'),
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
                title: L.t('Kitchen activation requests', 'طلبات تفعيل المطابخ'),
                subtitle: L.t('Their details, hours, menu and acceptance — and the activation decision', 'بياناتهم، دوامهم، قائمتهم وموافقتهم — وقرار التفعيل'),
                badge: reviews,
                onTap: () => _push(context, const SaKitchenReviewListScreen()),
              ),
              SaTile(
                icon: Icons.report_rounded,
                color: Ax.danger,
                title: L.t('Order reports', 'بلاغات الطلبات'),
                subtitle: L.t("Orders the player says didn't arrive", 'طلبات اللاعب بيقول ما وصلت'),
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
                          'pending_setup' => L.t('Filling in details', 'بيعبّي بياناته'),
                          'pending_review' => L.t('Waiting for your activation', 'بانتظار تفعيلك'),
                          'rejected' => L.t('Sent back for changes', 'رجع للتعديل'),
                          _ => active ? L.t('Active', 'مفعّل') : L.t('Suspended', 'موقوف'),
                        },
                        L.t("Commission ${(v['commissionPercent'] as num?) ?? 0}%", 'عمولة ${(v['commissionPercent'] as num?) ?? 0}%'),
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
SaHero(title: L.t('More', 'المزيد'), subtitle: L.t('Tools and settings', 'الأدوات والإعدادات')),
Expanded(child: ListView(
      padding: EdgeInsets.zero,
      children: [
        
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 4.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Seeing and controlling everything — the oversight screens.
              SaSectionTitle(L.t('Oversight', 'اطلاع ورقابة')),
              SaCard(children: [
                SaTile(
                  icon: Icons.history_edu_rounded,
                  color: Ax.blueText,
                  title: L.t('Activity log', 'سجل الحركات'),
                  subtitle: L.t('Every change any admin, coach or you made — who, when and what', 'كل تعديل عمله أي أدمن أو مدرب أو إنت — مين ومتى وشو'),
                  onTap: () => _push(context, const SaAuditLogScreen()),
                ),
                SaTile(
                  icon: Icons.account_balance_rounded,
                  color: Ax.goodText,
                  title: L.t('Money and subscriptions', 'المال والاشتراكات'),
                  subtitle: L.t("Revenue for every club, debts, what's ending, the shop", 'إيرادات كل الأندية، الديون، اللي بتخلص، المتجر'),
                  onTap: () => _push(context, const SaFinanceScreen()),
                ),
                SaTile(
                  icon: Icons.chat_rounded,
                  title: L.t('Chats', 'المحادثات'),
                  subtitle: L.t('Coaches and players — read only, and every open is logged', 'مدربين ولاعبين — قراءة فقط، وكل فتح بينسجّل'),
                  onTap: () => _push(context, const SaChatsScreen()),
                ),
                SaTile(
                  icon: Icons.dynamic_feed_rounded,
                  title: L.t('Community', 'المجتمع'),
                  subtitle: L.t('Posts from every club, comments, challenges, Spot', 'منشورات كل الأندية، تعليقات، تحديات، Spot'),
                  onTap: () => _push(context, const SaCommunityScreen()),
                ),
                SaTile(
                  icon: Icons.smart_toy_rounded,
                  title: L.t('AI usage', 'استهلاك الذكاء الاصطناعي'),
                  subtitle: L.t('Who uses it and how much, and turning it off for someone', 'مين بيستعمله وقديش، وإيقافه لشخص'),
                  onTap: () => _push(context, const SaAiUsageScreen()),
                ),
                SaTile(
                  icon: Icons.tune_rounded,
                  color: Ax.orangeText,
                  title: L.t('App settings', 'إعدادات التطبيق'),
                  subtitle: L.t('Maintenance, forced update, platform switches', 'الصيانة، التحديث الإجباري، مفاتيح المنصة'),
                  onTap: () => _push(context, const SaAppSettingsScreen()),
                ),
              ]),
              SaSectionTitle(L.t('Communication', 'التواصل')),
              SaCard(children: [
                SaTile(
                  icon: Icons.forum_rounded,
                  title: L.t('Live support', 'الدعم المباشر'),
                  subtitle: L.t("Players' and admins' chats with you", 'محادثات اللاعبين والأدمن معك'),
                  color: Ax.blueText,
                  badge: c('support'),
                  onTap: () => _push(context, const SaSupportInboxScreen()),
                ),
                SaTile(
                  icon: Icons.support_agent_rounded,
                  title: L.t('Feedback and reports', 'الملاحظات والبلاغات'),
                  color: Ax.blueText,
                  badge: c('feedback') + c('reports'),
                  onTap: () => _push(context, const SuperAdminFeedbackScreen()),
                ),
                SaTile(
                  icon: Icons.campaign_rounded,
                  title: L.t('Broadcast', 'إشعار عام'),
                  color: Ax.orangeText,
                  onTap: () => showModalBottomSheet<void>(
                    context: context,
                    useSafeArea: true,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const SuperAdminBroadcastSheet(),
                  ),
                ),
                SaTile(
                  icon: Icons.outbox_rounded,
                  title: L.t('Sent messages', 'الرسائل المرسلة'),
                  onTap: () =>
                      _push(context, const SuperAdminSentMessagesScreen()),
                ),
              ]),
              SaSectionTitle(L.t('Accounts', 'الحسابات')),
              SaCard(children: [
                SaTile(
                  icon: Icons.lock_rounded,
                  title: L.t('Lock each account to one device', 'قفل الحساب على جهاز واحد'),
                  subtitle: (ref.watch(saDeviceLockProvider).asData?.value ?? false)
                      ? L.t('On for the whole app', 'شغّال لكل التطبيق')
                      : L.t('Off — no device binding', 'مطفّى — ما في ربط بالأجهزة'),
                  color: Ax.blueText,
                  trailing: SaSwitch(
                    value: ref.watch(saDeviceLockProvider).asData?.value ?? false,
                    onChanged: (v) => saSetDeviceLock(ref, v),
                  ),
                ),
                SaTile(
                  icon: Icons.workspace_premium_rounded,
                  title: L.t('PRO requests', 'طلبات PRO'),
                  color: Ax.orangeText,
                  badge: c('pro'),
                  onTap: () => _push(context, const SaProRequestsScreen()),
                ),
                SaTile(
                  icon: Icons.science_rounded,
                  title: L.t('Trial requests', 'طلبات التجربة'),
                  subtitle: L.t('NEXUS trial without a club — your approval only', 'تجربة NEXUS بدون نادي — موافقتك فقط'),
                  color: Ax.orangeText,
                  badge: c('trials'),
                  onTap: () => _push(context, const SaTrialRequestsScreen()),
                ),
                SaTile(
                  icon: Icons.phonelink_lock_rounded,
                  title: L.t('Device change requests', 'طلبات تغيير الجهاز'),
                  color: Ax.warn,
                  badge: c('devices'),
                  onTap: () =>
                      _push(context, const SuperAdminDeviceRequestsScreen()),
                ),
                SaTile(
                  icon: Icons.fact_check_rounded,
                  title: L.t('Approvals', 'الموافقات'),
                  onTap: () => _push(context, const SuperAdminConsentsScreen()),
                ),
                SaTile(
                  icon: Icons.emoji_events_rounded,
                  title: L.t('Recalculate trophies', 'إعادة حساب الكؤوس'),
                  subtitle: L.t("Every player's trophies from their history under the new rules", 'كؤوس كل اللاعبين من سجلّهم بالقواعد الجديدة'),
                  color: Ax.orangeText,
                  onTap: () => SaTrophyRecomputeSheet.show(context),
                ),
              ]),
              SaSectionTitle(L.t('Content', 'المحتوى')),
              SaCard(children: [
                SaTile(
                  icon: Icons.view_week_rounded,
                  title: L.t('Workout templates', 'قوالب التمارين'),
                  subtitle: L.t('Publish a template to every club or one club', 'انشر قالب لكل الأندية أو لنادي واحد'),
                  color: Ax.blueText,
                  onTap: () => _push(context, const SaTemplatesScreen()),
                ),
                SaTile(
                  icon: Icons.playlist_add_check_rounded,
                  title: L.t('Library suggestions', 'اقتراحات المكتبة'),
                  subtitle: L.t('Exercises and foods from players and coaches — nobody sees them before you approve', 'تمارين وأطعمة من اللاعبين والمدربين — ما بتظهر لحدا قبل موافقتك'),
                  color: Ax.goodText,
                  badge: c('library'),
                  onTap: () => _push(context, const SaLibrarySubmissionsScreen()),
                ),
                SaTile(
                  icon: Icons.menu_book_rounded,
                  title: L.t('Exercise library', 'مكتبة التمارين'),
                  subtitle: L.t('Arabic names, videos, search names', 'الأسماء بالعربي، الفيديوهات، أسماء البحث'),
                  color: Ax.orangeText,
                  onTap: () => _push(context, const SaLibraryScreen()),
                ),
                SaTile(
                  icon: Icons.verified_rounded,
                  title: L.t('Exercise review (coach)', 'مراجعة التمارين (مدرب)'),
                  subtitle: L.t('Joint function, skill, goal, alternatives, safety — the engine uses approved ones only', 'وظيفة المفصل، المهارة، الهدف، البدائل، السلامة — المحرك بيستعمل المعتمد بس'),
                  color: Ax.goodText,
                  onTap: () => _push(context, const SaExerciseReviewScreen()),
                ),
                SaTile(
                  icon: Icons.qr_code_scanner_rounded,
                  title: L.t('Machine library (NEXUS Scan)', 'مكتبة الأجهزة (NEXUS Scan)'),
                  subtitle: L.t('Machine types and their default instructions — clubs add their machines from them', 'أنواع الأجهزة وتعليماتها الافتراضية — الأندية بتضيف أجهزتها منها'),
                  color: Ax.orangeText,
                  onTap: () => _push(context, const SaMachineTypesScreen()),
                ),
              ]),
              SaSectionTitle(L.t('Money and shop', 'المال والمتجر')),
              SaCard(children: [
                SaTile(
                  icon: Icons.receipt_long_rounded,
                  title: L.t('Commission invoices', 'فواتير العمولة'),
                  onTap: () => _push(context, const SuperAdminInvoicesScreen()),
                ),
                SaTile(
                  icon: Icons.storefront_rounded,
                  title: L.t('NEXUS shop', 'متجر NEXUS'),
                  subtitle: L.t('Products', 'المنتجات'),
                  onTap: () => _push(context, const ShopProductsScreen()),
                ),
                SaTile(
                  icon: Icons.shopping_bag_rounded,
                  title: L.t('Shop orders', 'طلبات المتجر'),
                  onTap: () => _push(context, const SaShopOrdersScreen()),
                ),
              ]),
              SaSectionTitle(L.t('System', 'النظام')),
              SaCard(children: [
                SaTile(
                  icon: Icons.logout_rounded,
                  title: L.t('Sign out', 'تسجيل الخروج'),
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
