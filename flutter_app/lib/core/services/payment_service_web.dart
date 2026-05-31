// ignore: avoid_web_libraries_in_flutter
import 'dart:js' as js;
import 'package:flutter_dotenv/flutter_dotenv.dart';

// Web implementation — uses Razorpay JS SDK loaded in web/index.html
class PlatformPaymentImpl {
  final void Function(String tierId)? onPaymentSuccess;
  final void Function(String message)? onPaymentError;

  PlatformPaymentImpl({this.onPaymentSuccess, this.onPaymentError});

  void dispose() {}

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

    if (js.context['Razorpay'] == null) {
      onPaymentError?.call('Payment service failed to load. Please refresh and try again.');
      return;
    }

    final handler = js.allowInterop((js.JsObject response) {
      onPaymentSuccess?.call(tierId);
    });

    final onDismiss = js.allowInterop(() {
      onPaymentError?.call('Payment cancelled.');
    });

    final options = js.JsObject.jsify({
      'key': key,
      'amount': (amount * 100).round(),
      'currency': 'INR',
      'name': 'Advanced Money Tracker',
      'description': '$name Plan',
      'prefill': {'email': email, 'name': name},
      'notes': {'userId': userId ?? '', 'tierId': tierId},
      'theme': {'color': '#FF9800'},
      'handler': handler,
      'modal': {'ondismiss': onDismiss},
    });

    final razorpay = js.JsObject(
      js.context['Razorpay'] as js.JsFunction,
      [options],
    );
    razorpay.callMethod('open');
  }
}
