part of '../admin_notifications_view.dart';

extension _AdminNotificationsViewStateDraftChanged on _AdminNotificationsViewState {
  void _onDraftChanged() => _rebuild(() {});

  void _toggleGroup(String group) {
    _rebuild(() {
      if (_selectedGroups.contains(group)) {
        _selectedGroups.remove(group);
      } else {
        _selectedGroups.add(group);
      }
    });
  }

  Future<void> _send() async {
    if (_titleController.text.trim().isEmpty ||
        _bodyController.text.trim().isEmpty ||
        _selectedGroups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('notif_fill_all_fields'.tr(context))));
      return;
    }
    if (_selectedGroups.contains('specific') && _specificUsers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L.t('Pick at least one person from the search.', 'اختر شخصاً واحداً على الأقل من البحث.'))));
      return;
    }
    _rebuild(() => _isSending = true);
    try {
      final user = ref.read(currentUserModelProvider).asData?.value;
      if (user != null) {
        final gymId = user.gymId ?? '';
        final repo = ref.read(adminRepositoryProvider);

        // Atomic server-side broadcast (L1): the history doc + per-recipient
        // fan-out (with targeting resolved on the server) happen in one call,
        // so closing the app can't leave a half-delivered broadcast.
        final specificUids = _selectedGroups.contains('specific')
            ? _specificUsers
                .map((u) => u['uid'] ?? '')
                .where((id) => id.isNotEmpty)
                .toList()
            : <String>[];

        final sent = await repo.broadcastGymNotification(
          gymId: gymId,
          title: _titleController.text.trim(),
          body: _bodyController.text.trim(),
          type: _selectedType,
          targetGroups: _selectedGroups.toList(),
          specificUids: specificUids,
        );

        _titleController.clear();
        _bodyController.clear();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('notif_sent_count'.trP(context, {'n': sent}))));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('error_with_detail'.trP(context, {'e': e}))));
      }
    } finally {
      if (mounted) _rebuild(() => _isSending = false);
    }
  }

  Widget _buildTopbar(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                L.t('Notifications', 'الإشعارات'),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildComposer(String gymId) {
    final players = ref.watch(adminPlayersProvider(gymId)).asData?.value;
    final coaches = ref.watch(adminCoachesProvider(gymId)).asData?.value;
    final audience = _Audience.of(
        players ?? const [], coaches ?? const [], _specificUsers);
    final audienceLoaded = players != null && coaches != null;
    final total = audience.total(_selectedGroups);

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.all(4.w),
            child: Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: Hp.orangeBg,
                    borderRadius: NxRadius.mdAll,
                  ),
                  alignment: Alignment.center,
                  child: AppGlyph(PhosphorIconsDuotone.megaphone,
                      color: Hp.orangeText, size: 18.sp),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        L.t('Broadcast Message', 'رسالة جماعية'),
                        style: Hp.heading,
                      ),
                      SizedBox(height: 0.2.h),
                      Text(
                        L.t('Send push notifications instantly',
                            'أرسل إشعارات فورية'),
                        style: Hp.caption,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Hp.line, height: 1),
          Padding(
            padding: EdgeInsets.all(4.w),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildLabel(L.t('TO (RECIPIENTS)', 'إلى (المستلمون)')),
                Wrap(
                  spacing: 2.w,
                  runSpacing: 1.h,
                  children: [
                    _buildGroupChip('all_players',
                        L.t('All Players', 'كل اللاعبين'), audience),
                    _buildGroupChip(
                        'active', L.t('Active', 'النشطون'), audience),
                    _buildGroupChip('expiring',
                        L.t('Expiring Soon', 'ينتهي قريبًا'), audience),
                    _buildGroupChip('all_coaches',
                        L.t('All Coaches', 'كل المدربين'), audience),
                    _buildGroupChip(
                        'specific', L.t('Specific', 'محددين'), audience,
                        icon: PhosphorIconsDuotone.magnifyingGlass),
                  ],
                ),
                if (_selectedGroups.contains('specific')) ...[
                  SizedBox(height: 1.5.h),
                  _buildSpecificPicker(),
                ],
                SizedBox(height: 1.5.h),
                _buildAudienceSummary(total, audienceLoaded),
                SizedBox(height: 2.5.h),
                _buildLabel(L.t('MESSAGE TYPE', 'نوع الرسالة')),
                Wrap(
                  spacing: 2.w,
                  runSpacing: 1.h,
                  children: [
                    for (final id in _types.keys) _buildTypePill(id),
                  ],
                ),
                SizedBox(height: 2.5.h),
                _buildLabel(L.t('CONTENT', 'المحتوى')),
                TextField(
                  controller: _titleController,
                  maxLength: _titleMax,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  buildCounter: _buildCounter,
                  textInputAction: TextInputAction.next,
                  style: TextStyle(
                      fontSize: 14.sp,
                      color: Hp.ink,
                      fontWeight: FontWeight.w700),
                  decoration: _fieldDecoration(
                      L.t('Notification Title', 'عنوان الإشعار'),
                      icon: PhosphorIconsDuotone.textT),
                ),
                SizedBox(height: 0.5.h),
                TextField(
                  controller: _bodyController,
                  maxLength: _bodyMax,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  buildCounter: _buildCounter,
                  style: TextStyle(
                      fontSize: 13.5.sp, color: Hp.ink, height: 1.5),
                  minLines: 3,
                  maxLines: 5,
                  decoration: _fieldDecoration(
                      L.t('Write message...', 'اكتب الرسالة...')),
                ),
                SizedBox(height: 2.h),
                _buildLabel(L.t('PREVIEW', 'معاينة')),
                _buildPreview(),
                SizedBox(height: 2.5.h),
                _buildSendButton(total),
              ],
            ),
          )
        ],
      ),
    );
  }

  /// One line under the recipient chips saying how many people the current
  /// selection reaches, so the owner knows before pressing send.
  Widget _buildAudienceSummary(int total, bool loaded) {
    final none = loaded && total == 0;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.2.h),
      decoration: BoxDecoration(
        color: none ? Hp.warnBg : Hp.blueBg,
        borderRadius: NxRadius.mdAll,
      ),
      child: Row(
        children: [
          AppGlyph(
              none
                  ? PhosphorIconsDuotone.info
                  : PhosphorIconsDuotone.usersThree,
              size: 16.sp,
              color: none ? Hp.warn : Hp.blueText),
          SizedBox(width: 2.5.w),
          Expanded(
            child: !loaded
                ? Text(L.t('Counting recipients…', 'جاري حساب المستلمين…'),
                    style: Hp.caption)
                : none
                    ? Text(
                        L.t('Nobody in this selection yet',
                            'لا يوجد أحد ضمن هذا الاختيار'),
                        style: Hp.caption.copyWith(
                            color: Hp.warn, fontWeight: FontWeight.w700))
                    : Text.rich(
                        TextSpan(children: [
                          TextSpan(
                              text: L.t('Will reach ', 'سيصل الإشعار إلى ')),
                          TextSpan(
                            text: _people(total),
                            style: const TextStyle(
                                color: Hp.blueText,
                                fontWeight: FontWeight.w800),
                          ),
                        ]),
                        style: Hp.caption.copyWith(color: Hp.inkSoft),
                      ),
          ),
        ],
      ),
    );
  }

  /// "N people" with Arabic number agreement (شخص / شخصين / أشخاص).
  String _people(int n) {
    if (!L.isAr) return n == 1 ? '1 person' : '$n people';
    if (n == 1) return 'شخص واحد';
    if (n == 2) return 'شخصين';
    if (n <= 10) return '$n أشخاص';
    return '$n شخص';
  }

  InputDecoration _fieldDecoration(String hint, {DuoIcon? icon}) {
    OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
          borderRadius: NxRadius.mdAll,
          borderSide: BorderSide(color: c, width: w),
        );
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
          color: Hp.muted.withValues(alpha: 0.7),
          fontSize: 13.5.sp,
          fontWeight: FontWeight.w500),
      prefixIcon: icon == null
          ? null
          : AppGlyph(icon, color: Hp.muted, size: 17.sp),
      filled: true,
      fillColor: Hp.fill,
      contentPadding:
          EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.7.h),
      border: border(Hp.line, 1),
      enabledBorder: border(Hp.line, 1),
      focusedBorder: border(Hp.orange, 1.6),
      errorBorder: border(Hp.danger, 1.2),
      focusedErrorBorder: border(Hp.danger, 1.6),
    );
  }

  /// "12/60" under a field — a guide, not a wall: going over turns it red
  /// but the text is still sent as typed.
  Widget? _buildCounter(BuildContext context,
      {required int currentLength, required bool isFocused, int? maxLength}) {
    final over = maxLength != null && currentLength > maxLength;
    return Text(
      '$currentLength/$maxLength',
      style: TextStyle(
        fontSize: 11.sp,
        fontWeight: over ? FontWeight.w800 : FontWeight.w600,
        color: over ? Hp.danger : Hp.muted,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  /// How the notification will look on a phone, filled live from the fields.
  Widget _buildPreview() {
    final title = _titleController.text.trim();
    final body = _bodyController.text.trim();
    final type = _types[_selectedType] ?? _types['general']!;
    return Container(
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: NxRadius.lgAll,
        boxShadow: Hp.heroShadow,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: Hp.orange,
              borderRadius: NxRadius.mdAll,
            ),
            alignment: Alignment.center,
            child: AppGlyph(type.icon, color: Hp.onOrange, size: 16.sp),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('NEXUS',
                        style: TextStyle(
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: Hp.onHeroMuted)),
                    Text('  ·  ${type.label}',
                        style: TextStyle(
                            fontSize: 11.sp, color: Hp.onHeroMuted)),
                    const Spacer(),
                    Text(L.t('now', 'الآن'),
                        style: TextStyle(
                            fontSize: 11.sp, color: Hp.onHeroMuted)),
                  ],
                ),
                SizedBox(height: 0.5.h),
                Text(
                  title.isEmpty
                      ? L.t('Notification title', 'عنوان الإشعار')
                      : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: title.isEmpty
                        ? Colors.white.withValues(alpha: 0.45)
                        : Colors.white,
                  ),
                ),
                SizedBox(height: 0.3.h),
                Text(
                  body.isEmpty
                      ? L.t('Your message will appear here.',
                          'نص رسالتك سيظهر هنا.')
                      : body,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    height: 1.45,
                    color: body.isEmpty
                        ? Hp.onHeroMuted.withValues(alpha: 0.6)
                        : Hp.onHeroMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSendButton(int total) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: NxRadius.pillAll,
        boxShadow: _isSending ? null : Hp.orangeShadow,
      ),
      child: SizedBox(
        width: double.infinity,
        height: 6.5.h,
        child: ElevatedButton(
          onPressed: _isSending ? null : _send,
          style: ElevatedButton.styleFrom(
            backgroundColor: Hp.orange,
            disabledBackgroundColor: Hp.orange.withValues(alpha: 0.55),
            elevation: 0,
            shape: const StadiumBorder(),
          ),
          child: _isSending
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5, color: Hp.ink),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppGlyph(PhosphorIconsDuotone.paperPlaneRight, matchTextDirection: true,
                        size: 17.sp, color: Hp.onOrange),
                    SizedBox(width: 2.w),
                    Text(
                      L.t('Send Now', 'إرسال الآن'),
                      style: TextStyle(
                          fontSize: 15.5.sp,
                          fontWeight: FontWeight.w800,
                          // Navy: white on this orange is 2.8:1.
                          color: Hp.onOrange),
                    ),
                    if (total > 0) ...[
                      SizedBox(width: 2.w),
                      Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 2.2.w, vertical: 0.3.h),
                        decoration: BoxDecoration(
                          color: Hp.ink,
                          borderRadius: NxRadius.pillAll,
                        ),
                        child: Text(
                          '$total',
                          style: TextStyle(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildSpecificPicker() {
    final user = ref.read(currentUserModelProvider).asData?.value;
    final gymId = user?.gymId ?? '';
    final allPlayers = ref.watch(adminPlayersProvider(gymId)).asData?.value ?? [];
    final allCoaches = ref.watch(adminCoachesProvider(gymId)).asData?.value ?? [];

    final everyone = [
      ...allPlayers.map((p) => {
        'uid': p.uid,
        'name': '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim(),
        'role': 'player',
      }),
      ...allCoaches.map((c) => {
        'uid': c.uid,
        'name': '${c.firstName ?? ''} ${c.lastName ?? ''}'.trim(),
        'role': 'coach',
      }),
    ];

    final q = _searchQuery.toLowerCase();
    final filtered = q.isEmpty
        ? <Map<String, String>>[]
        : everyone
            .where((u) =>
                (u['name'] ?? '').toLowerCase().contains(q) &&
                !_specificUsers.any((s) => s['uid'] == u['uid']))
            .cast<Map<String, String>>()
            .take(8)
            .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Selected chips
        if (_specificUsers.isNotEmpty) ...[
          Wrap(
            spacing: 2.w,
            runSpacing: 0.8.h,
            children: _specificUsers.map((u) {
              return Container(
                padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.6.h),
                decoration: BoxDecoration(
                  color: Hp.orange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Hp.orange.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(u['name'] ?? '',
                        style: TextStyle(color: Hp.ink, fontSize: 12.sp, fontWeight: FontWeight.w600)),
                    SizedBox(width: 1.w),
                    Text('(${_AdminNotificationsViewState._roleLabel(u['role'])})',
                        style: TextStyle(color: Hp.muted, fontSize: 11.5.sp)),
                    SizedBox(width: 1.5.w),
                    GestureDetector(
                      onTap: () => _rebuild(() => _specificUsers.removeWhere((s) => s['uid'] == u['uid'])),
                      child: const AppGlyph(PhosphorIconsDuotone.x, color: Hp.muted, size: 14),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
          SizedBox(height: 1.h),
        ],

        // Search field
        TextField(
          controller: _searchCtrl,
          style: TextStyle(color: Hp.ink, fontSize: 12.sp),
          onChanged: (v) => debounceSetState(this, () => _rebuild(() => _searchQuery = v)),
          decoration: InputDecoration(
            hintText: L.t('Search by player or coach name...', 'ابحث باسم اللاعب أو الكوتش...'),
            hintStyle: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
            prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Hp.muted, size: 18),
            filled: true,
            fillColor: Hp.fill,
            contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.2.h),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(2.5.w),
              borderSide: BorderSide.none,
            ),
          ),
        ),

        // Results
        if (filtered.isNotEmpty) ...[
          SizedBox(height: 0.5.h),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(color: Hp.line),
            ),
            child: Column(
              children: filtered.asMap().entries.map((e) {
                final u = e.value;
                final isLast = e.key == filtered.length - 1;
                return GestureDetector(
                  onTap: () {
                    _rebuild(() {
                      _specificUsers.add(u);
                      _searchQuery = '';
                      _searchCtrl.clear();
                    });
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.2.h),
                    decoration: BoxDecoration(
                      border: isLast ? null : const Border(
                        bottom: BorderSide(color: Hp.line),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 8.w, height: 8.w,
                          decoration: BoxDecoration(
                            color: u['role'] == 'coach'
                                ? Hp.orange.withValues(alpha: 0.15)
                                : Hp.blue.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            (u['name']?.isNotEmpty ?? false) ? u['name']![0].toUpperCase() : '?',
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w700,
                              color: u['role'] == 'coach'
                                  ? Hp.orangeText
                                  : Hp.blueText,
                            ),
                          ),
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Text(u['name'] ?? '',
                              style: TextStyle(color: Hp.ink, fontSize: 12.5.sp, fontWeight: FontWeight.w600)),
                        ),
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.3.h),
                          decoration: BoxDecoration(
                            color: u['role'] == 'coach'
                                ? Hp.orange.withValues(alpha: 0.15)
                                : Hp.blue.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(_AdminNotificationsViewState._roleLabel(u['role']),
                              style: TextStyle(
                                color: u['role'] == 'coach'
                                    ? Hp.orangeText
                                    : Hp.blueText,
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w700,
                              )),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }
}
