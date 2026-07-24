import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
// ignore: avoid_web_libraries_in_flutter
import 'dart:js' as js;

const _kApiBase = 'https://app.advancedmoneytracker.com/api';

class PlatformPaymentImpl {
  final void Function(String tierId, {Map<String, dynamic>? paymentData})? onPaymentSuccess;
  final void Function(String message)? onPaymentError;
  final void Function()? onVerificationStarted;

  PlatformPaymentImpl({this.onPaymentSuccess, this.onPaymentError, this.onVerificationStarted});

  void dispose() {}

  Future<void> presentPaywall() async {
    // Not supported on web — uses Razorpay instead
  }

  Future<void> presentPaywallIfNeeded() async {
    // Not supported on web — uses Razorpay instead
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
    if (keyId.isEmpty || keyId.contains('placeholder')) {
      onPaymentError?.call('Payment is not configured. Please contact support.');
      return;
    }

    // Free plan — nothing to pay
    if (amount <= 0) {
      onPaymentSuccess?.call(tierId);
      return;
    }

    onVerificationStarted?.call();

    try {
      if (js.context['Razorpay'] == null) {
        onPaymentError?.call('Payment service failed to load. Please refresh and try again.');
        return;
      }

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
        return;
      }

      final order = jsonDecode(orderRes.body) as Map<String, dynamic>;

      final handler = js.allowInterop((js.JsObject res) {
        onPaymentSuccess?.call(tierId, paymentData: {
          'payment_id': res['razorpay_payment_id'],
          'order_id': res['razorpay_order_id'],
          'signature': res['razorpay_signature'],
        });
      });

      final onDismiss = js.allowInterop(() {
        onPaymentError?.call('Payment cancelled.');
      });

      final options = js.JsObject.jsify({
        'key':         order['keyId'],
        'amount':      order['amount'],
        'currency':    order['currency'] ?? 'INR',
        'order_id':    order['orderId'],
        'name':        'Advanced Money Tracker',
        'description': '${tierId.toUpperCase()} Plan Upgrade',
        'prefill':     {'email': email, 'name': name},
        'theme':       {'color': '#FF9800'},
        'handler':     handler,
        'modal':       {'ondismiss': onDismiss},
      });

      js.JsObject(js.context['Razorpay'] as js.JsFunction, [options])
          .callMethod('open');

    } catch (e) {
      debugPrint('Razorpay Web Error: $e');
      onPaymentError?.call('Could not start payment. Please try again.');
    }
  }
}
