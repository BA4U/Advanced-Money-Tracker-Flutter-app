import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../models/subscription_tier.dart';

class PremiumState {
  final List<SubscriptionTier> tiers;
  final SubscriptionTier? currentUserTier;
  final bool loading;
  final String? error;

  PremiumState({
    this.tiers = const [],
    this.currentUserTier,
    this.loading = false,
    this.error,
  });

  PremiumState copyWith({
    List<SubscriptionTier>? tiers,
    SubscriptionTier? currentUserTier,
    bool? loading,
    String? error,
  }) {
    return PremiumState(
      tiers: tiers ?? this.tiers,
      currentUserTier: currentUserTier ?? this.currentUserTier,
      loading: loading ?? this.loading,
      error: error ?? this.error,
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

  Future<void> fetchTiers() async {
    state = state.copyWith(loading: true);
    try {
      final query = await FirebaseFirestore.instance.collection('subscription_tiers').get();
      List<SubscriptionTier> tiers;
      if (query.docs.isEmpty) {
        tiers = _getDefaultTiers();
      } else {
        tiers = query.docs.map((doc) => SubscriptionTier.fromMap(doc.data(), doc.id)).toList();
      }
      state = state.copyWith(tiers: tiers, loading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), loading: false);
    }
  }

  List<SubscriptionTier> _getDefaultTiers() {
    return [
      SubscriptionTier(
        id: 'free',
        name: 'Basic Free',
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
        name: 'Premium',
        price: 499,
        currency: 'INR',
        billingCycle: 'month',
        badge: 'MOST POPULAR',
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
        final tierId = userData['tier'] as String? ?? 'free';
        // Find matching tier from state.tiers or fallback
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
        state = state.copyWith(currentUserTier: tier);
      }
    } catch (e) {
      print('Error loading user subscription: $e');
    }
  }

  Future<void> upgradeUserTier(String tierId) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    state = state.copyWith(loading: true);
    try {
      await ref.read(firestoreServiceProvider).upgradeUserTier(user.uid, tierId);
      
      // Record Activity Log
      final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
      await ref.read(firestoreServiceProvider).recordLog(
        workspaceId: workspaceId,
        userId: user.uid,
        userName: user.displayName ?? 'User',
        action: 'upgraded',
        entityType: 'subscription',
        entityName: tierId.toUpperCase(),
      );

      await _loadUserSubscription(user.uid);
      state = state.copyWith(loading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), loading: false);
    }
  }
}

final premiumProvider = StateNotifierProvider<PremiumNotifier, PremiumState>((ref) {
  return PremiumNotifier(ref);
});

final userSubscriptionProvider = Provider<SubscriptionTier?>((ref) {
  return ref.watch(premiumProvider).currentUserTier;
});

final isPremiumProvider = Provider<bool>((ref) {
  final tier = ref.watch(userSubscriptionProvider);
  return tier != null && tier.id != 'free';
});

final isProProvider = Provider<bool>((ref) {
  final tier = ref.watch(userSubscriptionProvider);
  return tier != null && tier.id == 'pro';
});
