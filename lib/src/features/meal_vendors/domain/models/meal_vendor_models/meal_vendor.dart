part of '../meal_vendor_models.dart';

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
            .whereType<Map<dynamic, dynamic>>()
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
        .whereType<Map<dynamic, dynamic>>()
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
