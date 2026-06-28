import 'package:flutter/foundation.dart';
// ignore: avoid_web_libraries_in_flutter
import 'dart:js' as js;

class PlatformPaymentImpl {
  final void Function(String tierId, {Map<String, dynamic>? paymentData})? onPaymentSuccess;
  final void Function(String message)? onPaymentError;
  final void Function()? onVerificationStarted;

  PlatformPaymentImpl({this.onPaymentSuccess, this.onPaymentError, this.onVerificationStarted});

  void dispose() {}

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

    onVerificationStarted?.call();

    try {
      // Step: Open Razorpay checkout modal
      if (js.context['Razorpay'] == null) {
        onPaymentError?.call('Payment service failed to load. Please refresh and try again.');
        return;
      }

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
        'key':         keyId,
        'amount':      (amount * 100).toInt(),
        'currency':    'INR',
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
