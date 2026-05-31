// ignore: avoid_web_libraries_in_flutter
import 'dart:js' as js;
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';

const _orderEndpoint = 'https://advanced-money-tracker-flutter-c5qm1aexz-anuj4u.vercel.app/api/create-order';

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
        return;
      }

      final data = jsonDecode(response.body);
      final orderId = data['orderId'] as String;

      // Step 2: Open Razorpay JS checkout with the signed order_id
      final handler = js.allowInterop((js.JsObject res) {
        onPaymentSuccess?.call(tierId);
      });
      final onDismiss = js.allowInterop(() {
        onPaymentError?.call('Payment cancelled.');
      });

      final options = js.JsObject.jsify({
        'key': key,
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
