// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:js' as js;
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';

const _orderEndpoint = 'https://advanced-money-tracker-flutter-app.vercel.app/api/create-order';
const _verifyEndpoint = 'https://advanced-money-tracker-flutter-app.vercel.app/api/verify-payment';

class PlatformPaymentImpl {
  final void Function(String tierId)? onPaymentSuccess;
  final void Function(String message)? onPaymentError;
  final void Function()? onVerificationStarted;
  String? _pendingTierId;
  String? _pendingUserId;
  String? _pendingUserName;

  PlatformPaymentImpl({
    this.onPaymentSuccess,
    this.onPaymentError,
    this.onVerificationStarted,
  });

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

    if (amount <= 0) {
      onPaymentSuccess?.call(tierId);
      return;
    }

    _pendingTierId = tierId;
    _pendingUserId = userId;
    _pendingUserName = name;

    if (js.context['Razorpay'] == null) {
      onPaymentError?.call('Payment service failed to load. Please refresh and try again.');
      _clearPending();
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
        _clearPending();
        return;
      }

      final data = jsonDecode(response.body);
      final orderId = data['orderId'] as String;

      final handler = js.allowInterop((js.JsObject res) {
        final paymentId = res['razorpay_payment_id'] as String? ?? '';
        final rzpOrderId = res['razorpay_order_id'] as String? ?? '';
        final signature = res['razorpay_signature'] as String? ?? '';
        _verifyOnServer(paymentId, rzpOrderId, signature);
      });

      final onDismiss = js.allowInterop(() {
        onPaymentError?.call('Payment cancelled.');
        _clearPending();
      });

      final options = js.JsObject.jsify({
        'key': key,
        'order_id': orderId,
        'name': 'Advanced Money Tracker',
        'description': '$name Plan',
        'currency': 'INR',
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
      _clearPending();
    }
  }

  Future<void> _verifyOnServer(String paymentId, String orderId, String signature) async {
    final tierId = _pendingTierId ?? 'premium';
    final userId = _pendingUserId ?? '';
    final userName = _pendingUserName ?? 'User';

    onVerificationStarted?.call();

    try {
      final verifyResponse = await http.post(
        Uri.parse(_verifyEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'paymentId': paymentId,
          'orderId': orderId,
          'signature': signature,
          'userId': userId,
          'tierId': tierId,
          'userName': userName,
        }),
      );

      if (verifyResponse.statusCode == 200) {
        onPaymentSuccess?.call(tierId);
      } else {
        onPaymentError?.call('Payment received! Your upgrade will be applied within a few minutes.');
      }
    } catch (_) {
      onPaymentError?.call('Payment received! Your upgrade will be applied within a few minutes.');
    }

    _clearPending();
  }

  void _clearPending() {
    _pendingTierId = null;
    _pendingUserId = null;
    _pendingUserName = null;
  }
}
