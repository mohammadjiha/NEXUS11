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

// ── Vendor ────────────────────────────────────────────────────────────────

class MealVendor {
  const MealVendor({
    required this.id,
    required this.name,
    this.description = '',
    this.logoUrl = '',
    this.coverUrl = '',
    this.phone = '',
    this.areas = const [],
    this.isActive = true,
    this.commissionPercent = 0,
    this.minOrderAmount = 0,
    this.createdAt,
    this.ratingSum = 0,
    this.ratingCount = 0,
    this.status = '',
    this.openDays = const [],
    this.openTime = '',
    this.closeTime = '',
    this.cutoffTime = '',
    this.prepMinutes = 0,
    this.maxOrdersPerDay = 0,
    this.deliveryEnabled = true,
    this.pickupEnabled = false,
    this.pickupAddress = '',
    this.settlementCycle = '',
    this.settlementMethod = '',
    this.cancellationPolicy = '',
    this.contractAcceptedAt,
    this.fullDates = const [],
    this.ownerPhone = '',
    this.reviewNote = '',
  });

  final String id;
  final String name;
  final String description;
  final String logoUrl;

  /// Wide banner across the top of the kitchen's page.
  ///
  /// Separate from [logoUrl] because they are cropped differently and read
  /// differently: a logo is a square mark that must stay legible at 24px on a
  /// list row, a cover is a wide photograph of food that exists to set a tone.
  /// Stretching one into the other's shape is how a kitchen ends up with a
  /// blurred logo as a banner, or a slice of a photo as a mark.
  ///
  /// Optional. A kitchen that uploads neither still has a page — see
  /// VendorAvatar and the cover fallback on the kitchen screen.
  final String coverUrl;

  /// The kitchen's own number, shown to the player. Not the player's.
  final String phone;

  /// Delivery areas, free text ("عمان - الصويفية"). Display only for now:
  /// the player reads them and decides. Validating an address against a
  /// polygon is a later problem and a worse first version.
  final List<String> areas;

  final bool isActive;

  /// The platform's cut, in percent. Stored on the vendor rather than on the
  /// order so a renegotiated rate does not rewrite history — an order keeps
  /// whatever was agreed the day it was placed (see [MealOrder.commission]).
  final double commissionPercent;

  final double minOrderAmount;
  final DateTime? createdAt;

  // ── Ratings ─────────────────────────────────────────────────────────────
  //
  // Sum and count, not an average.
  //
  // An average cannot be updated without first reading it, which makes two
  // players rating the same kitchen at the same moment a lost write. Sum and
  // count are both increments, and FieldValue.increment is atomic on the
  // server — concurrent raters cannot tread on each other.
  //
  // Both are maintained by a Cloud Function, never by the app: a player has
  // no write access to a kitchen's document, and giving them one so they
  // could bump a counter would hand every signed-in user the ability to
  // rewrite any kitchen's name.

  final int ratingSum;
  final int ratingCount;

  /// Null when nobody has rated yet — NOT 0.
  ///
  /// Zero would render as "0.0 ★", which reads as a terrible kitchen rather
  /// than a new one. The caller has to handle the null, which is the point:
  /// it forces the difference to be shown instead of averaged away.
  double? get ratingAvg => ratingCount == 0 ? null : ratingSum / ratingCount;

  // ── Onboarding & operations (the partnership flow) ─────────────────────
  //
  // status: '' (kitchens made before the flow — treated as active),
  // 'pending_setup' (contract signed, the kitchen is filling its wizard),
  // 'pending_review' (submitted, waiting for the super admin), 'active'.
  // Only an active kitchen is shown to players; see [isLive].
  final String status;

  /// Weekdays the kitchen takes orders, DateTime.weekday values (1 = Monday).
  /// Empty = every day.
  final List<int> openDays;

  /// 'HH:mm'. Empty = not set.
  final String openTime;
  final String closeTime;

  /// Last time of day an order is accepted. Empty = [closeTime], or no limit.
  final String cutoffTime;

  /// How long a normal order takes, shown to the player.
  final int prepMinutes;

  /// 0 = no daily cap.
  final int maxOrdersPerDay;

  final bool deliveryEnabled;
  final bool pickupEnabled;
  final String pickupAddress;

  // Contract terms — set by the super admin, read-only for the kitchen.
  final String settlementCycle; // weekly | biweekly | monthly
  final String settlementMethod; // cash | bank | cliq
  final String cancellationPolicy;
  final DateTime? contractAcceptedAt;

  /// Days the kitchen hit [maxOrdersPerDay], kept by onMealOrderCreated.
  /// Only the fact is public — the counts themselves live in the private
  /// vendors/{id}/stats/daily document, so other kitchens cannot read a
  /// competitor's volume off its profile.
  final List<String> fullDates;

  /// The phone the kitchen signs in with (SMS). Set by createMealVendor or
  /// setVendorLoginPhone; empty for an email-only kitchen.
  final String ownerPhone;

  /// What the super admin asked the kitchen to change when it sent the
  /// activation request back (status 'rejected').
  final String reviewNote;

  bool get isLive =>
      isActive && (status.isEmpty || status == 'active');


  /// Whether a player may order right now, and if not, why — in both
  /// languages. Mirrored on the server by onMealOrderCreated, which cancels
  /// an order that slipped through (two phones at the cap at once).
  ({bool ok, String en, String ar}) canOrderAt(DateTime now) {
    if (!isLive) {
      return (ok: false, en: 'This kitchen is not taking orders', ar: 'المطبخ مش مستقبل طلبات');
    }
    if (openDays.isNotEmpty && !openDays.contains(now.weekday)) {
      return (ok: false, en: 'Closed today', ar: 'المطبخ مسكّر اليوم');
    }
    final last = cutoffTime.isNotEmpty ? cutoffTime : closeTime;
    final lastMin = mealVendorMinutes(last);
    if (lastMin != null && now.hour * 60 + now.minute > lastMin) {
      return (
        ok: false,
        en: 'Orders closed for today (last order $last)',
        ar: 'انتهى وقت الطلب لليوم (آخر طلب $last)',
      );
    }
    if (maxOrdersPerDay > 0 && fullDates.contains(mealVendorDayKey(now))) {
      return (ok: false, en: 'Fully booked today', ar: 'المطبخ وصل حدّه من الطلبات اليوم');
    }
    return (ok: true, en: '', ar: '');
  }

  factory MealVendor.fromMap(String id, Map<String, dynamic> m) => MealVendor(
    id: id,
    name: (m['name'] ?? '') as String,
    description: (m['description'] ?? '') as String,
    logoUrl: (m['logoUrl'] ?? '') as String,
    coverUrl: (m['coverUrl'] ?? '') as String,
    phone: (m['phone'] ?? '') as String,
    areas: ((m['areas'] as List?) ?? const []).map((e) => '$e').toList(),
    isActive: m['isActive'] != false,
    commissionPercent: _d(m['commissionPercent']),
    minOrderAmount: _d(m['minOrderAmount']),
    createdAt: _dt(m['createdAt']),
    ratingSum: (m['ratingSum'] as num?)?.toInt() ?? 0,
    ratingCount: (m['ratingCount'] as num?)?.toInt() ?? 0,
    status: (m['status'] ?? '') as String,
    openDays: ((m['openDays'] as List?) ?? const [])
        .whereType<num>()
        .map((e) => e.toInt())
        .toList(),
    openTime: (m['openTime'] ?? '') as String,
    closeTime: (m['closeTime'] ?? '') as String,
    cutoffTime: (m['cutoffTime'] ?? '') as String,
    prepMinutes: (m['prepMinutes'] as num?)?.toInt() ?? 0,
    maxOrdersPerDay: (m['maxOrdersPerDay'] as num?)?.toInt() ?? 0,
    deliveryEnabled: m['deliveryEnabled'] != false,
    pickupEnabled: m['pickupEnabled'] == true,
    pickupAddress: (m['pickupAddress'] ?? '') as String,
    settlementCycle: (m['settlementCycle'] ?? '') as String,
    settlementMethod: (m['settlementMethod'] ?? '') as String,
    cancellationPolicy: (m['cancellationPolicy'] ?? '') as String,
    contractAcceptedAt: _dt(m['contractAcceptedAt']),
    fullDates: ((m['fullDates'] as List?) ?? const []).map((e) => '$e').toList(),
    ownerPhone: (m['ownerPhone'] ?? '') as String,
    reviewNote: (m['reviewNote'] ?? '') as String,
  );

  Map<String, dynamic> toMap() => {
    'name': name,
    'description': description,
    'logoUrl': logoUrl,
    'coverUrl': coverUrl,
    'phone': phone,
    'areas': areas,
    'isActive': isActive,
    'commissionPercent': commissionPercent,
    'minOrderAmount': minOrderAmount,
    if (createdAt != null) 'createdAt': Timestamp.fromDate(createdAt!),
    // NOT written here on purpose.
    //
    // ratingSum and ratingCount belong to the Cloud Function that keeps
    // them. If toMap included them, any screen that saved a vendor —
    // the kitchen editing its own name, say — would write back whatever
    // count it happened to have loaded, silently reverting every rating
    // submitted since the page opened.
  };
}

// ── Product ───────────────────────────────────────────────────────────────

/// What a kitchen is selling in one listing.
///
/// One type covers a single meal and a yearly subscription alike, because the
/// kitchen decides — it was asked for that way. The difference between them
/// is [durationDays] and [mealsPerDay], not a different model: a single meal
/// is simply 1 day × 1 meal. Splitting them into separate types would mean
/// two menus, two order paths and two sets of rules for one business idea.
enum MealPlanKind {
  singleMeal,
  dayPackage,
  weekly,
  monthly,
  yearly;

  static MealPlanKind fromId(String? v) => MealPlanKind.values.firstWhere(
    (e) => e.id == v,
    orElse: () => MealPlanKind.singleMeal,
  );

  String get id => switch (this) {
    MealPlanKind.singleMeal => 'single_meal',
    MealPlanKind.dayPackage => 'day_package',
    MealPlanKind.weekly => 'weekly',
    MealPlanKind.monthly => 'monthly',
    MealPlanKind.yearly => 'yearly',
  };

  String labelFor(bool isAr) => switch (this) {
    MealPlanKind.singleMeal => isAr ? 'وجبة' : 'Single meal',
    MealPlanKind.dayPackage => isAr ? 'باقة يوم' : 'Full day',
    MealPlanKind.weekly => isAr ? 'اشتراك أسبوعي' : 'Weekly',
    MealPlanKind.monthly => isAr ? 'اشتراك شهري' : 'Monthly',
    MealPlanKind.yearly => isAr ? 'اشتراك سنوي' : 'Yearly',
  };

  /// Default span. The kitchen may override it — a "weekly" box that runs
  /// five working days is a real product.
  int get defaultDays => switch (this) {
    MealPlanKind.singleMeal => 1,
    MealPlanKind.dayPackage => 1,
    MealPlanKind.weekly => 7,
    MealPlanKind.monthly => 30,
    MealPlanKind.yearly => 365,
  };
}

class VendorProduct {
  const VendorProduct({
    required this.id,
    required this.vendorId,
    required this.name,
    required this.kind,
    required this.price,
    this.description = '',
    this.images = const [],
    this.durationDays = 1,
    this.mealsPerDay = 1,
    this.calories = 0,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.ingredients = '',
    this.allergens = const [],
    this.options = const [],
    this.isActive = true,
    this.createdAt,
    this.portion = '',
    this.category = '',
    this.dailyLimit = 0,
    this.soldOutDates = const [],
    this.isDraft = false,
    this.needsReview = false,
    this.bundleMeals = 0,
    this.bundleChoices = const [],
  });

  /// Came from a menu import (photo / PDF / text) and has not been completed
  /// by the kitchen yet: name and price only, no macros or allergens. Always
  /// hidden (isActive false) until the kitchen fills it in and saves.
  final bool isDraft;

  /// The recipe (ingredients) changed and the kitchen has not re-confirmed
  /// calories, macros and allergens since. Hidden from players until it does.
  final bool needsReview;

  /// A weekly bundle: how many meals per week the player picks (e.g. 5
  /// lunches). 0 = not a bundle.
  final int bundleMeals;

  /// The dishes a bundle day may be filled with (vendorProducts ids).
  /// Empty = any visible single meal of this kitchen.
  final List<String> bundleChoices;

  bool get isBundle => bundleMeals > 0;

  final String id;
  final String vendorId;
  final String name;
  final String description;
  final List<String> images;
  final MealPlanKind kind;

  /// Price for the WHOLE listing, not per day. A monthly plan is priced once.
  final double price;

  final int durationDays;
  final int mealsPerDay;

  /// Macros per DAY, so a single meal and a monthly plan can be compared
  /// against the same coach target without the UI dividing anything.
  final int calories;
  final double protein;
  final double carbs;
  final double fat;

  final String ingredients;

  /// Named so a player can avoid them. Free text per entry; a fixed
  /// vocabulary would be wrong in Arabic and wrong for a small kitchen.
  final List<String> allergens;

  /// Paid extras the player may tick. Empty for most listings — a monthly
  /// subscription has nothing to customise — and the UI hides the whole
  /// section when it is.
  final List<ProductOption> options;

  final bool isActive;
  final DateTime? createdAt;

  /// Portion size as the kitchen writes it ("350 غ", "علبة وسط").
  final String portion;

  /// Menu section ("وجبات رئيسية", "سناك").
  final String category;

  /// How many can be sold per day. 0 = no limit.
  final int dailyLimit;

  /// Days this listing sold out, kept by onMealOrderCreated — never
  /// written by the app.
  final List<String> soldOutDates;

  bool soldOutOn(String dateKey) => dailyLimit > 0 && soldOutDates.contains(dateKey);

  double get pricePerDay => durationDays <= 0 ? price : price / durationDays;

  /// How close this is to a daily calorie target, 0..1. Used to sort a menu
  /// against the coach's plan rather than making the player do arithmetic.
  double matchScore(int targetCalories) {
    if (targetCalories <= 0 || calories <= 0) return 0;
    final diff = (calories - targetCalories).abs() / targetCalories;
    return diff >= 1 ? 0 : 1 - diff;
  }

  factory VendorProduct.fromMap(String id, Map<String, dynamic> m) =>
      VendorProduct(
        id: id,
        vendorId: (m['vendorId'] ?? '') as String,
        name: (m['name'] ?? '') as String,
        description: (m['description'] ?? '') as String,
        images: ((m['images'] as List?) ?? const []).map((e) => '$e').toList(),
        kind: MealPlanKind.fromId(m['kind'] as String?),
        price: _d(m['price']),
        durationDays: (m['durationDays'] as num?)?.toInt() ?? 1,
        mealsPerDay: (m['mealsPerDay'] as num?)?.toInt() ?? 1,
        calories: (m['calories'] as num?)?.toInt() ?? 0,
        protein: _d(m['protein']),
        carbs: _d(m['carbs']),
        fat: _d(m['fat']),
        ingredients: (m['ingredients'] ?? '') as String,
        allergens: ((m['allergens'] as List?) ?? const [])
            .map((e) => '$e')
            .toList(),
        options: ((m['options'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ProductOption.fromMap(Map<String, dynamic>.from(e)))
            .toList(),
        isActive: m['isActive'] != false,
        createdAt: _dt(m['createdAt']),
        portion: (m['portion'] ?? '') as String,
        category: (m['category'] ?? '') as String,
        dailyLimit: (m['dailyLimit'] as num?)?.toInt() ?? 0,
        soldOutDates: ((m['soldOutDates'] as List?) ?? const []).map((e) => '$e').toList(),
        isDraft: m['isDraft'] == true,
        needsReview: m['needsReview'] == true,
        bundleMeals: (m['bundleMeals'] as num?)?.toInt() ?? 0,
        bundleChoices:
            ((m['bundleChoices'] as List?) ?? const []).map((e) => '$e').toList(),
      );

  Map<String, dynamic> toMap() => {
    'vendorId': vendorId,
    'name': name,
    'description': description,
    'images': images,
    'kind': kind.id,
    'price': price,
    'durationDays': durationDays,
    'mealsPerDay': mealsPerDay,
    'calories': calories,
    'protein': protein,
    'carbs': carbs,
    'fat': fat,
    'ingredients': ingredients,
    'allergens': allergens,
    'options': options.map((o) => o.toMap()).toList(),
    'isActive': isActive,
    'portion': portion,
    'category': category,
    'dailyLimit': dailyLimit,
    'isDraft': isDraft,
    'needsReview': needsReview,
    'bundleMeals': bundleMeals,
    'bundleChoices': bundleChoices,
    'createdAt': createdAt == null
        ? FieldValue.serverTimestamp()
        : Timestamp.fromDate(createdAt!),
  };
}

// ── Product options ───────────────────────────────────────────────────────

/// A paid extra on one listing: "garlic bread +2 JD".
///
/// WHY CALORIES ARE ON IT
/// ──────────────────────
/// Every other app treats an add-on as a price. Here a meal's whole claim is
/// that it lands near a number a coach wrote down — and two pieces of garlic
/// bread move that number. An add-on without calories would let a player
/// assemble something 400 kcal over their plan while the screen still says
/// "matches your plan", which is worse than not showing the match at all.
///
/// Zero is allowed and means "nothing worth counting" (a sauce swap), not
/// "unknown".
class ProductOption {
  const ProductOption({required this.name, this.price = 0, this.calories = 0});

  final String name;
  final double price;
  final int calories;

  factory ProductOption.fromMap(Map<String, dynamic> m) => ProductOption(
    name: (m['name'] ?? '') as String,
    price: _d(m['price']),
    calories: (m['calories'] as num?)?.toInt() ?? 0,
  );

  Map<String, dynamic> toMap() => {
    'name': name,
    'price': price,
    'calories': calories,
  };
}

// ── Order ─────────────────────────────────────────────────────────────────

/// One listing inside an order, with whatever extras were ticked.
///
/// WHY AN ORDER HAS LINES NOW
/// ──────────────────────────
/// It used to be one listing per order. A cart — several dishes from one
/// kitchen, one delivery — cannot be expressed that way without writing
/// several orders that happen to share an address, which the kitchen would
/// receive as several separate jobs and the player would pay delivery on
/// several times.
///
/// The names and prices are COPIED, not referenced. A kitchen that renames a
/// dish or raises its price next week must not rewrite what someone already
/// agreed to pay — the same reason deleting a listing does not disturb an
/// order that was already placed.
class MealOrderLine {
  const MealOrderLine({
    required this.productId,
    required this.productName,
    required this.unitPrice,
    required this.quantity,
    this.productImage = '',
    this.kind = MealPlanKind.singleMeal,
    this.durationDays = 1,
    this.calories = 0,
    this.options = const [],
    this.note = '',
  });

  final String productId;
  final String productName;
  final String productImage;
  final MealPlanKind kind;
  final int durationDays;

  /// Per-day calories of the listing itself, before options.
  final int calories;

  final double unitPrice;
  final int quantity;
  final List<ProductOption> options;

  /// What this dish in particular needs: "no onions", "extra spicy".
  ///
  /// WHY PER LINE AND NOT ONE NOTE ON THE ORDER
  /// ──────────────────────────────────────────
  /// An order can carry three dishes. "No onions" written once at the bottom
  /// does not say which of them — the kitchen either asks, guesses, or applies
  /// it to all three. Attached to the dish, it arrives where it is cooked.
  ///
  /// NOT the place for an allergy. An allergy is about the person, not the
  /// dish, and belongs where it cannot be forgotten — see MealOrder.allergies.
  final String note;

  /// Price of one unit including its extras.
  double get unitWithOptions =>
      unitPrice + options.fold<double>(0, (s, o) => s + o.price);

  double get lineTotal => unitWithOptions * quantity;

  /// Calories of one unit including its extras — what the plan is judged on.
  int get caloriesWithOptions =>
      calories + options.fold<int>(0, (s, o) => s + o.calories);

  factory MealOrderLine.fromMap(Map<String, dynamic> m) => MealOrderLine(
    productId: (m['productId'] ?? '') as String,
    productName: (m['productName'] ?? '') as String,
    productImage: (m['productImage'] ?? '') as String,
    kind: MealPlanKind.fromId(m['kind'] as String?),
    durationDays: (m['durationDays'] as num?)?.toInt() ?? 1,
    calories: (m['calories'] as num?)?.toInt() ?? 0,
    unitPrice: _d(m['unitPrice']),
    quantity: (m['quantity'] as num?)?.toInt() ?? 1,
    options: ((m['options'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => ProductOption.fromMap(Map<String, dynamic>.from(e)))
        .toList(),
    note: (m['note'] ?? '') as String,
  );

  Map<String, dynamic> toMap() => {
    'note': note,
    'productId': productId,
    'productName': productName,
    'productImage': productImage,
    'kind': kind.id,
    'durationDays': durationDays,
    'calories': calories,
    'unitPrice': unitPrice,
    'quantity': quantity,
    'options': options.map((o) => o.toMap()).toList(),
  };
}

enum MealOrderStatus {
  placed,
  accepted,
  preparing,

  /// Cooked and waiting — for the player to collect, or for the driver.
  ready,
  outForDelivery,
  delivered,
  cancelled;

  static MealOrderStatus fromId(String? v) => MealOrderStatus.values.firstWhere(
    (e) => e.id == v,
    orElse: () => MealOrderStatus.placed,
  );

  String get id => switch (this) {
    MealOrderStatus.placed => 'placed',
    MealOrderStatus.accepted => 'accepted',
    MealOrderStatus.preparing => 'preparing',
    MealOrderStatus.ready => 'ready',
    MealOrderStatus.outForDelivery => 'out_for_delivery',
    MealOrderStatus.delivered => 'delivered',
    MealOrderStatus.cancelled => 'cancelled',
  };

  String labelFor(bool isAr) => switch (this) {
    MealOrderStatus.placed => isAr ? 'بانتظار القبول' : 'Placed',
    MealOrderStatus.accepted => isAr ? 'مقبول' : 'Accepted',
    MealOrderStatus.preparing => isAr ? 'قيد التحضير' : 'Preparing',
    MealOrderStatus.ready => isAr ? 'جاهز' : 'Ready',
    MealOrderStatus.outForDelivery => isAr ? 'بالطريق' : 'On the way',
    MealOrderStatus.delivered => isAr ? 'تم التسليم' : 'Delivered',
    MealOrderStatus.cancelled => isAr ? 'ملغى' : 'Cancelled',
  };

  /// The player may withdraw only before a kitchen has committed to cooking.
  /// Mirrored in firestore.rules — the rule is what enforces it; this only
  /// keeps the button from being offered when it would be refused.
  bool get playerCanCancel => this == MealOrderStatus.placed;
}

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
        .whereType<Map>()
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
        .whereType<Map>()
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
