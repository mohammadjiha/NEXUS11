import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/subscription_dates.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../payment/commission_payment_dialog.dart';
import '../../data/admin_repository.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'import_players_screen/merge_preview_sheet.dart';
part 'import_players_screen/preview_sheet.dart';
part 'import_players_screen/results_sheet.dart';
part 'import_players_screen/backfill_payments.dart';
part 'import_players_screen/topbar.dart';
part 'import_players_screen/upsert_row.dart';

class ImportPlayersScreen extends ConsumerStatefulWidget {
  final String? overrideGymId;
  const ImportPlayersScreen({super.key, this.overrideGymId});

  @override
  ConsumerState<ImportPlayersScreen> createState() => _ImportPlayersScreenState();
}

class _ImportPlayersScreenState extends ConsumerState<ImportPlayersScreen> {
  bool             _isParsing    = false;

  bool             _isMerging    = false;

  bool             _isMigrating  = false;

  String?          _fileName;

  static const _dateWords = [
    'date', 'start', 'end', 'تاريخ', 'بداية', 'البداية', 'نهاية', 'النهاية',
    'انتهاء',
  ];

  static const _endWords = ['end', 'نهاية', 'النهاية', 'انتهاء'];

  static const _notTotalWords = [
    'paid', 'مدفوع', 'remain', 'متبقي', 'باقي', 'disc', 'خصم',
  ];

  @override
  Widget build(BuildContext context) {
    final user   = ref.watch(currentUserModelProvider).asData?.value;
    final gymId  = widget.overrideGymId ?? user?.gymId ?? '';
    final history = ref.watch(importHistoryProvider(gymId));

    return Scaffold(
      backgroundColor: Hp.ground,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopbar(),
            _buildFormatHint(),
            Expanded(
              child: _isParsing
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const CircularProgressIndicator(color: Hp.orangeText),
                        SizedBox(height: 2.h),
                        Text(L.t('Reading the file...', 'جاري قراءة الملف...'),
                            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                      ]),
                    )
                  : history.when(
                      loading: () => _buildEmpty(),
                      error:   (_, _) => _buildEmpty(),
                      data: (entries) => entries.isEmpty
                          ? _buildEmpty()
                          : _buildHistoryBody(entries),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _histTag(String t, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(6),
    ),
    child: EmojiLabel(t, style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: c)),
  );

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}

// ─── Merge Preview Sheet ──────────────────────────────────────────────────────
