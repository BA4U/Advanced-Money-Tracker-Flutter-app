import 'package:flutter/foundation.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

class RevenueCatService {
  static const String premiumEntitlementId = 'premium';
  static const String proEntitlementId = 'pro';
  // Google Play public API key (no App Store app exists in RevenueCat yet —
  // add an `appl_...` key here behind a platform check if/when iOS ships).
  static const String apiKey = 'goog_adBLQewuFqSuLDNcOjLDLTmeSwg';

  void Function(CustomerInfo)? onCustomerInfoUpdated;
  CustomerInfoUpdateListener? _listener;

  void dispose() {
    if (_listener != null) {
      Purchases.removeCustomerInfoUpdateListener(_listener!);
      _listener = null;
    }
  }

  void startListening() {
    _listener = (customerInfo) {
      onCustomerInfoUpdated?.call(customerInfo);
    };
    Purchases.addCustomerInfoUpdateListener(_listener!);
  }

  Future<Offerings?> getOfferings() async {
    try {
      return await Purchases.getOfferings();
    } catch (e) {
      debugPrint('RevenueCat getOfferings error: $e');
      return null;
    }
  }

  Future<CustomerInfo?> getCustomerInfo() async {
    try {
      return await Purchases.getCustomerInfo();
    } catch (e) {
      debugPrint('RevenueCat getCustomerInfo error: $e');
      return null;
    }
  }

  bool hasEntitlement(CustomerInfo customerInfo) {
    return customerInfo.entitlements.all[premiumEntitlementId]?.isActive == true ||
        customerInfo.entitlements.all[proEntitlementId]?.isActive == true;
  }

  /// Returns the id of the highest active entitlement ('pro' beats 'premium'),
  /// or null if the user has no active entitlement.
  String? activeEntitlementId(CustomerInfo customerInfo) {
    if (customerInfo.entitlements.all[proEntitlementId]?.isActive == true) {
      return proEntitlementId;
    }
    if (customerInfo.entitlements.all[premiumEntitlementId]?.isActive == true) {
      return premiumEntitlementId;
    }
    return null;
  }

  String getTier(CustomerInfo customerInfo) {
    if (customerInfo.entitlements.all[proEntitlementId]?.isActive == true) {
      return 'pro';
    }
    if (customerInfo.entitlements.all[premiumEntitlementId]?.isActive == true) {
      return 'premium';
    }
    return 'free';
  }

  String? getActiveProductId(CustomerInfo customerInfo) {
    final pro = customerInfo.entitlements.all[proEntitlementId];
    if (pro?.isActive == true) return pro?.productIdentifier;
    final premium = customerInfo.entitlements.all[premiumEntitlementId];
    if (premium?.isActive == true) return premium?.productIdentifier;
    return null;
  }

  String mapProductToTier(String? productId) {
    if (productId == null) return 'free';
    if (productId == 'promax_monthly' || productId == 'promax_yearly') return 'pro';
    if (productId == 'savvy_monthly' || productId == 'savvy_yearly') return 'premium';
    return 'free';
  }

  String mapProductToBillingCycle(String? productId) {
    if (productId == null) return 'monthly';
    if (productId == 'savvy_yearly' || productId == 'promax_yearly') return 'yearly';
    return 'monthly';
  }

  int? getExpiryMillis(CustomerInfo customerInfo) {
    final pro = customerInfo.entitlements.all[proEntitlementId];
    final premium = customerInfo.entitlements.all[premiumEntitlementId];
    final entitlement = pro?.isActive == true ? pro : premium;
    final dateString = entitlement?.expirationDate;
    if (dateString == null) return null;
    return DateTime.tryParse(dateString)?.millisecondsSinceEpoch;
  }

  Future<CustomerInfo> purchasePackage(Package package) async {
    try {
      final result = await Purchases.purchasePackage(package);
      return result.customerInfo;
    } catch (e) {
      debugPrint('RevenueCat purchase error: $e');
      rethrow;
    }
  }

  Future<CustomerInfo> restorePurchases() async {
    try {
      return await Purchases.restorePurchases();
    } catch (e) {
      debugPrint('RevenueCat restore error: $e');
      rethrow;
    }
  }
}
