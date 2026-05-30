// ignore: avoid_web_libraries_in_flutter
import 'dart:js' as js;
import 'package:flutter_dotenv/flutter_dotenv.dart';

// Web implementation — calls the Razorpay JS SDK loaded in web/index.html
class PlatformPaymentImpl {
  final void Function(String tierId)? onPaymentSuccess;
  final void Function(String message)? onPaymentError;

  PlatformPaymentImpl({this.onPaymentSuccess, this.onPaymentError});

  void dispose() {} // Nothing to dispose on web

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

    // Check Razorpay JS SDK is loaded
    if (js.context['Razorpay'] == null) {
      onPaymentError?.call('Payment service failed to load. Please refresh and try again.');
      return;
    }

    // Success handler — called by Razorpay JS after successful payment
    final handler = js.allowInterop((js.JsObject response) {
      onPaymentSuccess?.call(tierId);
    });

    // Dismiss handler — called when user closes the checkout
    final onDismiss = js.allowInterop(() {
      onPaymentError?.call('Payment was cancelled.');
    });

    final options = js.JsObject.jsify({
      'key': key,
      'amount': (amount * 100).toInt(), // Razorpay expects paise
      'currency': 'INR',
      'name': 'Advanced Money Tracker',
      'description': '$name Plan — Monthly Subscription',
      'prefill': {
        'email': email,
        'name': name,
      },
      'notes': {
        'userId': userId ?? 'anonymous',
        'tierId': tierId,
      },
      'theme': {'color': '#FF9800'},
      'handler': handler,
      'modal': {
        'ondismiss': onDismiss,
        'escape': false,
        'backdropclose': false,
      },
    });

    // Open the Razorpay checkout modal
    final razorpay = js.JsObject(
      js.context['Razorpay'] as js.JsFunction,
      [options],
    );
    razorpay.callMethod('open');
  }
}
