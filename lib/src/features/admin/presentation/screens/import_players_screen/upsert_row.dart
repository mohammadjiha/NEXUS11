part of '../import_players_screen.dart';

class _UpsertRow {
  // Identifiers
  String email;
  String phone;
  // Name (for new players)
  String firstName;
  String lastName;
  // Subscription / payment
  String? subscriptionPlan;
  String? paymentMethod;
  DateTime? subscriptionStart;
  DateTime? subscriptionEnd;
  double? totalAmount;
  double? amountPaid;
  double? discount;
  // Physical
  double? weight;
  double? height;
  double? muscleMass;
  double? fatPercentage;

  _UpsertRow({
    this.email        = '',
    this.phone        = '',
    this.firstName    = '',
    this.lastName     = '',
    this.subscriptionPlan,
    this.paymentMethod,
    this.subscriptionStart,
    this.subscriptionEnd,
    this.totalAmount,
    this.amountPaid,
    this.discount,
    this.weight,
    this.height,
    this.muscleMass,
    this.fatPercentage,
  });

  bool get hasIdentifier => email.trim().isNotEmpty || phone.trim().isNotEmpty;
  String get displayId   => email.isNotEmpty ? email : phone;
}

// ─── Result ───────────────────────────────────────────────────────────────────

class _RowResult {
  final String name;
  final String detail;       // email/phone when created; email when updated
  final bool success;
  final bool wasCreated;     // true = new player, false = existed before
  final bool wasUpdated;     // true = fields changed, false = data identical (موجود)
  final bool isPendingEdit;  // edited locally, waiting for user to press upload
  final String? error;
  final String? playerId;    // Firestore uid (available on success)
  final _UpsertRow? row;     // original row — for retry after edit

  const _RowResult({
    required this.name,
    required this.detail,
    required this.success,
    this.wasCreated     = false,
    this.wasUpdated     = false,
    this.isPendingEdit  = false,
    this.error,
    this.playerId,
    this.row,
  });
}

// ─── Preview Row ─────────────────────────────────────────────────────────────
// Wraps an _UpsertRow with the check result (new vs existing) and edit state.

class _PreviewRow {
  _UpsertRow row;          // current (possibly edited) row data
  bool checked   = false;  // has Firestore check completed?
  bool exists    = false;  // player already in Firestore?
  String uid     = '';     // Firestore uid if exists
  String existingName = '';

  _PreviewRow({required this.row});

  /// A new player (not found in the club) whose row has no real email.
  /// The app no longer makes one up, so this row can't be added until the
  /// player's own email is filled in.
  bool get needsEmail => checked && !exists && !isRealPlayerEmail(row.email);

  String get displayName => row.firstName.isNotEmpty
      ? '${row.firstName} ${row.lastName}'.trim()
      : row.displayId;
}

// ─── Screen ───────────────────────────────────────────────────────────────────
