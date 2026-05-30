import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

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
      onPaymentError?.call('Payment is not configured yet. Please contact support.');
      return;
    }

    _pendingTierId = tierId;

    final options = {
      'key': key,
      'amount': (amount * 100).toInt(), // Razorpay expects paise (₹1 = 100 paise)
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
  }

  void _handleSuccess(PaymentSuccessResponse response) {
    onPaymentSuccess?.call(_pendingTierId ?? 'premium');
    _pendingTierId = null;
  }

  void _handleError(PaymentFailureResponse response) {
    final message = response.message ?? 'Payment failed. Please try again.';
    // Code 0 = network error, 1 = payment failed, 2 = user cancelled
    if (response.code == 2) {
      onPaymentError?.call('Payment was cancelled.');
    } else {
      onPaymentError?.call(message);
    }
    _pendingTierId = null;
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    // User chose an external wallet — treat as pending/success
    onPaymentSuccess?.call(_pendingTierId ?? 'premium');
    _pendingTierId = null;
  }
}
