import 'dart:async';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/revenuecat_service.dart';
import '../models/subscription_tier.dart';
import '../../../core/utils/error_handler.dart';

class PremiumState {
  final List<SubscriptionTier> tiers;
  final SubscriptionTier? currentUserTier;
  final bool loading;
  final String? error;
  final int? expiresAt;
  final String? billingCycle;

  PremiumState({
    this.tiers = const [],
    this.currentUserTier,
    this.loading = false,
    this.error,
    this.expiresAt,
    this.billingCycle,
  });

  PremiumState copyWith({
    List<SubscriptionTier>? tiers,
    SubscriptionTier? currentUserTier,
    bool? loading,
    String? error,
    int? expiresAt,
    String? billingCycle,
  }) {
    return PremiumState(
      tiers: tiers ?? this.tiers,
      currentUserTier: currentUserTier ?? this.currentUserTier,
      loading: loading ?? this.loading,
      error: error ?? this.error,
      expiresAt: expiresAt ?? this.expiresAt,
      billingCycle: billingCycle ?? this.billingCycle,
    );
  }
}

class PremiumNotifier extends StateNotifier<PremiumState> {
  final Ref ref;

  PremiumNotifier(this.ref) : super(PremiumState()) {
    _init();
  }

  Future<void> _init() async {
    await fetchTiers();
    _setupRevenueCatListener();

    ref.listen(currentUserProvider, (previous, next) {
      if (next != null) {
        _loadUserSubscription(next.uid);
      }
    });

    final user = ref.read(currentUserProvider);
    if (user != null) {
      _loadUserSubscription(user.uid);
    }
  }

  void _setupRevenueCatListener() {
    Purchases.addCustomerInfoUpdateListener((customerInfo) {
      _syncFromRevenueCat(customerInfo);
    });
  }

  Future<void> _syncFromRevenueCat(CustomerInfo customerInfo) async {
    final rc = RevenueCatService();
    final hasEntitlement = rc.hasEntitlement(customerInfo);

    if (!hasEntitlement) {
      // Entitlement lost — subscription expired or was revoked
      final currentTier = state.currentUserTier;
      if (currentTier != null && currentTier.id != 'free') {
        await downgradeToFree();
      }
      return;
    }

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    try {
      final callable = FirebaseFunctions.instance.httpsCallable('syncRevenueCatEntitlement');
      await callable.call({
        'userId': user.uid,
        'productId': rc.getActiveProductId(customerInfo),
        'entitlementId': rc.activeEntitlementId(customerInfo),
        'expiresAt': rc.getExpiryMillis(customerInfo),
      });
    } catch (e) {
      debugPrint('Error syncing RevenueCat entitlement: $e');
    }
  }

  Future<void> fetchTiers() async {
    state = state.copyWith(loading: true);
    try {
      final query = await FirebaseFirestore.instance.collection('subscription_tiers').get();
      List<SubscriptionTier> tiers;
      if (query.docs.isEmpty) {
        tiers = _getDefaultTiers();
        final batch = FirebaseFirestore.instance.batch();
        for (final t in tiers) {
          batch.set(FirebaseFirestore.instance.collection('subscription_tiers').doc(t.id), t.toMap());
        }
        await batch.commit();
      } else {
        tiers = query.docs.map((doc) => SubscriptionTier.fromMap(doc.data(), doc.id)).toList();
      }
      state = state.copyWith(tiers: tiers, loading: false);
    } catch (e) {
      state = state.copyWith(error: ErrorHandler.userFriendlyError(e), loading: false);
    }
  }

  List<SubscriptionTier> _getDefaultTiers() {
    return [
      SubscriptionTier(
        id: 'free',
        name: 'Free',
        price: 0,
        currency: 'INR',
        billingCycle: 'forever',
        description: 'Perfect for starters',
        features: [
          'Track unlimited transactions',
          'Basic budgeting & goals',
          'Sync across personal devices',
          'Standard community support'
        ],
        styleConfig: {'color': '#757575'},
      ),
      SubscriptionTier(
        id: 'premium',
        name: 'Savvy',
        price: 499,
        originalPrice: 599,
        yearlyPrice: 3999,
        originalYearlyPrice: 4999,
        currency: 'INR',
        billingCycle: 'month',
        badge: 'MOST POPULAR',
        offerLabel: 'LIMITED TIME',
        description: 'For growing wealth',
        features: [
          'Everything in Free',
          'AI-powered financial coach & insights',
          'Unlimited collaborative workspaces',
          'Custom category icons & colors',
          'Priority customer support'
        ],
        styleConfig: {'color': '#10B981', 'is_glowing': true},
      ),
      SubscriptionTier(
        id: 'pro',
        name: 'Pro Max',
        price: 999,
        originalPrice: 1299,
        yearlyPrice: 7999,
        originalYearlyPrice: 9999,
        currency: 'INR',
        billingCycle: 'month',
        description: 'For ultimate wealth building',
        features: [
          'Everything in Premium',
          'Unlimited AI (Bring your own API key)',
          'Advanced 10-year wealth projections',
          'Export data to Excel, CSV & PDF',
          'Granular role-based team access',
          'One 1-on-1 financial review session/yr'
        ],
        styleConfig: {'color': '#6366F1'},
      ),
    ];
  }

  Future<void> _loadUserSubscription(String uid) async {
    try {
      final userDoc = await ref.read(firestoreServiceProvider).userDoc(uid).get();
      final userData = userDoc.data();
      if (userData != null) {
        var tierId = userData['tier'] as String? ?? 'free';
        final planExpiresAt = userData['planExpiresAt'] as int?;

        // ── Expiry safety net ─────────────────────────────────────────────
        // A paid plan past its expiry date shows as free from this moment,
        // whether or not the server write below lands. The old code wrote
        // the downgrade straight to the user doc, which firestore.rules
        // denies for protected fields — and because that write was awaited
        // inside the same try, the exception skipped the rest of this method
        // and the subscription state never loaded at all.
        if (tierId != 'free' && planExpiresAt != null &&
            planExpiresAt < DateTime.now().millisecondsSinceEpoch) {
          tierId = 'free';
          unawaited(_requestServerDowngrade());
        }

        final tier = state.tiers.firstWhere((t) => t.id == tierId,
          orElse: () => SubscriptionTier(
            id: 'free',
            name: 'Free',
            price: 0,
            currency: 'INR',
            billingCycle: 'monthly',
            features: ['Basic Tracking'],
          )
        );
        state = state.copyWith(
          currentUserTier: tier,
          expiresAt: tierId == 'free' ? null : planExpiresAt,
          billingCycle: userData['billingCycle'] as String?,
        );
      }
    } catch (e) {
      debugPrint('Error loading user subscription: $e');
    }
  }

  Future<void> upgradeUserTier(String tierId, {Map<String, dynamic>? paymentData}) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    state = state.copyWith(loading: true);
    try {
      final productId = paymentData?['productId'] as String?;
      final expiresAt = paymentData?['expiresAt'] as int?;
      final source = paymentData?['source'] as String?;

      // The Firestore sync for a purchase is performed by a single owner:
      //   • Mobile (RevenueCat): this notifier's own RevenueCat listener,
      //     which fires on every CustomerInfo update (including right after a
      //     purchase and on app launch when an entitlement is already active).
      //   • Web (Razorpay): the Vercel Razorpay webhook, server-side.
      // So we must NOT call the cloud function from here — doing so would
      // double-sync on mobile. Just reload the latest subscription state.
      await _loadUserSubscription(user.uid);
      state = state.copyWith(loading: false);
    } catch (e) {
      state = state.copyWith(error: ErrorHandler.userFriendlyError(e), loading: false);
    }
  }

  Future<void> refreshFromRevenueCat() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    try {
      final customerInfo = await Purchases.getCustomerInfo();
      await _syncFromRevenueCat(customerInfo);
      await _loadUserSubscription(user.uid);
    } catch (e) {
      debugPrint('Error refreshing from RevenueCat: $e');
    }
  }

  /// Asks the server to persist an expiry downgrade. Protected fields cannot
  /// be written from the client, so this is the only path that sticks. Fire
  /// and forget: the UI has already dropped to free locally, and the daily
  /// sweep catches anything this call misses.
  Future<void> _requestServerDowngrade() async {
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('downgradeMyExpiredPlan')
          .call();
    } catch (e) {
      debugPrint('Error requesting plan downgrade: $e');
    }
  }

  Future<void> downgradeToFree() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    try {
      await _requestServerDowngrade();

      final freeTier = state.tiers.firstWhere(
        (t) => t.id == 'free',
        orElse: () => SubscriptionTier(
          id: 'free',
          name: 'Free',
          price: 0,
          currency: 'INR',
          billingCycle: 'monthly',
          features: ['Basic Tracking'],
        ),
      );
      state = state.copyWith(
        currentUserTier: freeTier,
        expiresAt: null,
        billingCycle: null,
      );
    } catch (e) {
      debugPrint('Error downgrading to free: $e');
    }
  }
}

final premiumProvider = StateNotifierProvider<PremiumNotifier, PremiumState>((ref) {
  return PremiumNotifier(ref);
});

final userSubscriptionProvider = Provider<SubscriptionTier?>((ref) {
  return ref.watch(premiumProvider).currentUserTier;
});

/// Millis-since-epoch the current plan renews/ends, or null if unknown/free.
/// Only meaningful alongside a paid `userSubscriptionProvider` tier — always
/// check `tier.id != 'free'` before displaying, since a stale value can
/// linger in Firestore after a downgrade with no active entitlement.
final subscriptionExpiryProvider = Provider<int?>((ref) {
  return ref.watch(premiumProvider).expiresAt;
});

/// 'monthly' or 'yearly' for the current plan, or null if unknown/free.
final subscriptionBillingCycleProvider = Provider<String?>((ref) {
  return ref.watch(premiumProvider).billingCycle;
});

final isPremiumProvider = Provider<bool>((ref) {
  final tier = ref.watch(userSubscriptionProvider);
  return tier != null && tier.id != 'free';
});

final isProProvider = Provider<bool>((ref) {
  final tier = ref.watch(userSubscriptionProvider);
  return tier != null && tier.id == 'pro';
});
