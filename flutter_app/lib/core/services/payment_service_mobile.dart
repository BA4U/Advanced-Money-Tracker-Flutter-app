import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

// Vercel serverless endpoint — free, no Firebase Functions needed
const _orderEndpoint = 'https://advanced-money-tracker-flutter-app.vercel.app/api/create-order';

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

    // Free plan — no payment needed
    if (amount <= 0) {
      onPaymentSuccess?.call(tierId);
      return;
    }

    _pendingTierId = tierId;

    try {
      // Step 1: Create order server-side via Vercel function
      final response = await http.post(
        Uri.parse(_orderEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'amount': (amount * 100).round(),
          'tierId': tierId,
          'userId': userId ?? 'anonymous',
        }),
      );

      if (response.statusCode != 200) {
        onPaymentError?.call('Could not start payment. Please try again.');
        _pendingTierId = null;
        return;
      }

      final data = jsonDecode(response.body);
      final orderId = data['orderId'] as String;

      // Step 2: Open Razorpay checkout with the signed order_id
      _razorpay.open({
        'key': key,
        'order_id': orderId,
        'amount': (amount * 100).round(),
        'name': 'Advanced Money Tracker',
        'description': '$name Plan',
        'currency': 'INR',
        'prefill': {'email': email, 'name': name},
        'notes': {'userId': userId ?? '', 'tierId': tierId},
        'theme': {'color': '#FF9800'},
      });
    } catch (e) {
      onPaymentError?.call('Could not start payment. Please try again.');
      _pendingTierId = null;
    }
  }

  void _handleSuccess(PaymentSuccessResponse response) {
    onPaymentSuccess?.call(_pendingTierId ?? 'premium');
    _pendingTierId = null;
  }

  void _handleError(PaymentFailureResponse response) {
    final code = response.code ?? 0;
    onPaymentError?.call(
      code == 2 ? 'Payment cancelled.' : (response.message ?? 'Payment failed. Please try again.')
    );
    _pendingTierId = null;
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    onPaymentSuccess?.call(_pendingTierId ?? 'premium');
    _pendingTierId = null;
  }
}
