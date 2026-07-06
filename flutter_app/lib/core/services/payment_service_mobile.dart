import 'dart:convert';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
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
      // SECURE CALLABLE: This automatically attaches the user's Firebase Auth token
      final callable = FirebaseFunctions.instance.httpsCallable('createRazorpayOrder');
      final result = await callable.call({
        'tierId': tierId,
        'billingCycle': billingCycle,
        'amount': (amount * 100).round(), // Razorpay expects amount in paise (subunits)
        'userId': userId,
        'userEmail': email,
        'userName': name,
      });

      final order = Map<String, dynamic>.from(result.data as Map);

      var options = {
        'key': keyId, 
        'amount': order['amount'],
        'currency': order['currency'] ?? 'INR',
        'order_id': order['orderId'],
        'name': 'Advanced Money Tracker',
        'description': '${tierId.toUpperCase()} Plan Upgrade',
        'timeout': 300,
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
      
      String message = 'Could not start payment. Please try again.';
      if (e is FirebaseFunctionsException) {
        // Show the actual error message from your Cloud Function (e.g., "Please sign in.")
        message = e.message ?? message;
      }
      
      onPaymentError?.call(message);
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
