import 'package:flutter/material.dart';

class SubscriptionTier {
  final String id;
  final String name;
  final double price; // Monthly price
  final double? yearlyPrice;
  final String currency;
  final String billingCycle;
  final List<String> features;
  final Map<String, dynamic> styleConfig;
  final String description;
  final String? badge;

  SubscriptionTier({
    required this.id,
    required this.name,
    required this.price,
    this.yearlyPrice,
    required this.currency,
    required this.billingCycle,
    required this.features,
    this.styleConfig = const {},
    this.description = '',
    this.badge,
  });

  factory SubscriptionTier.fromMap(Map<String, dynamic> map, String docId) {
    return SubscriptionTier(
      id: docId,
      name: map['name'] as String? ?? '',
      price: (map['price'] as num? ?? 0).toDouble(),
      yearlyPrice: (map['yearly_price'] as num?)?.toDouble(),
      currency: map['currency'] as String? ?? 'INR',
      billingCycle: map['billing_cycle'] as String? ?? 'monthly',
      features: List<String>.from(map['features'] ?? []),
      styleConfig: Map<String, dynamic>.from(map['style_config'] ?? {}),
      description: map['description'] as String? ?? '',
      badge: map['badge'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'price': price,
      'yearly_price': yearlyPrice,
      'currency': currency,
      'billing_cycle': billingCycle,
      'features': features,
      'style_config': styleConfig,
      'description': description,
      'badge': badge,
    };
  }

  Color get tierColor {
    final hexColor = styleConfig['color'] as String?;
    if (hexColor == null) return Colors.blue;
    return Color(int.parse(hexColor.replaceAll('#', '0xFF')));
  }

  bool get isGlowing => styleConfig['is_glowing'] as bool? ?? false;
}
