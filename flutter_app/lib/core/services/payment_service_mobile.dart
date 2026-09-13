import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:purchases_ui_flutter/purchases_ui_flutter.dart';
import 'revenuecat_service.dart';

class PlatformPaymentImpl {
  final RevenueCatService _rc = RevenueCatService();
  final void Function(String tierId, {Map<String, dynamic>? paymentData})? onPaymentSuccess;
  final void Function(String message)? onPaymentError;
  final void Function()? onVerificationStarted;
  final void Function()? onEntitlementLost;

  bool _hadEntitlement = false;

  PlatformPaymentImpl({this.onPaymentSuccess, this.onPaymentError, this.onVerificationStarted, this.onEntitlementLost}) {
    _rc.startListening();
    _rc.onCustomerInfoUpdated = _onCustomerInfoUpdated;
  }

  void dispose() => _rc.dispose();

  String _expectedProductId(String tierId, String billingCycle) {
    final isYearly = billingCycle == 'yearly';
    if (tierId == 'pro') {
      return isYearly ? 'promax_yearly' : 'promax_monthly';
    }
    return isYearly ? 'savvy_yearly' : 'savvy_monthly';
  }

  void _onCustomerInfoUpdated(CustomerInfo customerInfo) {
    final hasEntitlement = _rc.hasEntitlement(customerInfo);
    if (hasEntitlement && !_hadEntitlement) {
      final productId = _rc.getActiveProductId(customerInfo);
      final tierId = _rc.mapProductToTier(productId);
      final expiresAt = _rc.getExpiryMillis(customerInfo);
      onPaymentSuccess?.call(tierId, paymentData: {
        'productId': productId,
        'expiresAt': expiresAt,
        'source': 'revenuecat',
        'restored': true,
      });
    } else if (!hasEntitlement && _hadEntitlement) {
      // Entitlement lost — subscription expired or was revoked
      onEntitlementLost?.call();
    }
    _hadEntitlement = hasEntitlement;
  }

  Future<void> startUpgrade({
    required String tierId,
    required double amount,
    required String name,
    required String email,
    required String keyId,
    String? userId,
    String billingCycle = 'monthly',
  }) async {
    onVerificationStarted?.call();

    try {
      final offerings = await _rc.getOfferings();
      final offering = offerings?.current;
      if (offering == null) {
        onPaymentError?.call('No plans available. Please try again later.');
        return;
      }

      // Pick the package that actually matches the tier + billing cycle the
      // user selected, instead of blindly buying the first one returned.
      final expectedProductId = _expectedProductId(tierId, billingCycle);
      final package = offering.availablePackages.firstWhere(
        (p) => p.storeProduct.identifier.split(':').first == expectedProductId,
        orElse: () => offering.availablePackages.first,
      );
      if (package.storeProduct.identifier.split(':').first != expectedProductId) {
        debugPrint(
          'RevenueCat: requested $expectedProductId not found in offering, '
          'falling back to ${package.storeProduct.identifier}',
        );
      }

      final customerInfo = await _rc.purchasePackage(package);
      _hadEntitlement = true;
      // Firestore sync is NOT done here — PremiumNotifier's own
      // CustomerInfo listener (premium_provider.dart) is the single owner
      // of that write for mobile, since it fires on this exact same
      // RevenueCat event. Calling _syncToFirestore here too would call
      // syncRevenueCatEntitlement twice for one purchase.

      final productId = _rc.getActiveProductId(customerInfo);
      final mappedTier = _rc.mapProductToTier(productId);
      onPaymentSuccess?.call(mappedTier, paymentData: {
        'productId': productId,
        'expiresAt': _rc.getExpiryMillis(customerInfo),
        'source': 'revenuecat',
      });
    } on PlatformException catch (e) {
      if (PurchasesErrorHelper.getErrorCode(e) == PurchasesErrorCode.purchaseCancelledError) {
        onPaymentError?.call('Purchase cancelled.');
      } else {
        debugPrint('RevenueCat purchase error: $e');
        onPaymentError?.call('Purchase failed. Please try again.');
      }
    } catch (e) {
      debugPrint('RevenueCat purchase error: $e');
      onPaymentError?.call('Purchase failed. Please try again.');
    }
  }

  Future<void> presentPaywall() async {
    try {
      final result = await RevenueCatUI.presentPaywall();
      if (result == PaywallResult.error) {
        onPaymentError?.call('Could not load purchase options.');
      }
    } catch (e) {
      debugPrint('RevenueCat paywall error: $e');
      onPaymentError?.call('Could not load purchase options.');
    }
  }

  Future<void> presentPaywallIfNeeded() async {
    try {
      // RevenueCatUI.presentPaywallIfNeeded only checks a single entitlement
      // identifier, but this app has two ('premium' and 'pro') — a pro user
      // who doesn't also hold the 'premium' entitlement in RevenueCat's
      // dashboard config would otherwise see the paywall again. Check both
      // ourselves via the already-correct hasEntitlement(), then only show
      // the full paywall (not the "if needed" variant) when actually needed.
      final info = await _rc.getCustomerInfo();
      if (info != null && _rc.hasEntitlement(info)) return;
      await RevenueCatUI.presentPaywall();
    } catch (e) {
      debugPrint('RevenueCat paywallIfNeeded error: $e');
    }
  }

  Future<CustomerInfo> restorePurchases() => _rc.restorePurchases();

  Future<CustomerInfo?> getCustomerInfo() => _rc.getCustomerInfo();
}
