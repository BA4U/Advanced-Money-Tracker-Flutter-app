import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:razorpay_flutter/razorpay_flutter.dart';

const _kApiBase = 'https://app.advancedmoneytracker.com/api';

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
    String billingCycle = 'monthly',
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
      // The order (and its price) is created server-side, at a fixed price
      // looked up from tierId/billingCycle — the client can no longer set
      // its own amount, closing the "pay ₹1, get Pro" hole.
      final orderRes = await http.post(
        Uri.parse('$_kApiBase/create-order'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'tierId': tierId,
          'billingCycle': billingCycle,
          'userId': userId,
          'userEmail': email,
          'userName': name,
        }),
      );

      if (orderRes.statusCode != 200) {
        final err = (jsonDecode(orderRes.body) as Map)['error'] ?? 'Could not start payment.';
        onPaymentError?.call(err.toString());
        _pendingTierId = null;
        return;
      }

      final order = jsonDecode(orderRes.body) as Map<String, dynamic>;

      var options = {
        'key': order['keyId'],
        'amount': order['amount'],
        'currency': order['currency'] ?? 'INR',
        'order_id': order['orderId'],
        'name': 'Advanced Money Tracker',
        'description': '${tierId.toUpperCase()} Plan Upgrade',
        'timeout': 300, // in seconds
        'prefill': {
          'contact': '',
          'email': email,
          'name': name,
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
