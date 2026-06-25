import 'package:flutter/material.dart';

class SubscriptionTier {
  final String id;
  final String name;
  final double price; // Current monthly price
  final double? originalPrice; // Original monthly price (null = no discount)
  final double? yearlyPrice;
  final double? originalYearlyPrice; // Original yearly price (null = no discount)
  final String currency;
  final String billingCycle;
  final List<String> features;
  final Map<String, dynamic> styleConfig;
  final String description;
  final String? badge;
  final String? offerLabel; // e.g. "50% OFF", "LIMITED TIME"
  final int? offerEndsAt; // Unix ms timestamp when offer ends

  SubscriptionTier({
    required this.id,
    required this.name,
    required this.price,
    this.originalPrice,
    this.yearlyPrice,
    this.originalYearlyPrice,
    required this.currency,
    required this.billingCycle,
    required this.features,
    this.styleConfig = const {},
    this.description = '',
    this.badge,
    this.offerLabel,
    this.offerEndsAt,
  });

  /// Discount percentage for monthly pricing (null if no discount).
  int? get monthlyDiscountPercent {
    if (originalPrice == null || originalPrice! <= price) return null;
    return ((originalPrice! - price) / originalPrice! * 100).round();
  }

  /// Discount percentage for yearly pricing (null if no discount).
  int? get yearlyDiscountPercent {
    if (originalYearlyPrice == null || originalYearlyPrice! <= (yearlyPrice ?? 0)) return null;
    return ((originalYearlyPrice! - (yearlyPrice ?? 0)) / originalYearlyPrice! * 100).round();
  }

  /// Whether this tier currently has a discount active.
  bool get hasDiscount => monthlyDiscountPercent != null || yearlyDiscountPercent != null;

  factory SubscriptionTier.fromMap(Map<String, dynamic> map, String docId) {
    return SubscriptionTier(
      id: docId,
      name: map['name'] as String? ?? '',
      price: (map['price'] as num? ?? 0).toDouble(),
      originalPrice: (map['originalPrice'] as num?)?.toDouble(),
      yearlyPrice: (map['yearly_price'] as num?)?.toDouble(),
      originalYearlyPrice: (map['originalYearlyPrice'] as num?)?.toDouble(),
      currency: map['currency'] as String? ?? 'INR',
      billingCycle: map['billing_cycle'] as String? ?? 'monthly',
      features: List<String>.from(map['features'] ?? []),
      styleConfig: Map<String, dynamic>.from(map['style_config'] ?? {}),
      description: map['description'] as String? ?? '',
      badge: map['badge'] as String?,
      offerLabel: map['offerLabel'] as String?,
      offerEndsAt: (map['offerEndsAt'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'price': price,
      'originalPrice': originalPrice,
      'yearly_price': yearlyPrice,
      'originalYearlyPrice': originalYearlyPrice,
      'currency': currency,
      'billing_cycle': billingCycle,
      'features': features,
      'style_config': styleConfig,
      'description': description,
      'badge': badge,
      'offerLabel': offerLabel,
      'offerEndsAt': offerEndsAt,
    };
  }

  Color get tierColor {
    final hexColor = styleConfig['color'] as String?;
    if (hexColor == null) return Colors.blue;
    return Color(int.parse(hexColor.replaceAll('#', '0xFF')));
  }

  bool get isGlowing => styleConfig['is_glowing'] as bool? ?? false;
}
