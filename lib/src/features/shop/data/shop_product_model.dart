import 'package:cloud_firestore/cloud_firestore.dart';

/// A single Nexus Shop product. Central catalog — not gym-scoped — managed
/// exclusively by Super Admin, purchased by players from any gym, picked up
/// in person at their own gym.
class ShopProduct {
  final String id;
  final String name;
  final String description;
  final double price; // JOD, before discount
  final double discountPercent; // 0-100
  final List<String> images;
  final String category;
  final int stock;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ShopProduct({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    this.discountPercent = 0,
    this.images = const [],
    this.category = '',
    this.stock = 0,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  bool get hasDiscount => discountPercent > 0;

  double get effectivePrice =>
      double.parse((price * (1 - discountPercent / 100)).toStringAsFixed(3));

  bool get isSoldOut => stock <= 0;

  String get primaryImage => images.isNotEmpty ? images.first : '';

  factory ShopProduct.fromMap(String id, Map<String, dynamic> map) {
    return ShopProduct(
      id: id,
      name: map['name'] as String? ?? '',
      description: map['description'] as String? ?? '',
      price: (map['price'] as num?)?.toDouble() ?? 0,
      discountPercent: (map['discountPercent'] as num?)?.toDouble() ?? 0,
      images: (map['images'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      category: map['category'] as String? ?? '',
      stock: (map['stock'] as num?)?.toInt() ?? 0,
      isActive: map['isActive'] as bool? ?? true,
      createdAt: _parseDate(map['createdAt']),
      updatedAt: _parseDate(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name.trim(),
        'description': description.trim(),
        'price': price,
        'discountPercent': discountPercent,
        'images': images,
        'category': category.trim(),
        'stock': stock,
        'isActive': isActive,
        'updatedAt': FieldValue.serverTimestamp(),
      };

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    return null;
  }
}

/// A player's purchase of a shop product — paid via Stripe, delivered to the
/// address/phone the buyer supplied at checkout (no gym pickup).
class ShopOrder {
  final String id;
  final String uid;
  final String buyerName;
  final String gymId; // informational only — buyer's own gym, not a fulfillment location
  final String deliveryAddress;
  final String deliveryPhone;
  final String productId;
  final String productName;
  final String productImage;
  final double unitPrice;
  final int quantity;
  final double totalAmount;
  final String status; // pending_delivery | preparing | delivered | cancelled
  final bool stockIssue;
  final bool refunded;
  final bool refundFailed;
  final DateTime? createdAt;
  final DateTime? deliveredAt;
  final String? deliveredByName;
  final DateTime? cancelledAt;
  final bool cancelRequested;
  final DateTime? cancelRequestedAt;
  final DateTime? cancelRejectedAt;

  const ShopOrder({
    required this.id,
    required this.uid,
    required this.buyerName,
    required this.gymId,
    required this.deliveryAddress,
    required this.deliveryPhone,
    required this.productId,
    required this.productName,
    required this.productImage,
    required this.unitPrice,
    required this.quantity,
    required this.totalAmount,
    required this.status,
    this.stockIssue = false,
    this.refunded = false,
    this.refundFailed = false,
    this.createdAt,
    this.deliveredAt,
    this.deliveredByName,
    this.cancelledAt,
    this.cancelRequested = false,
    this.cancelRequestedAt,
    this.cancelRejectedAt,
  });

  bool get isDelivered => status == 'delivered';
  bool get isPreparing => status == 'preparing';
  bool get isCancelled => status == 'cancelled';

  /// Player can still ask to cancel — not yet delivered, and no
  /// cancellation request already sitting with the Super Admin.
  bool get canRequestCancellation =>
      !isDelivered && !isCancelled && !cancelRequested;

  factory ShopOrder.fromMap(String id, Map<String, dynamic> map) {
    return ShopOrder(
      id: id,
      uid: map['uid'] as String? ?? '',
      buyerName: map['buyerName'] as String? ?? '',
      gymId: map['gymId'] as String? ?? '',
      deliveryAddress: map['deliveryAddress'] as String? ?? '',
      deliveryPhone: map['deliveryPhone'] as String? ?? '',
      productId: map['productId'] as String? ?? '',
      productName: map['productName'] as String? ?? '',
      productImage: map['productImage'] as String? ?? '',
      unitPrice: (map['unitPrice'] as num?)?.toDouble() ?? 0,
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
      totalAmount: (map['totalAmount'] as num?)?.toDouble() ?? 0,
      status: map['status'] as String? ?? 'pending_delivery',
      stockIssue: map['stockIssue'] as bool? ?? false,
      refunded: map['refunded'] as bool? ?? false,
      refundFailed: map['refundFailed'] as bool? ?? false,
      createdAt: _parseDate(map['createdAt']),
      deliveredAt: _parseDate(map['deliveredAt']),
      deliveredByName: map['deliveredByName'] as String?,
      cancelledAt: _parseDate(map['cancelledAt']),
      cancelRequested: map['cancelRequested'] as bool? ?? false,
      cancelRequestedAt: _parseDate(map['cancelRequestedAt']),
      cancelRejectedAt: _parseDate(map['cancelRejectedAt']),
    );
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    return null;
  }
}
