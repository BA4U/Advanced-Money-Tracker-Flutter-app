import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

const _kApiBase = 'https://app.advancedmoneytracker.com/api';

class PlatformPaymentImpl {
  final void Function(String tierId, {Map<String, dynamic>? paymentData})? onPaymentSuccess;
  final void Function(String message)? onPaymentError;
  final void Function()? onVerificationStarted;
  final void Function()? onEntitlementLost;

  PlatformPaymentImpl({this.onPaymentSuccess, this.onPaymentError, this.onVerificationStarted, this.onEntitlementLost});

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
      final razorpayCtor = web.window.getProperty('Razorpay'.toJS);
      if (razorpayCtor.isUndefinedOrNull) {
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

      final handler = ((JSObject res) {
        onPaymentSuccess?.call(tierId, paymentData: {
          'payment_id': (res.getProperty('razorpay_payment_id'.toJS) as JSString?)?.toDart,
          'order_id': (res.getProperty('razorpay_order_id'.toJS) as JSString?)?.toDart,
          'signature': (res.getProperty('razorpay_signature'.toJS) as JSString?)?.toDart,
        });
      }).toJS;

      final onDismiss = (() {
        onPaymentError?.call('Payment cancelled.');
      }).toJS;

      final prefill = JSObject()
        ..setProperty('email'.toJS, email.toJS)
        ..setProperty('name'.toJS, name.toJS);

      final theme = JSObject()..setProperty('color'.toJS, '#FF9800'.toJS);

      final modal = JSObject()..setProperty('ondismiss'.toJS, onDismiss);

      final options = JSObject()
        ..setProperty('key'.toJS, order['keyId'].toString().toJS)
        ..setProperty('amount'.toJS, (order['amount'] as num).toJS)
        ..setProperty('currency'.toJS, (order['currency'] ?? 'INR').toString().toJS)
        ..setProperty('order_id'.toJS, order['orderId'].toString().toJS)
        ..setProperty('name'.toJS, 'Advanced Money Tracker'.toJS)
        ..setProperty('description'.toJS, '${tierId.toUpperCase()} Plan Upgrade'.toJS)
        ..setProperty('prefill'.toJS, prefill)
        ..setProperty('theme'.toJS, theme)
        ..setProperty('handler'.toJS, handler)
        ..setProperty('modal'.toJS, modal);

      final instance = (razorpayCtor as JSFunction).callAsConstructor(options);
      instance.callMethod('open'.toJS);

    } catch (e) {
      debugPrint('Razorpay Web Error: $e');
      onPaymentError?.call('Could not start payment. Please try again.');
    }
  }
}
