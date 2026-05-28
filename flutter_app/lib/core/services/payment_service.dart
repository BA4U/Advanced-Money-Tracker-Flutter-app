import 'package:flutter/foundation.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:adapty_flutter/adapty_flutter.dart';

/// A Unified Payment Service that handles:
/// - Razorpay for Web/Browser
/// - Adapty for Android/iOS (In-App Purchases)
class PaymentService {
  late Razorpay _razorpay;
  final void Function(String tierId)? onPaymentSuccess;
  final void Function(String message)? onPaymentError;

  PaymentService({this.onPaymentSuccess, this.onPaymentError}) {
    // Razorpay is used on Web or during Mobile testing
    _initRazorpay();
  }

  void _initRazorpay() {
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handleRazorpaySuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handleRazorpayError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, (ExternalWalletResponse res) {});
  }

  void dispose() {
    _razorpay.clear();
  }

  /// Entry point for upgrading
  Future<void> startUpgrade({
    required String tierId,
    required double amount,
    required String name,
    required String email,
    String? userId,
  }) async {
    // 1. If we are on Web, always use Razorpay
    if (kIsWeb) {
      _openRazorpay(amount, tierId, name, email, userId);
      return;
    }

    // 2. If we are on Mobile (Production), use Adapty
    // In debug mode on mobile, you can still test with Razorpay if preferred,
    // but the professional way is to use Adapty Paywalls.
    try {
      // Fetch the paywall from Adapty
      final paywall = await Adapty().getPaywall(placementId: 'premium_access'); // Use your Placement ID from Adapty
      final products = await Adapty().getPaywallProducts(paywall: paywall);
      
      // Find the product matching our tierId
      final product = products.firstWhere((p) => p.vendorProductId == tierId);
      
      final result = await Adapty().makePurchase(product: product);
      if (result != null) {
        onPaymentSuccess?.call(tierId);
      }
    } catch (e) {
      debugPrint('Adapty Purchase Error: $e. Falling back to Razorpay for debug.');
      // Fallback to Razorpay for testing on mobile if Adapty isn't fully configured yet
      _openRazorpay(amount, tierId, name, email, userId);
    }
  }

  void _openRazorpay(double amount, String tierId, String name, String email, String? userId) {
    final options = {
      'key': dotenv.env['RAZORPAY_KEY_ID'] ?? '',
      'amount': (amount * 100).toInt(),
      'name': 'Money Tracker',
      'description': 'Upgrade to $tierId',
      'currency': 'INR',
      'prefill': {
        'contact': '9999999999',
        'email': email,
      },
      'notes': {
        'userId': userId ?? 'anonymous',
        'tierId': tierId,
      },
      'theme': {'color': '#FF9800'}
    };

    try {
      _razorpay.open(options);
    } catch (e) {
      onPaymentError?.call('Could not open payment gateway');
    }
  }

  void _handleRazorpaySuccess(PaymentSuccessResponse response) {
    onPaymentSuccess?.call('premium');
  }

  void _handleRazorpayError(PaymentFailureResponse response) {
    onPaymentError?.call(response.message ?? 'Payment Failed');
  }
}

final paymentServiceProvider = Provider<PaymentService>((ref) {
  final service = PaymentService();
  ref.onDispose(() => service.dispose());
  return service;
});
