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
  static final List<SubscriptionTier> defaultTiers = [
    SubscriptionTier(
      id: 'free',
      name: 'Free',
      price: 0,
      currency: 'INR',
      billingCycle: 'forever',
      description: 'Perfect for starters',
      features: [
        'Track unlimited transactions',
        'Smart category organization & search',
        'Basic monthly budget limits',
        'Cross-device cloud backup & sync',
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
      description: 'For those who want to save their money',
      features: [
        'Everything in Free',
        'AI Financial Coach (50 insights / day)',
        'Unlimited collaborative workspaces',
        'Custom category icons & colors',
        'Real-time budget alerts & notifications',
        'Priority customer support',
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
      badge: 'ULTIMATE',
      description: 'For those who want to achieve their financial goals',
      features: [
        'Everything in Savvy',
        'Unlimited AI Wealth Coach & advice',
        'Advanced 10-year wealth projections',
        'Export data to Excel, CSV & PDF',
        'Granular role-based workspace permissions',
        'Early access to new wealth features',
      ],
      styleConfig: {'color': '#F59E0B'},
    ),
  ];

  final List<SubscriptionTier> tiers;
  final SubscriptionTier? currentUserTier;
  final bool loading;
  final String? error;
  final int? expiresAt;
  final String? billingCycle;

  PremiumState({
    List<SubscriptionTier>? tiers,
    this.currentUserTier,
    this.loading = false,
    this.error,
    this.expiresAt,
    this.billingCycle,
  }) : tiers = tiers ?? defaultTiers;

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
    fetchTiers();
    _setupRevenueCatListener();

    ref.listen(currentUserProvider, (previous, next) {
      if (next != null) {
        fetchTiers();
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
    try {
      final query = await FirebaseFirestore.instance
          .collection('subscription_tiers')
          .get()
          .timeout(const Duration(seconds: 4));

      if (query.docs.isNotEmpty) {
        final tiers = query.docs.map((doc) {
          final tier = SubscriptionTier.fromMap(doc.data(), doc.id);
          // Sanitize features to filter out deprecated/false offerings
          final cleanedFeatures = tier.features.where((f) {
            final lower = f.toLowerCase();
            if (lower.contains('1-on-1') || lower.contains('review session')) return false;
            if (lower.contains('api key') || lower.contains('bring your own')) return false;
            return true;
          }).toList();
          if (tier.id == 'pro' && !cleanedFeatures.any((f) => f.toLowerCase().contains('unlimited ai'))) {
            cleanedFeatures.insert(1, 'Unlimited AI Wealth Coach & advice');
          }
          return SubscriptionTier(
            id: tier.id,
            name: tier.name,
            price: tier.price,
            originalPrice: tier.originalPrice,
            yearlyPrice: tier.yearlyPrice,
            originalYearlyPrice: tier.originalYearlyPrice,
            currency: tier.currency,
            billingCycle: tier.billingCycle,
            features: cleanedFeatures,
            styleConfig: tier.styleConfig,
            description: tier.id == 'pro'
                ? 'For those who want to achieve their financial goals'
                : (tier.id == 'premium' || tier.id == 'savvy'
                    ? 'For those who want to save their money'
                    : tier.description.replaceAll(RegExp(r'BYO AI key|1-on-1', caseSensitive: false), 'unlimited AI')),
            badge: tier.badge,
            offerLabel: tier.offerLabel,
            offerEndsAt: tier.offerEndsAt,
          );
        }).toList();
        state = state.copyWith(tiers: tiers, loading: false);
      } else {
        state = state.copyWith(tiers: PremiumState.defaultTiers, loading: false);
      }
    } catch (e) {
      debugPrint('[PremiumProvider] fetchTiers fallback to defaults (handled): $e');
      state = state.copyWith(
        tiers: state.tiers.isNotEmpty ? state.tiers : PremiumState.defaultTiers,
        loading: false,
      );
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
          'Smart category organization & search',
          'Basic monthly budget limits',
          'Cross-device cloud backup & sync',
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
        description: 'For those who want to save their money',
        features: [
          'Everything in Free',
          'AI Financial Coach (50 insights / day)',
          'Unlimited collaborative workspaces',
          'Custom category icons & colors',
          'Real-time budget alerts & notifications',
          'Priority customer support',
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
        badge: 'ULTIMATE',
        description: 'For those who want to achieve their financial goals',
        features: [
          'Everything in Savvy',
          'Unlimited AI Wealth Coach & advice',
          'Advanced 10-year wealth projections',
          'Export data to Excel, CSV & PDF',
          'Granular role-based workspace permissions',
          'Early access to new wealth features',
        ],
        styleConfig: {'color': '#F59E0B'},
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
