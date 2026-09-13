import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/services/payment_service.dart';
import 'providers/premium_provider.dart';

/// Opens the subscription / upgrade experience from anywhere in the app.
///
/// - **Web** has no RevenueCat paywall (no Flutter-web support), so it pushes the
///   `/subscription` route — the custom Razorpay pricing page.
/// - **Mobile, free tier**: presents the RevenueCat paywall directly as a native
///   modal, with NO intermediate Flutter route. Dismissing it (or the Android
///   back button) returns the user straight to where they were, instead of
///   landing on a leftover "Choose a plan" page.
/// - **Mobile, already on a paid tier**: instead of relaunching the purchase
///   paywall (which looked like an invitation to buy AGAIN with no indication
///   they already had an active plan), this routes to `/subscription`'s
///   "Your Plan" status view — showing the plan name and expiry, with an
///   explicit "Compare other plans" escape hatch for a genuine upgrade/switch.
///
/// Purchases are recorded by PremiumNotifier's global CustomerInfo listener
/// (see premium_provider.dart), so no screen needs to stay mounted for the tier
/// upgrade to be saved.
Future<void> openPaywall(BuildContext context) async {
  if (kIsWeb) {
    context.push('/subscription');
    return;
  }

  final tier = ProviderScope.containerOf(context, listen: false)
      .read(userSubscriptionProvider);
  if (tier != null && tier.id != 'free') {
    context.push('/subscription');
    return;
  }

  // Capture the messenger before the await so an error can still be surfaced
  // after the native paywall is dismissed.
  final messenger = ScaffoldMessenger.of(context);
  final service = PaymentService(
    onPaymentError: (message) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
    },
  );
  try {
    await service.presentPaywall();
  } finally {
    service.dispose();
  }
}
