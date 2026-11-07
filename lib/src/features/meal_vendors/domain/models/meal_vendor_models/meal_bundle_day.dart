part of '../meal_vendor_models.dart';

/// Whether the PLAYER agrees the food arrived.
///
/// WHY THIS IS NOT A SIXTH STATUS
/// ──────────────────────────────
/// `delivered` already means something to code that was written before this
/// existed: the super-admin panel sums revenue and commission over orders
/// whose status is `delivered`, the kitchen's board files them under "done",
/// and firestore.rules keys several clauses off it. Redefining it to mean
/// "and the player agreed" would have moved money out of those totals until a
/// player tapped a button — and most players never tap anything.
///
/// So `delivered` keeps its meaning — the kitchen pressed the button — and
/// this second, independent axis records what the player says about it.
/// Nothing that reads `status` had to change, and the two claims stay
/// distinguishable, which is the entire point: a kitchen saying "delivered"
/// and a player saying "it never came" are different facts, and a design that
/// stores them in one field has to destroy one of them.
enum MealReceipt {
  /// The kitchen says it arrived; the player has not answered yet.
  pending,

  /// The player confirmed — or 24 hours passed and the scheduled job did it
  /// for them. Deliberately not distinguished: for every purpose downstream
  /// (rating, books, the kitchen's view) an unchallenged delivery and a
  /// confirmed one are the same thing, and a third value would only invite
  /// code to treat them differently by accident.
  confirmed,

  /// The player says it did not arrive. Visible to the kitchen AND to the
  /// super admin — see firestore.rules. A complaint whose only reader is the
  /// party complained about is not a complaint.
  disputed;

  static MealReceipt fromId(String? v) => MealReceipt.values.firstWhere(
    (e) => e.id == v,
    orElse: () => MealReceipt.pending,
  );

  String get id => switch (this) {
    MealReceipt.pending => 'pending',
    MealReceipt.confirmed => 'confirmed',
    MealReceipt.disputed => 'disputed',
  };

  String labelFor(bool isAr) => switch (this) {
    MealReceipt.pending =>
      isAr ? 'بانتظار تأكيدك' : 'Awaiting your confirmation',
    MealReceipt.confirmed => isAr ? 'تم الاستلام' : 'Received',
    MealReceipt.disputed => isAr ? 'بلاغ: لم يصل' : 'Reported: never arrived',
  };
}

double _d(dynamic v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

DateTime? _dt(dynamic v) =>
    v is Timestamp ? v.toDate() : (v is String ? DateTime.tryParse(v) : null);

/// 'YYYY-MM-DD' in the device's local time — the key of fullDates and
/// soldOutDates. The server writes the same key in Asia/Amman.
String mealVendorDayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 'HH:mm' → minutes after midnight, or null.
int? mealVendorMinutes(String hhmm) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm.trim());
  if (m == null) return null;
  return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
}

/// One day of a weekly bundle.
class MealBundleDay {
  const MealBundleDay({
    required this.date,
    required this.productId,
    required this.productName,
    this.skipped = false,
  });

  /// 'yyyy-MM-dd'.
  final String date;
  final String productId;
  final String productName;
  final bool skipped;

  MealBundleDay copyWith({String? productId, String? productName, bool? skipped}) =>
      MealBundleDay(
        date: date,
        productId: productId ?? this.productId,
        productName: productName ?? this.productName,
        skipped: skipped ?? this.skipped,
      );

  factory MealBundleDay.fromMap(Map<String, dynamic> m) => MealBundleDay(
        date: '${m['date'] ?? ''}',
        productId: '${m['productId'] ?? ''}',
        productName: '${m['productName'] ?? ''}',
        skipped: m['skipped'] == true,
      );

  Map<String, dynamic> toMap() => {
        'date': date,
        'productId': productId,
        'productName': productName,
        'skipped': skipped,
      };
}

/// A limited, time-boxed offer: N fresh portions at a special price until a
/// set time. vendorOffers/{id}. `remaining` is kept by the server
/// (onMealOrderCreated) — the offer stops by itself at 0 or at [endsAt].
class VendorOffer {
  const VendorOffer({
    required this.id,
    required this.vendorId,
    required this.productId,
    required this.productName,
    required this.price,
    required this.originalPrice,
    required this.quantity,
    required this.remaining,
    required this.endsAt,
    this.productImage = '',
    this.active = true,
    this.deliveryEnabled = true,
    this.pickupEnabled = false,
  });

  final String id;
  final String vendorId;
  final String productId;
  final String productName;
  final String productImage;
  final double price;
  final double originalPrice;
  final int quantity;
  final int remaining;
  final DateTime? endsAt;
  final bool active;
  final bool deliveryEnabled;
  final bool pickupEnabled;

  bool liveAt(DateTime now) =>
      active && remaining > 0 && endsAt != null && now.isBefore(endsAt!);

  factory VendorOffer.fromMap(String id, Map<String, dynamic> m) => VendorOffer(
        id: id,
        vendorId: '${m['vendorId'] ?? ''}',
        productId: '${m['productId'] ?? ''}',
        productName: '${m['productName'] ?? ''}',
        productImage: '${m['productImage'] ?? ''}',
        price: _d(m['price']),
        originalPrice: _d(m['originalPrice']),
        quantity: (m['quantity'] as num?)?.toInt() ?? 0,
        remaining: (m['remaining'] as num?)?.toInt() ?? 0,
        endsAt: _dt(m['endsAt']),
        active: m['active'] != false,
        deliveryEnabled: m['deliveryEnabled'] != false,
        pickupEnabled: m['pickupEnabled'] == true,
      );
}

/// Which of a player's allergy words appear in a dish (its allergens or its
/// ingredients). Arabic-normalised, so «فول سوداني» matches «الفول السوداني»
/// and «حليب» matches «الحليب». Pure — used at checkout and on the ticket.
List<String> mealAllergyMatches(String playerAllergies, Iterable<VendorProduct> dishes) {
  String norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'[ً-ْ]'), '')
      .trim();
  final words = playerAllergies
      .split(RegExp(r'[,،;\n/|]+|\s+و\s+'))
      .map((w) => norm(w).replaceFirst(RegExp(r'^ال'), ''))
      .where((w) => w.length >= 2)
      .toSet();
  if (words.isEmpty) return const [];
  final hay = dishes
      .map((p) => norm('${p.allergens.join(' ')} ${p.ingredients} ${p.name}'))
      .join(' ');
  return [for (final w in words) if (hay.contains(w)) w];
}
