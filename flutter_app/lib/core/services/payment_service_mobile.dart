import 'package:flutter/foundation.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

class PlatformPaymentImpl {
  late Razorpay _razorpay;
  final void Function(String tierId, {Map<String, dynamic>? paymentData})? onPaymentSuccess;
  final void Function(String message)? onPaymentError;
  final void Function()? onVerificationStarted;
  String? _pendingTierId;

  PlatformPaymentImpl({this.onPaymentSuccess, this.onPaymentError, this.onVerificationStarted}) {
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
    required String keyId,
    String? userId,
  }) async {
    if (keyId.isEmpty || keyId.contains('placeholder')) {
      onPaymentError?.call('Payment is not configured. Please contact support.');
      return;
    }

    // Free plan — nothing to pay
    if (amount <= 0) {
      onPaymentSuccess?.call(tierId);
      return;
    }

    _pendingTierId = tierId;
    onVerificationStarted?.call();

    try {
      // Direct Amount-based Payment (No Cloud Functions)
      // Note: This is less secure as amount is client-side, 
      // but it's the "Free/No-Functions" approach.
      var options = {
        'key': keyId,
        'amount': (amount * 100).toInt(), // Amount is in paise
        'name': 'Advanced Money Tracker',
        'description': '${tierId.toUpperCase()} Plan Upgrade',
        'timeout': 300, // in seconds
        'prefill': {
          'contact': '', 
          'email': email,
          'name': name,
        },
        'notes': {
          'userId': userId ?? 'anonymous',
          'tierId': tierId,
        },
        'theme': {
          'color': '#FF9800',
        }
      };

      _razorpay.open(options);
    } catch (e) {
      debugPrint('Razorpay Error: $e');
      onPaymentError?.call('Could not start payment. Please try again.');
      _pendingTierId = null;
    }
  }

  void _handleSuccess(PaymentSuccessResponse response) {
    onPaymentSuccess?.call(_pendingTierId ?? 'premium', paymentData: {
      'payment_id': response.paymentId,
      'order_id': response.orderId,
      'signature': response.signature,
    });
    _pendingTierId = null;
  }

  void _handleError(PaymentFailureResponse response) {
    // response.code: 2 is User Cancelled
    if (response.code == 2) {
      onPaymentError?.call('Payment cancelled.');
    } else {
      onPaymentError?.call(response.message ?? 'Payment failed. Please try again.');
    }
    _pendingTierId = null;
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    onPaymentSuccess?.call(_pendingTierId ?? 'premium', paymentData: {
      'external_wallet': response.walletName,
    });
    _pendingTierId = null;
  }
}
