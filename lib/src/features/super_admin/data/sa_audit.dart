import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/utils/report_error.dart';
import 'super_admin_repository.dart';

/// A line in the audit log for a super admin action that changes neither a
/// person's nor a gym's document (those the server logs by itself): deleting
/// a post, a message, a config switch…
///
/// Static so any console screen or helper can log without a WidgetRef; the
/// write itself is [SuperAdminRepository.logAudit].
class SaAudit {
  SaAudit._();

  static SuperAdminRepository? _repo;
  static SuperAdminRepository get _repository =>
      _repo ??= SuperAdminRepository(FirebaseFirestore.instance);

  /// Replaces the repository the log writes through (tests).
  static set repository(SuperAdminRepository repo) => _repo = repo;

  static Future<void> log({
    required String action,
    required String targetType,
    String targetId = '',
    String targetLabel = '',
    String gymId = '',
    Map<String, dynamic> details = const {},
  }) async {
    try {
      await _repository.logAudit(
        action: action,
        targetType: targetType,
        targetId: targetId,
        targetLabel: targetLabel,
        gymId: gymId,
        details: details,
      );
    } catch (e, s) {
      // The log must never be the reason an action fails, but a missing
      // audit line is worth knowing about.
      reportSilentError(e, s, 'SaAudit.log');
    }
  }
}
