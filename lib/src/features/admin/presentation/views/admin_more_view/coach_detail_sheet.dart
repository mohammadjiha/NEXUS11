part of '../admin_more_view.dart';

class _CoachDetailSheet extends ConsumerStatefulWidget {
  final UserModel coach;
  final List<UserModel> assignedPlayers;
  final List<UserModel> allPlayers;
  final String gymId;
  final AdminRepository adminRepo;
  final VoidCallback onRefresh;

  const _CoachDetailSheet({
    required this.coach,
    required this.assignedPlayers,
    required this.allPlayers,
    required this.gymId,
    required this.adminRepo,
    required this.onRefresh,
  });

  @override
  ConsumerState<_CoachDetailSheet> createState() => _CoachDetailSheetState();
}

class _CoachDetailSheetState extends ConsumerState<_CoachDetailSheet> {
  bool _loading = false;
  int _tab = 0; // 0=info, 1=players

  String get _name =>
      '${widget.coach.firstName ?? ''} ${widget.coach.lastName ?? ''}'.trim();

  // ── Suspend / Reactivate ──────────────────────────────────────────────────

  Future<void> _toggleStatus() async {
    final newIsActive = !widget.coach.isActive;
    setState(() => _loading = true);
    try {
      await widget.adminRepo.updatePlayerStatus(
        gymId: widget.gymId,
        uid: widget.coach.uid,
        isActive: newIsActive,
      );
      widget.onRefresh();
      if (mounted) Navigator.pop(context);
      _snack(
        newIsActive
            ? L.t('Coach reactivated', 'تم إعادة تفعيل المدرب')
            : L.t('Coach suspended', 'تم إيقاف المدرب'),
      );
    } catch (e) {
      _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Demote to player ──────────────────────────────────────────────────────

  Future<void> _demoteToPlayer() async {
    final confirm = await _confirm(
      L.t('Demote to Player?', 'تحويل إلى لاعب؟'),
      L.t(
        '$_name will lose coach access and become a regular player.',
        'سيفقد $_name صلاحيات المدرب ويصبح لاعبًا عاديًا.',
      ),
    );
    if (!confirm) return;
    setState(() => _loading = true);
    try {
      await widget.adminRepo.updateMemberRole(
        gymId: widget.gymId,
        uid: widget.coach.uid,
        role: 'player',
      );
      widget.onRefresh();
      if (mounted) Navigator.pop(context);
      _snack(L.t('Demoted to player', 'تم التحويل إلى لاعب'));
    } catch (e) {
      _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Assign player ─────────────────────────────────────────────────────────

  /// Pick several players at once (or all of them) and give them to this
  /// coach in one go. Was a list where one tap assigned one player and
  /// closed — forty players meant opening it forty times.
  ///
  /// Each pick goes through the same assignCoachToPlayer call as before,
  /// one after the other; a player who belongs to another coach says so,
  /// so moving them is a choice, not an accident.
  Future<void> _showAssignPlayer() async {
    final candidates = widget.allPlayers
        .where((p) => p.assignedCoachUid != widget.coach.uid)
        .toList();

    if (candidates.isEmpty) {
      _snack(
        L.t(
          'All players are already assigned to this coach',
          'كل اللاعبين معيّنون لهذا المدرب مسبقًا',
        ),
      );
      return;
    }

    final picked = await showModalBottomSheet<List<UserModel>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AssignPlayersSheet(coachName: _name, players: candidates),
    );
    if (picked == null || picked.isEmpty) return;

    setState(() => _loading = true);
    var done = 0;
    try {
      for (final p in picked) {
        await widget.adminRepo.assignCoachToPlayer(
          playerUid: p.uid,
          coachUid: widget.coach.uid,
          coachName: _name,
          gymId: widget.gymId,
        );
        done++;
      }
      widget.onRefresh();
      _snack(L.t('$done players assigned', 'تم تعيين $done لاعب'));
    } catch (e) {
      widget.onRefresh();
      _snack(L.t('Assigned $done of ${picked.length}. Error: $e',
          'انعيّن $done من ${picked.length}. خطأ: $e'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Remove player ─────────────────────────────────────────────────────────

  Future<void> _removePlayer(UserModel player) async {
    final pName = '${player.firstName ?? ''} ${player.lastName ?? ''}'.trim();
    final confirm = await _confirm(
      L.t('Remove Player?', 'إزالة اللاعب؟'),
      L.t(
        '$pName will be unassigned from this coach.',
        'سيتم إلغاء تعيين $pName من هذا المدرب.',
      ),
    );
    if (!confirm) return;
    setState(() => _loading = true);
    try {
      await widget.adminRepo.removeCoachFromPlayer(
        playerUid: player.uid,
        gymId: widget.gymId,
      );
      widget.onRefresh();
      _snack(L.t('Player removed from coach', 'تمت إزالة اللاعب من المدرب'));
    } catch (e) {
      _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Edit coach info ───────────────────────────────────────────────────────

  void _showEditCoach() {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EditCoachSheet(
        coach: widget.coach,
        gymId: widget.gymId,
        adminRepo: widget.adminRepo,
        onSaved: () {
          widget.onRefresh();
          if (mounted) Navigator.pop(context);
        },
      ),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  Future<bool> _confirm(String title, String body) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          title,
          style: TextStyle(
            color: Hp.ink,
            fontSize: 17.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          body,
          style: TextStyle(color: Hp.inkSoft, fontSize: 14.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: TextStyle(color: Hp.muted, fontSize: 15.sp),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              L.t('Confirm', 'تأكيد'),
              style: const TextStyle(color: Hp.orangeText)
                  .copyWith(fontSize: 15.sp),
            ),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  void _snack(String msg) {
    if (!mounted) return;
    AppSnackbar.auto(context, msg);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: EdgeInsets.fromLTRB(
        5.w,
        2.h,
        5.w,
        MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            2.h,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 12.w,
              height: 4,
              margin: EdgeInsets.only(bottom: 2.h),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),

          _buildHeader(),
          SizedBox(height: 2.h),
          _buildTabBar(),
          SizedBox(height: 2.h),

          Flexible(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: Hp.orangeText),
                  )
                : _tab == 0
                ? _buildInfoTab()
                : _buildPlayersTab(),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Container(
          width: 18.w,
          height: 18.w,
          decoration: const BoxDecoration(
            color: Hp.fill,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            _name.isNotEmpty ? _name[0].toUpperCase() : '?',
            style: TextStyle(
              fontSize: 28.sp,
              fontWeight: FontWeight.w800,
              color: Hp.ink,
            ),
          ),
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _name.isEmpty ? widget.coach.email : _name,
                style: TextStyle(
                  color: Hp.ink,
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: 0.4.h),
              Text(
                widget.coach.email,
                style: TextStyle(color: Hp.muted, fontSize: 14.sp),
              ),
            ],
          ),
        ),
        GestureDetector(
          onTap: _showEditCoach,
          child: Container(
            padding: EdgeInsets.all(2.w),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: AppGlyph(PhosphorIconsDuotone.pencilSimple, color: Hp.inkSoft, size: 16.sp),
          ),
        ),
        SizedBox(width: 2.w),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
          decoration: BoxDecoration(
            color: widget.coach.isActive
                ? Colors.green.withValues(alpha: 0.15)
                : Colors.red.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(2.w),
          ),
          child: Text(
            widget.coach.isActive
                ? L.t('Active', 'نشط')
                : L.t('Suspended', 'موقوف'),
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              color: widget.coach.isActive
                  ? Colors.greenAccent
                  : Colors.redAccent,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTabBar() {
    return Container(
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Row(
        children: [
          _tabBtn(0, L.t('Info & Actions', 'معلومات وإجراءات')),
          _tabBtn(
            1,
            L.t(
              'Players (${widget.assignedPlayers.length})',
              'اللاعبون (${widget.assignedPlayers.length})',
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabBtn(int index, String label) {
    final sel = _tab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tab = index),
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.4.h),
          decoration: BoxDecoration(
            color: sel
                ? Hp.line
                : Colors.transparent,
            borderRadius: BorderRadius.circular(3.w),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: sel ? Hp.ink : Hp.muted,
            ),
          ),
        ),
      ),
    );
  }

  // ── Info tab ──────────────────────────────────────────────────────────────

  Widget _buildInfoTab() {
    return SingleChildScrollView(
      child: Column(
        children: [
          _infoRow(
            L.t('Phone', 'الهاتف'),
            widget.coach.phone?.trim().isNotEmpty ?? false
                ? widget.coach.phone!
                : '—',
          ),
          _infoRow(L.t('Gym ID', 'معرّف النادي'), widget.gymId),
          _infoRow(
            L.t('Players Assigned', 'اللاعبون المعيّنون'),
            '${widget.assignedPlayers.length}',
          ),
          _infoRow(
            L.t('Pending Collection', 'مستحقات غير محصّلة'),
            '${widget.assignedPlayers.fold(0.0, (s, p) => s + (p.amountRemaining ?? 0)).toStringAsFixed(0)} JD',
          ),

          SizedBox(height: 3.h),
          const Divider(color: Hp.line),
          SizedBox(height: 2.h),

          Row(
            children: [
              Expanded(
                child: _actionBtn(
                  icon: PhosphorIconsDuotone.userPlus,
                  label: L.t('Assign Player', 'تعيين لاعب'),
                  color: Hp.blue,
                  onTap: _showAssignPlayer,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: _actionBtn(
                  icon: widget.coach.isActive
                      ? PhosphorIconsDuotone.prohibit
                      : PhosphorIconsDuotone.checkCircle,
                  label: widget.coach.isActive
                      ? L.t('Suspend', 'إيقاف')
                      : L.t('Reactivate', 'إعادة تفعيل'),
                  color: widget.coach.isActive
                      ? Hp.danger
                      : Hp.good,
                  onTap: _toggleStatus,
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          SizedBox(
            width: double.infinity,
            height: 5.5.h,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: Hp.orange.withValues(alpha: 0.4)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(3.w),
                ),
              ),
              onPressed: _demoteToPlayer,
              icon: AppGlyph(
                PhosphorIconsDuotone.arrowsLeftRight,
                color: Hp.orange,
                size: 16.sp,
              ),
              label: Text(
                L.t('Demote to Player', 'تحويل إلى لاعب'),
                style: TextStyle(
                  color: Hp.orange,
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 1.2.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Hp.muted,
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: Hp.ink,
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionBtn({
    required DuoIcon icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 2.h),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            AppGlyph(icon, color: color, size: 18.sp),
            SizedBox(height: 0.6.h),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Players tab ───────────────────────────────────────────────────────────

  Widget _buildPlayersTab() {
    if (widget.assignedPlayers.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppGlyph.emoji('🏋️', size: 36.sp),
            SizedBox(height: 1.h),
            Text(
              L.t('No players assigned', 'لا يوجد لاعبون معيّنون'),
              style: TextStyle(
                color: Hp.muted,
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              L.t(
                'Tap "Assign Player" in the Info tab',
                'اضغط "تعيين لاعب" من تبويب المعلومات',
              ),
              style: TextStyle(color: Hp.muted, fontSize: 12.sp),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      itemCount: widget.assignedPlayers.length,
      itemBuilder: (_, i) {
        final p = widget.assignedPlayers[i];
        final pName = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
        final isExpired = p.subscriptionEnd?.isBefore(DateTime.now()) ?? false;

        return Container(
          margin: EdgeInsets.only(bottom: 1.2.h),
          padding: EdgeInsets.all(3.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(3.w),
            border: Border.all(
              color: Hp.line,
              width: 0.5,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 12.w,
                height: 12.w,
                decoration: const BoxDecoration(
                  color: Hp.fill,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  pName.isNotEmpty ? pName[0].toUpperCase() : '?',
                  style: TextStyle(
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.ink,
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pName.isEmpty ? p.email : pName,
                      style: TextStyle(
                        color: Hp.ink,
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    EmojiLabel(
                      isExpired
                          ? '🔴 Expired'
                          : (p.isActive ? '🟢 Active' : '🔴 Suspended'),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: Hp.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${(p.amountRemaining ?? 0).toStringAsFixed(0)} JD',
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w700,
                      color: (p.amountRemaining ?? 0) > 0
                          ? Hp.orangeText
                          : Hp.goodText,
                    ),
                  ),
                  Text(
                    'remaining',
                    style: TextStyle(
                      fontSize: 12.sp,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
              SizedBox(width: 2.w),
              GestureDetector(
                onTap: () => _removePlayer(p),
                child: Container(
                  padding: EdgeInsets.all(2.w),
                  decoration: BoxDecoration(
                    color: Hp.danger.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: AppGlyph(
                    PhosphorIconsDuotone.linkBreak,
                    color: Hp.orangeText,
                    size: 16.sp,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ─── Edit Coach Sheet ─────────────────────────────────────────────────────────
