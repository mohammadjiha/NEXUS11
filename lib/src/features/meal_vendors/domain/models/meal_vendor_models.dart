/// Meal kitchens, their menus, and the orders players place with them.
///
/// WHY A KITCHEN IS NOT A GYM
/// ──────────────────────────
/// Every other actor in NEXUS hangs off a `gymId`. A kitchen deliberately
/// does not. It is an outside business that sells to players across every
/// gym, so tying it to one would mean re-negotiating a supplier for each new
/// club — and would put a third party inside the gym's data boundary, which
/// is the one place it must never be.
///
/// WHY THE ORDER COPIES INSTEAD OF REFERENCES
/// ──────────────────────────────────────────
/// [MealOrder] carries the player's name, phone and address as plain fields
/// rather than a uid to look up. That is not duplication for convenience —
/// it is what makes it possible to let an outsider read the order at all.
///
/// Firestore has no field-level security: a document is readable or it is
/// not. If the kitchen had to resolve a uid it would need read access to
/// `users`, and that is a gym's entire member list — names, phones, weights,
/// subscriptions. A self-contained order gives the kitchen exactly the four
/// things it needs to cook and deliver, and leaves nothing to reach through.
///
/// `ShopOrder` already works this way; this follows it on purpose.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

part 'meal_vendor_models/meal_vendor.dart';
part 'meal_vendor_models/meal_bundle_day.dart';

class MealOrder {
  const MealOrder({
    required this.id,
    required this.vendorId,
    required this.uid,
    required this.playerName,
    required this.phone,
    required this.address,
    required this.lines,
    required this.totalAmount,
    required this.status,
    this.commission = 0,
    this.note = '',
    this.allergies = '',
    this.startDate,
    this.createdAt,
    this.updatedAt,
    this.receipt = MealReceipt.pending,
    this.deliveredAt,
    this.receiptAt,
    this.disputeNote = '',
    this.rating = 0,
    this.ratingComment = '',
    this.ratedAt,
    this.fulfillment = 'delivery',
    this.paymentMethod = 'cash',
    this.allergyAck = false,
    this.cancelReason = '',
    this.allergyMatches = const [],
    this.offerId = '',
    this.schedule = const [],
    this.daysDone = const [],
  });

  /// Words from the player's allergies that matched this order's dishes at
  /// checkout — the player saw them in red and confirmed anyway. The kitchen
  /// sees the same list on the ticket.
  final List<String> allergyMatches;

  /// Set when the order is a limited end-of-day offer (vendorOffers/{id}).
  final String offerId;

  /// A weekly bundle's days: one dish per date, which the player may swap or
  /// skip until that day's last-order time. Empty for a normal order.
  final List<MealBundleDay> schedule;

  /// Bundle days the kitchen has handed over (dateKeys).
  final List<String> daysDone;

  bool get isBundle => schedule.isNotEmpty;

  /// [cancelReason] in words. The server writes a short code
  /// (onMealOrderCreated); anything else is shown as written.
  String cancelReasonText(bool isAr) => switch (cancelReason) {
        'closed' => isAr ? 'المطبخ مش مستقبل طلبات هلأ' : 'The kitchen is not taking orders',
        'closed_today' => isAr ? 'المطبخ مسكّر اليوم' : 'The kitchen is closed today',
        'after_cutoff' => isAr ? 'انتهى وقت الطلب لليوم' : 'Too late to order today',
        'full' => isAr ? 'المطبخ وصل حدّه من الطلبات اليوم' : 'The kitchen is fully booked today',
        'sold_out' => isAr ? 'صنف بطلبك خلص لليوم' : 'A dish in your order sold out today',
        'offer_over' => isAr ? 'العرض خلص أو انتهى وقته' : 'The offer ran out or ended',
        'price_changed' => isAr
            ? 'السعر تغيّر بالقائمة — افتحها واطلب من جديد'
            : 'The menu price changed — open it and order again',
        'unavailable' => isAr ? 'صنف بطلبك مش متوفر هلأ' : 'A dish in your order is not available now',
        'below_minimum' => isAr ? 'الطلب أقل من الحد الأدنى للمطبخ' : 'Below the kitchen\'s minimum order',
        'invalid' => isAr ? 'الطلب ناقص — جرّب من جديد' : 'The order was incomplete — try again',
        _ => cancelReason,
      };

  /// The bundle day for [dateKey], if it is on and not skipped.
  MealBundleDay? dayFor(String dateKey) {
    for (final d in schedule) {
      if (d.date == dateKey && !d.skipped) return d;
    }
    return null;
  }

  /// 'delivery' or 'pickup' (collected from the kitchen).
  final String fulfillment;
  bool get isPickup => fulfillment == 'pickup';

  /// Only 'cash' (on delivery / on pickup) for now.
  final String paymentMethod;

  /// The kitchen confirmed it can cook around [allergies] before accepting.
  final bool allergyAck;

  /// Why it was cancelled when the SYSTEM cancelled it (closed / capacity /
  /// sold out). Empty for a player or kitchen cancellation.
  final String cancelReason;

  final String id;
  final String vendorId;

  /// The buyer. Present so the PLAYER can find their own order — the kitchen
  /// is not meant to resolve it to anything, and the rules do not let it.
  final String uid;

  // ── The four things a kitchen is given, and the only four ───────────────
  final String playerName;
  final String phone;
  final String address;
  final String note;

  /// What this person cannot eat, copied from their profile at checkout.
  ///
  /// WHY IT IS NOT TYPED WITH THE ORDER
  /// ──────────────────────────────────
  /// An allergy is a fact about a person, not about an order. Asking for it
  /// every time means it is right every time except the once somebody is in a
  /// hurry — and that once is the whole reason to ask at all. It is stored on
  /// the player's profile, attached automatically here, and shown to them
  /// before they confirm so it is never silently wrong.
  ///
  /// Copied rather than referenced, like everything else on an order: a
  /// kitchen reading last month's ticket must see what it was told then. And
  /// the kitchen cannot read a player's profile — the rules forbid it — so a
  /// reference would arrive as an id it can do nothing with.
  final String allergies;

  /// What was ordered. Never empty in practice — the checkout refuses an
  /// empty cart — but read defensively below, because a document is not a
  /// promise.
  final List<MealOrderLine> lines;

  final double totalAmount;

  /// The platform's cut, frozen at the moment of ordering. Copied from the
  /// vendor's rate rather than read live, so renegotiating a rate next month
  /// does not silently restate last month's books.
  final double commission;

  final MealOrderStatus status;

  /// When the plan starts. A subscription ordered on Thursday may be meant to
  /// begin on Sunday, and the kitchen needs to know which.
  final DateTime? startDate;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  // ── The delivery hand-off ───────────────────────────────────────────────

  /// What the player says about the delivery. See [MealReceipt].
  final MealReceipt receipt;

  /// When the kitchen pressed "delivered".
  ///
  /// Written by the kitchen, and it is what the 24-hour auto-confirm counts
  /// from. Deliberately NOT `updatedAt`: that field moves on every write, so
  /// a kitchen editing anything at all would have reset the player's window
  /// to object — quietly, and in the kitchen's favour.
  final DateTime? deliveredAt;

  /// When the player answered (or the job answered for them).
  final DateTime? receiptAt;

  /// What the player wrote when they said it never arrived. Free text, shown
  /// verbatim to the kitchen and the super admin.
  final String disputeNote;

  // ── The rating ──────────────────────────────────────────────────────────

  /// 1–5 for the KITCHEN, not the dish. 0 means not rated.
  ///
  /// Stored on the order rather than in a ratings collection because an order
  /// is already the proof that this person bought from this kitchen once.
  /// A separate collection would need its own rule to establish the same
  /// thing, and that rule would be the place a fake review gets in.
  final int rating;
  final String ratingComment;
  final DateTime? ratedAt;

  /// The player may answer only what the kitchen has actually claimed.
  ///
  /// Mirrored in firestore.rules. As with [MealOrderStatus.playerCanCancel],
  /// the rule is what enforces this; this only keeps the app from offering a
  /// button that would be refused.
  bool get playerCanConfirm =>
      status == MealOrderStatus.delivered && receipt == MealReceipt.pending;

  /// Rating is unlocked by an agreed delivery, not by the kitchen's claim.
  ///
  /// A disputed order stays unrateable ON PURPOSE. A one-star review is a
  /// weaker and noisier signal than an open complaint, and letting the
  /// dispute convert into a rating would close the complaint by turning it
  /// into something the kitchen can simply average away.
  bool get playerCanRate => receipt == MealReceipt.confirmed && rating == 0;

  /// Longest span in the order — a cart mixing a single meal and a monthly
  /// plan runs until the monthly one ends.
  int get durationDays => lines.isEmpty
      ? 1
      : lines.map((l) => l.durationDays).reduce((a, b) => a > b ? a : b);

  DateTime? get endDate =>
      startDate?.add(Duration(days: durationDays.clamp(1, 366)));

  /// A one-line description for a list row: the first dish, plus how many more.
  String summaryFor(bool isAr) {
    if (lines.isEmpty) return isAr ? 'طلب فارغ' : 'Empty order';
    final first = lines.first.productName;
    final rest = lines.length - 1;
    if (rest == 0) return first;
    return isAr ? '$first و$rest غيره' : '$first and $rest more';
  }

  int get itemCount => lines.fold<int>(0, (s, l) => s + l.quantity);

  factory MealOrder.fromMap(String id, Map<String, dynamic> m) => MealOrder(
    id: id,
    vendorId: (m['vendorId'] ?? '') as String,
    uid: (m['uid'] ?? '') as String,
    playerName: (m['playerName'] ?? '') as String,
    phone: (m['phone'] ?? '') as String,
    address: (m['address'] ?? '') as String,
    note: (m['note'] ?? '') as String,
    allergies: (m['allergies'] ?? '') as String,
    lines: ((m['lines'] as List?) ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .map((e) => MealOrderLine.fromMap(Map<String, dynamic>.from(e)))
        .toList(),
    totalAmount: _d(m['totalAmount']),
    commission: _d(m['commission']),
    status: MealOrderStatus.fromId(m['status'] as String?),
    startDate: _dt(m['startDate']),
    createdAt: _dt(m['createdAt']),
    updatedAt: _dt(m['updatedAt']),
    // Every order written before this feature existed has no 'receipt'
    // field at all, and fromId defaults a missing value to pending. That
    // is the right reading: nobody ever asked those players anything.
    receipt: MealReceipt.fromId(m['receipt'] as String?),
    deliveredAt: _dt(m['deliveredAt']),
    receiptAt: _dt(m['receiptAt']),
    disputeNote: (m['disputeNote'] ?? '') as String,
    rating: (m['rating'] as num?)?.toInt() ?? 0,
    ratingComment: (m['ratingComment'] ?? '') as String,
    ratedAt: _dt(m['ratedAt']),
    fulfillment: (m['fulfillment'] ?? 'delivery') as String,
    paymentMethod: (m['paymentMethod'] ?? 'cash') as String,
    allergyAck: m['allergyAck'] == true,
    cancelReason: (m['cancelReason'] ?? '') as String,
    allergyMatches:
        ((m['allergyMatches'] as List?) ?? const []).map((e) => '$e').toList(),
    offerId: (m['offerId'] ?? '') as String,
    schedule: ((m['schedule'] as List?) ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .map((e) => MealBundleDay.fromMap(Map<String, dynamic>.from(e)))
        .toList(),
    daysDone: ((m['daysDone'] as List?) ?? const []).map((e) => '$e').toList(),
  );

  Map<String, dynamic> toMap() => {
    'vendorId': vendorId,
    'uid': uid,
    'playerName': playerName,
    'phone': phone,
    'address': address,
    'note': note,
    'allergies': allergies,
    'lines': lines.map((l) => l.toMap()).toList(),
    // Denormalised so the kitchen's list can show "3 items" without
    // walking every line, and so a rule can guard the figure the player
    // agreed to — see firestore.rules, which refuses an update that
    // changes totalAmount.
    'itemCount': itemCount,
    'totalAmount': totalAmount,
    'commission': commission,
    'status': status.id,
    // Written at creation so the field exists from the start. A rule that
    // has to cope with both "absent" and "pending" is a rule with two
    // branches, and the second one is the branch nobody tests.
    'receipt': receipt.id,
    'rating': rating,
    'fulfillment': fulfillment,
    'paymentMethod': paymentMethod,
    if (allergyMatches.isNotEmpty) 'allergyMatches': allergyMatches,
    if (offerId.isNotEmpty) 'offerId': offerId,
    if (schedule.isNotEmpty) 'schedule': schedule.map((d) => d.toMap()).toList(),
    if (deliveredAt != null) 'deliveredAt': Timestamp.fromDate(deliveredAt!),
    if (receiptAt != null) 'receiptAt': Timestamp.fromDate(receiptAt!),
    if (disputeNote.isNotEmpty) 'disputeNote': disputeNote,
    if (ratingComment.isNotEmpty) 'ratingComment': ratingComment,
    if (ratedAt != null) 'ratedAt': Timestamp.fromDate(ratedAt!),
    if (startDate != null) 'startDate': Timestamp.fromDate(startDate!),
    'createdAt': createdAt == null
        ? FieldValue.serverTimestamp()
        : Timestamp.fromDate(createdAt!),
    'updatedAt': FieldValue.serverTimestamp(),
  };
}

// ── Parsing helpers ───────────────────────────────────────────────────────
