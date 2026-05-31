// ignore: avoid_web_libraries_in_flutter
import 'dart:js' as js;
import 'dart:convert';
import 'dart:developer' as dev;
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';

const _orderEndpoint = 'https://advanced-money-tracker-flutter-app.vercel.app/api/create-order';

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
    dev.log('[Payment] startUpgrade called — tierId=$tierId amount=$amount');

    final key = dotenv.env['RAZORPAY_KEY_ID'] ?? '';
    dev.log('[Payment] key loaded: ${key.isEmpty ? "EMPTY" : key.substring(0, 8)}...');

    if (key.isEmpty || key == 'YOUR_RAZORPAY_KEY_ID_HERE') {
      dev.log('[Payment] ERROR: key not configured');
      onPaymentError?.call('Payment is not configured. Please contact support.');
      return;
    }

    final razorpayLoaded = js.context['Razorpay'] != null;
    dev.log('[Payment] Razorpay JS loaded: $razorpayLoaded');

    if (!razorpayLoaded) {
      onPaymentError?.call('Payment service failed to load. Please refresh and try again.');
      return;
    }

    try {
      dev.log('[Payment] Calling Vercel API: $_orderEndpoint');

      final response = await http.post(
        Uri.parse(_orderEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'amount': (amount * 100).round(),
          'tierId': tierId,
          'userId': userId ?? 'anonymous',
        }),
      );

      dev.log('[Payment] API response: ${response.statusCode} — ${response.body}');

      if (response.statusCode != 200) {
        onPaymentError?.call('Could not start payment. Please try again.');
        return;
      }

      final data = jsonDecode(response.body);
      final orderId = data['orderId'] as String;
      dev.log('[Payment] Order created: $orderId — opening Razorpay checkout');

      final handler = js.allowInterop((js.JsObject res) {
        dev.log('[Payment] Payment success');
        onPaymentSuccess?.call(tierId);
      });

      final onDismiss = js.allowInterop(() {
        dev.log('[Payment] Checkout dismissed');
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

      dev.log('[Payment] Razorpay.open() called');
    } catch (e, stack) {
      dev.log('[Payment] EXCEPTION: $e\n$stack');
      onPaymentError?.call('Could not start payment: $e');
    }
  }
}
