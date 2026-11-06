part of '../admin_more_view.dart';

class _InviteCodesSheet extends StatefulWidget {
  final String gymId;
  final String adminUid;
  final AdminRepository adminRepo;

  const _InviteCodesSheet({
    required this.gymId,
    required this.adminUid,
    required this.adminRepo,
  });

  @override
  State<_InviteCodesSheet> createState() => _InviteCodesSheetState();
}

class _InviteCodesSheetState extends State<_InviteCodesSheet> {
  final _emailCtrl = TextEditingController();
  String _role = 'player';
  bool _adding = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _addInvite() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            L.t('Enter a valid email', 'أدخل بريدًا إلكترونيًا صحيحًا'),
          ),
        ),
      );
      return;
    }
    setState(() => _adding = true);
    try {
      await widget.adminRepo.inviteMember(
        gymId: widget.gymId,
        email: email,
        role: _role,
        addedByUid: widget.adminUid,
      );
      _emailCtrl.clear();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$email invited as $_role')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _revoke(String email) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          L.t('Revoke Invite?', 'إلغاء الدعوة؟'),
          style: TextStyle(
            color: Hp.ink,
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          L.t(
            '$email will no longer be able to join this gym.',
            'لن يتمكن $email من الانضمام إلى هذا النادي بعد الآن.',
          ),
          style: TextStyle(color: Hp.inkSoft, fontSize: 12.5.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: const TextStyle(color: Hp.muted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              L.t('Revoke', 'إلغاء الدعوة'),
              style: const TextStyle(color: Hp.orangeText),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.adminRepo.removeInvite(gymId: widget.gymId, email: email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.t('Invite revoked', 'تم إلغاء الدعوة'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Drag handle ──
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
          // ── Header ──
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(2.w),
                decoration: BoxDecoration(
                  color: Hp.orange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(2.w),
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.usersThree,
                  color: Hp.orange,
                  size: 16.sp,
                ),
              ),
              SizedBox(width: 3.w),
              Text(
                L.t('Invite Codes', 'رموز الدعوة'),
                style: TextStyle(
                  color: Hp.ink,
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),

          // ── Add invite form ──
          Container(
            padding: EdgeInsets.all(3.w),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(3.w),
              border: Border.all(
                color: Hp.line,
                width: 0.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  L.t('ADD INVITE', 'إضافة دعوة'),
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.muted,
                    letterSpacing: 0.5,
                  ),
                ),
                SizedBox(height: 1.5.h),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  style: TextStyle(color: Hp.ink, fontSize: 12.5.sp),
                  decoration: InputDecoration(
                    hintText: L.t('Email address', 'البريد الإلكتروني'),
                    hintStyle: TextStyle(
                      color: Hp.faint,
                      fontSize: 12.5.sp,
                    ),
                    filled: true,
                    fillColor: Hp.fill,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 3.w,
                      vertical: 1.2.h,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2.w),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                SizedBox(height: 1.h),
                Row(
                  children: [
                    _roleChip('player', L.t('Player', 'لاعب')),
                    SizedBox(width: 2.w),
                    _roleChip('coach', L.t('Coach', 'مدرب')),
                    const Spacer(),
                    SizedBox(
                      height: 4.5.h,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Hp.orange,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(2.w),
                          ),
                          padding: EdgeInsets.symmetric(horizontal: 4.w),
                        ),
                        onPressed: _adding ? null : _addInvite,
                        child: _adding
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Hp.ink,
                                ),
                              )
                            : Text(
                                L.t('Invite', 'دعوة'),
                                style: TextStyle(
                                  color: Hp.ink,
                                  fontSize: 12.5.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(height: 2.h),

          // ── Invite list header ──
          Text(
            L.t('EXISTING INVITES', 'الدعوات الحالية'),
            style: TextStyle(
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w700,
              color: Hp.muted,
              letterSpacing: 0.5,
            ),
          ),
          SizedBox(height: 1.h),

          // ── Stream of existing invites ──
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: widget.adminRepo.getMemberEmailsStream(widget.gymId),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const SkeletonListPage(count: 6);
                }
                final invites = snap.data ?? [];
                if (invites.isEmpty) {
                  return Center(
                    child: Text(
                      L.t('No invites yet', 'لا توجد دعوات بعد'),
                      style: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
                    ),
                  );
                }
                return ListView.builder(
                  itemCount: invites.length,
                  itemBuilder: (_, i) {
                    final inv = invites[i];
                    final email = inv['email'] as String? ?? '';
                    final role = inv['role'] as String? ?? 'player';
                    final isCoach = role == 'coach';
                    final roleColor = isCoach
                        ? Hp.blue
                        : Hp.good;

                    return Container(
                      margin: EdgeInsets.only(bottom: 1.h),
                      padding: EdgeInsets.symmetric(
                        horizontal: 3.w,
                        vertical: 1.2.h,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(2.5.w),
                        border: Border.all(
                          color: Hp.line,
                          width: 0.5,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.w,
                              vertical: 0.3.h,
                            ),
                            decoration: BoxDecoration(
                              color: roleColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(1.5.w),
                            ),
                            child: Text(
                              role.toUpperCase(),
                              style: TextStyle(
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w800,
                                color: roleColor,
                              ),
                            ),
                          ),
                          SizedBox(width: 2.5.w),
                          Expanded(
                            child: Text(
                              email,
                              style: TextStyle(
                                color: Hp.ink,
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          GestureDetector(
                            onTap: () => _revoke(email),
                            child: Container(
                              padding: EdgeInsets.all(1.5.w),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFFF3B30,
                                ).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(1.5.w),
                              ),
                              child: AppGlyph(
                                PhosphorIconsDuotone.x,
                                color: Hp.orangeText,
                                size: 12.sp,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SizedBox(height: 2.h),
        ],
      ),
    );
  }

  Widget _roleChip(String value, String label) {
    final sel = _role == value;
    return GestureDetector(
      onTap: () => setState(() => _role = value),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
        decoration: BoxDecoration(
          color: sel
              ? Hp.orange.withValues(alpha: 0.2)
              : Hp.fill,
          borderRadius: BorderRadius.circular(2.w),
          border: Border.all(
            color: sel
                ? Hp.orange.withValues(alpha: 0.5)
                : Hp.line,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w700,
            color: sel ? Hp.orange : Hp.muted,
          ),
        ),
      ),
    );
  }
}

// ─── Add Coach Sheet — creates full account + opens SMS ──────────────────────
