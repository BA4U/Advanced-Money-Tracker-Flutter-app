import 'package:flutter_riverpod/flutter_riverpod.dart';
// Conditional imports to prevent "poison" mobile packages from being seen by Web compiler
import 'payment_service_mobile.dart' 
    if (dart.library.js_interop) 'payment_service_web.dart';

class PaymentService {
  final PlatformPaymentImpl _impl;
  
  PaymentService({
    void Function(String, {Map<String, dynamic>? paymentData})? onPaymentSuccess,
    void Function(String)? onPaymentError, 
    void Function()? onVerificationStarted,
    void Function()? onEntitlementLost,
  }) : _impl = PlatformPaymentImpl(
          onPaymentSuccess: onPaymentSuccess, 
          onPaymentError: onPaymentError,
          onVerificationStarted: onVerificationStarted,
          onEntitlementLost: onEntitlementLost,
        );

  void dispose() => _impl.dispose();

  Future<void> presentPaywall() => _impl.presentPaywall();

  Future<void> presentPaywallIfNeeded() => _impl.presentPaywallIfNeeded();

  Future<void> startUpgrade({
    required String tierId,
    required double amount,
    required String name,
    required String email,
    required String keyId,
    String? userId,
    String billingCycle = 'monthly',
  }) {
    return _impl.startUpgrade(
      tierId: tierId,
      amount: amount,
      name: name,
      email: email,
      keyId: keyId,
      userId: userId,
      billingCycle: billingCycle,
    );
  }
}

final paymentServiceProvider = Provider<PaymentService>((ref) {
  final service = PaymentService();
  ref.onDispose(() => service.dispose());
  return service;
});
