import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class PlatformPaymentImpl {
  late Razorpay _razorpay;
  final void Function(String tierId)? onPaymentSuccess;
  final void Function(String message)? onPaymentError;

  PlatformPaymentImpl({this.onPaymentSuccess, this.onPaymentError}) {
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handleRazorpaySuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handleRazorpayError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, (ExternalWalletResponse res) {});
  }

  void dispose() => _razorpay.clear();

  Future<void> startUpgrade({
    required String tierId,
    required double amount,
    required String name,
    required String email,
    String? userId,
  }) async {
    final options = {
      'key': dotenv.env['RAZORPAY_KEY_ID'] ?? '',
      'amount': (amount * 100).toInt(),
      'name': 'Money Tracker',
      'description': 'Upgrade to $tierId',
      'currency': 'INR',
      'prefill': {'contact': '9999999999', 'email': email},
      'notes': {'userId': userId ?? 'anonymous', 'tierId': tierId},
      'theme': {'color': '#FF9800'}
    };
    _razorpay.open(options);
  }

  void _handleRazorpaySuccess(PaymentSuccessResponse response) => onPaymentSuccess?.call('premium');
  void _handleRazorpayError(PaymentFailureResponse response) => onPaymentError?.call(response.message ?? 'Payment Failed');
}
