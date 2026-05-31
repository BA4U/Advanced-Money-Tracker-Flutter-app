// ignore: avoid_web_libraries_in_flutter
import 'dart:js' as js;
import 'dart:convert';
import 'package:http/http.dart' as http;

const _orderEndpoint = 'https://advanced-money-tracker-flutter-app.vercel.app/api/create-order';

// Razorpay key_id is a PUBLIC key — safe in client code (like Stripe publishable key)
// The key_secret stays server-side only (in Vercel environment variables)
const _razorpayKeyId = 'rzp_live_SuOxmWZ133EK2a';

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
    // Free plan — no payment needed
    if (amount <= 0) {
      onPaymentSuccess?.call(tierId);
      return;
    }

    if (js.context['Razorpay'] == null) {
      onPaymentError?.call('Payment service failed to load. Please refresh and try again.');
      return;
    }

    try {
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
        return;
      }

      final data = jsonDecode(response.body);
      final orderId = data['orderId'] as String;

      final handler = js.allowInterop((js.JsObject res) {
        onPaymentSuccess?.call(tierId);
      });

      final onDismiss = js.allowInterop(() {
        onPaymentError?.call('Payment cancelled.');
      });

      final options = js.JsObject.jsify({
        'key': _razorpayKeyId,
        'order_id': orderId,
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

      js.JsObject(js.context['Razorpay'] as js.JsFunction, [options])
          .callMethod('open');
    } catch (e) {
      onPaymentError?.call('Could not start payment. Please try again.');
    }
  }
}
