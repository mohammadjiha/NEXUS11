import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../auth/data/auth_repository.dart';
import '../../data/admin_repository.dart';
// admin_provider.dart still provides the GymMember/GymInvitation models and the
// gymMembersStreamProvider / gymInvitationsStreamProvider streams used below;
// adminRepositoryProvider now comes from data/admin_repository.dart (above).
import '../../providers/admin_provider.dart';

/// Quick "manage gym members" panel reachable from the admin dashboard FAB.
///
/// Lets a privileged user (coach/admin/owner/gym_admin) see current members,
/// see pending invitations, and invite a new member by email. Kept
/// intentionally lightweight — the full player-management experience lives
/// in AdminPlayersView; this is the fast path for "I just need to invite
/// someone right now."
class GymMembersSheet extends ConsumerStatefulWidget {
  final String gymId;
  const GymMembersSheet({super.key, required this.gymId});

  @override
  ConsumerState<GymMembersSheet> createState() => _GymMembersSheetState();
}

class _GymMembersSheetState extends ConsumerState<GymMembersSheet> {
  final _emailController = TextEditingController();
  final String _inviteRole = AppRole.player;
  bool _isInviting = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _sendInvite() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = L.t('Enter a valid email address.', 'أدخل بريدًا إلكترونيًا صحيحًا.'));
      return;
    }
    final addedByUid = ref.read(currentUserModelProvider).asData?.value?.uid;
    if (addedByUid == null) return;

    setState(() {
      _isInviting = true;
      _error = null;
    });
    try {
      await ref.read(adminRepositoryProvider).inviteMember(
            gymId: widget.gymId,
            email: email,
            role: _inviteRole,
            addedByUid: addedByUid,
          );
      _emailController.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('invited_email'.trP(context, {'email': email}))),
        );
      }
    } catch (e) {
      setState(() => _error = L.t('Could not send invite. Please try again.', 'تعذّر إرسال الدعوة. حاول مرة أخرى.'));
    } finally {
      if (mounted) setState(() => _isInviting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final membersAsync = ref.watch(gymMembersStreamProvider);
    final invitationsAsync = ref.watch(gymInvitationsStreamProvider);

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF16161D),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 12.w,
                  height: 0.5.h,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2.h),
                  ),
                ),
              ),
              SizedBox(height: 2.h),
              Text(
                L.t('Gym Members', 'أعضاء النادي'),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: 2.h),

              // ── Invite form ──
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: L.t('Email to invite', 'البريد الإلكتروني للدعوة'),
                        hintStyle: const TextStyle(color: Colors.white38),
                        filled: true,
                        fillColor: Colors.white10,
                        contentPadding: EdgeInsets.symmetric(
                            horizontal: 4.w, vertical: 1.5.h),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(3.w),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  ElevatedButton(
                    onPressed: _isInviting ? null : _sendInvite,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Hp.danger,
                      foregroundColor: Colors.white,
                    ),
                    child: _isInviting
                        ? SizedBox(
                            width: 4.w,
                            height: 4.w,
                            child: const CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text('invite_btn'.tr(context)),
                  ),
                ],
              ),
              if (_error != null) ...[
                SizedBox(height: 1.h),
                Text(_error!, style: const TextStyle(color: Hp.danger)),
              ],
              SizedBox(height: 2.h),

              Expanded(
                child: ListView(
                  controller: scrollController,
                  children: [
                    Text(
                      L.t('MEMBERS', 'الأعضاء'),
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w700,
                        color: Colors.white38,
                        letterSpacing: 0.5,
                      ),
                    ),
                    SizedBox(height: 1.h),
                    membersAsync.when(
                      data: (members) => members.isEmpty
                          ? _EmptyRow(text: L.t('No members yet.', 'لا يوجد أعضاء بعد.'))
                          : Column(
                              children: members
                                  .map((m) => _MemberTile(
                                        title: m.fullName.isNotEmpty
                                            ? m.fullName
                                            : m.email,
                                        subtitle: m.role,
                                      ))
                                  .toList(),
                            ),
                      loading: () => _EmptyRow(text: L.t('Loading…', 'جارٍ التحميل…')),
                      error: (_, _) => _EmptyRow(text: L.t('Could not load members.', 'تعذّر تحميل الأعضاء.')),
                    ),
                    SizedBox(height: 3.h),
                    Text(
                      L.t('PENDING INVITES', 'الدعوات المعلّقة'),
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w700,
                        color: Colors.white38,
                        letterSpacing: 0.5,
                      ),
                    ),
                    SizedBox(height: 1.h),
                    invitationsAsync.when(
                      data: (invites) => invites.isEmpty
                          ? _EmptyRow(text: L.t('No pending invitations.', 'لا توجد دعوات معلّقة.'))
                          : Column(
                              children: invites
                                  .map((i) => _MemberTile(
                                        title: i.fullName.isNotEmpty
                                            ? i.fullName
                                            : i.email,
                                        subtitle: '${i.role} · ${i.status}',
                                      ))
                                  .toList(),
                            ),
                      loading: () => _EmptyRow(text: L.t('Loading…', 'جارٍ التحميل…')),
                      error: (_, _) => _EmptyRow(text: L.t('Could not load invitations.', 'تعذّر تحميل الدعوات.')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MemberTile extends StatelessWidget {
  final String title;
  final String subtitle;
  const _MemberTile({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 1.h),
      child: Row(
        children: [
          CircleAvatar(
            radius: 4.w,
            backgroundColor: Colors.white10,
            child: Text(
              title.isNotEmpty ? title[0].toUpperCase() : '?',
              style: const TextStyle(color: Colors.white),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                Text(subtitle, style: const TextStyle(color: Colors.white38, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyRow extends StatelessWidget {
  final String text;
  const _EmptyRow({required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 1.h),
      child: Text(text, style: const TextStyle(color: Colors.white38)),
    );
  }
}
