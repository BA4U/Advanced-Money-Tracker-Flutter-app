import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:cloud_functions/cloud_functions.dart';

class PlatformPaymentImpl {
  late Razorpay _razorpay;
  final void Function(String tierId)? onPaymentSuccess;
  final void Function(String message)? onPaymentError;
  String? _pendingTierId;

  PlatformPaymentImpl({this.onPaymentSuccess, this.onPaymentError}) {
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handleSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handleError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
  }

  void dispose() => _razorpay.clear();

  Future<void> startUpgrade({
    required String tierId,
    required double amount,
    required String name,
    required String email,
    String? userId,
  }) async {
    final key = dotenv.env['RAZORPAY_KEY_ID'] ?? '';

    if (key.isEmpty || key == 'YOUR_RAZORPAY_KEY_ID_HERE') {
      onPaymentError?.call('Payment is not configured. Please contact support.');
      return;
    }

    _pendingTierId = tierId;
    final amountInPaise = (amount * 100).round();

    try {
      // Step 1 — Create order server-side (required for live payments)
      final result = await FirebaseFunctions.instance
          .httpsCallable('createRazorpayOrder')
          .call({
        'amount': amountInPaise,
        'tierId': tierId,
        'userId': userId ?? 'anonymous',
      });

      final orderId = result.data['orderId'] as String;

      // Step 2 — Open checkout with the signed order_id
      final options = {
        'key': key,
        'order_id': orderId,
        'amount': amountInPaise,
        'name': 'Advanced Money Tracker',
        'description': '$name Plan — Monthly Subscription',
        'currency': 'INR',
        'prefill': {
          'email': email,
          'name': name,
        },
        'notes': {
          'userId': userId ?? 'anonymous',
          'tierId': tierId,
        },
        'theme': {'color': '#FF9800'},
        'retry': {'enabled': true, 'max_count': 2},
      };

      _razorpay.open(options);
    } catch (e) {
      onPaymentError?.call('Could not start payment. Please try again.\n$e');
      _pendingTierId = null;
    }
  }

  void _handleSuccess(PaymentSuccessResponse response) {
    // Webhook handles the actual upgrade — this just shows the success UI
    onPaymentSuccess?.call(_pendingTierId ?? 'premium');
    _pendingTierId = null;
  }

  void _handleError(PaymentFailureResponse response) {
    if (response.code == 2) {
      onPaymentError?.call('Payment was cancelled.');
    } else {
      onPaymentError?.call(response.message ?? 'Payment failed. Please try again.');
    }
    _pendingTierId = null;
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    onPaymentSuccess?.call(_pendingTierId ?? 'premium');
    _pendingTierId = null;
  }
}
