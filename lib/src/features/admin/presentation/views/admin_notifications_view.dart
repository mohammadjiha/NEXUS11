import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';

part 'admin_notifications_view/draft_changed.dart';
part 'admin_notifications_view/label.dart';
part 'admin_notifications_view/message_detail_sheet.dart';

class AdminNotificationsView extends ConsumerStatefulWidget {
  const AdminNotificationsView({super.key});

  @override
  ConsumerState<AdminNotificationsView> createState() =>
      _AdminNotificationsViewState();
}

class _AdminNotificationsViewState
    extends ConsumerState<AdminNotificationsView>
    with SingleTickerProviderStateMixin {
  final _titleController = TextEditingController();

  final _bodyController = TextEditingController();

  late final TabController _tab;

  final List<String> _selectedGroups = ['all_players'];

  String _selectedType = 'general';

  bool _isSending = false;

  // ── Specific recipients ───────────────────────────────────────────────────
  final _searchCtrl = TextEditingController();

  String _searchQuery = '';

  final List<Map<String, String>> _specificUsers = []; // {uid, name, role}

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 2, vsync: this);
    // The preview and the character counters follow what is typed.
    _titleController.addListener(_onDraftChanged);
    _bodyController.addListener(_onDraftChanged);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    _searchCtrl.dispose();
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = user?.gymId ?? '';
    final historyAsync = ref.watch(adminNotifHistoryProvider(gymId));
    final inboxAsync = ref.watch(superAdminMessagesProvider(gymId));

    // Unread count for badge
    final inboxData = inboxAsync.asData?.value ?? [];
    final unreadCount = inboxData.where((m) => m['read'] != true).length;

    return SafeArea(
      child: Column(
        children: [
          _buildTopbar(context, ref),
          // Tab bar: a white pill track, the open tab filled navy.
          Container(
            margin:
                EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
            padding: EdgeInsets.all(1.w),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: NxRadius.pillAll,
              border: Border.all(color: Hp.line),
            ),
            child: TabBar(
              controller: _tab,
              indicatorSize: TabBarIndicatorSize.tab,
              indicator: BoxDecoration(
                color: Hp.ink,
                borderRadius: NxRadius.pillAll,
              ),
              dividerColor: Colors.transparent,
              splashBorderRadius: NxRadius.pillAll,
              labelPadding: EdgeInsets.symmetric(horizontal: 2.w),
              labelStyle: TextStyle(
                  fontSize: 13.sp, fontWeight: FontWeight.w800),
              unselectedLabelStyle: TextStyle(
                  fontSize: 13.sp, fontWeight: FontWeight.w600),
              labelColor: Colors.white,
              unselectedLabelColor: Hp.muted,
              tabs: [
                Tab(
                  height: 5.h,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppGlyph(PhosphorIconsDuotone.megaphone, size: 15.sp),
                      SizedBox(width: 1.5.w),
                      Flexible(
                        child: Text(L.t('Broadcast', 'إرسال جماعي'),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                ),
                Tab(
                  height: 5.h,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text('super_admin_inbox'.tr(context),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      if (unreadCount > 0) ...[
                        SizedBox(width: 1.5.w),
                        Container(
                          constraints: BoxConstraints(minWidth: 5.w),
                          padding: EdgeInsets.symmetric(
                              horizontal: 1.5.w, vertical: 0.2.h),
                          decoration: BoxDecoration(
                            color: Hp.orange,
                            borderRadius: NxRadius.pillAll,
                          ),
                          child: Text(
                            '$unreadCount',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w800,
                                color: Hp.onOrange),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tab,
              children: [
                // ── Tab 0: Broadcast ──────────────────────────────────
                ListView(
                  padding: EdgeInsets.only(bottom: 12.h),
                  children: [
                    _buildComposer(gymId),
                    _buildHistory(historyAsync),
                  ],
                ),
                // ── Tab 1: Super Admin Inbox ──────────────────────────
                _buildInbox(inboxAsync, gymId),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _roleLabel(String? role) =>
      role == 'coach' ? L.t('Coach', 'كوتش') : L.t('Player', 'لاعب');

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}

// ─── Message Detail Sheet ─────────────────────────────────────────────────────
