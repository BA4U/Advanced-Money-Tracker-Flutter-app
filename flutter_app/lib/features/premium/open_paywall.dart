import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Opens the subscription / upgrade experience from anywhere in the app.
///
/// Navigates to `/subscription`, presenting the redesigned, full-featured
/// paywall and pricing screen (with selectable Savvy & Pro Max plans,
/// atmospheric financial ascent background, expandable benefits,
/// and RevenueCat / payment integration).
Future<void> openPaywall(BuildContext context) async {
  context.push('/subscription');
}
