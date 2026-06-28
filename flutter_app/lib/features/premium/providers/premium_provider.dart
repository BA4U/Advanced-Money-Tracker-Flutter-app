import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../models/subscription_tier.dart';
import '../../../core/utils/error_handler.dart';

class PremiumState {
  final List<SubscriptionTier> tiers;
  final SubscriptionTier? currentUserTier;
  final String? razorpayKeyId;
  final bool loading;
  final String? error;

  PremiumState({
    this.tiers = const [],
    this.currentUserTier,
    this.razorpayKeyId,
    this.loading = false,
    this.error,
  });

  PremiumState copyWith({
    List<SubscriptionTier>? tiers,
    SubscriptionTier? currentUserTier,
    String? razorpayKeyId,
    bool? loading,
    String? error,
  }) {
    return PremiumState(
      tiers: tiers ?? this.tiers,
      currentUserTier: currentUserTier ?? this.currentUserTier,
      razorpayKeyId: razorpayKeyId ?? this.razorpayKeyId,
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
    await fetchPaymentConfig();
    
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

  Future<void> fetchPaymentConfig() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('system_config')
          .doc('payments')
          .get();
          
      if (doc.exists) {
        state = state.copyWith(razorpayKeyId: doc.data()?['razorpay_key_id']);
      } else {
        // Fallback or initialization
        final fallbackKey = 'rzp_test_placeholder'; // Replace with yours or leave empty
        await FirebaseFirestore.instance
            .collection('system_config')
            .doc('payments')
            .set({
              'razorpay_key_id': fallbackKey,
              'updatedAt': FieldValue.serverTimestamp(),
            });
        state = state.copyWith(razorpayKeyId: fallbackKey);
      }
    } catch (e) {
      debugPrint('Error fetching payment config: $e');
    }
  }

  Future<void> fetchTiers() async {
    state = state.copyWith(loading: true);
    try {
      final query = await FirebaseFirestore.instance.collection('subscription_tiers').get();
      List<SubscriptionTier> tiers;
      if (query.docs.isEmpty) {
        tiers = _getDefaultTiers();
        // Seed Firestore if empty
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
      debugPrint('Error loading user subscription: $e');
    }
  }

  Future<void> upgradeUserTier(String tierId, {Map<String, dynamic>? paymentData}) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    state = state.copyWith(loading: true);
    try {
      // 1. Update user tier in Firestore
      await ref.read(firestoreServiceProvider).upgradeUserTier(user.uid, tierId);
      
      // 2. Record Activity Log with Payment Metadata
      final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
      await ref.read(firestoreServiceProvider).recordLog(
        workspaceId: workspaceId,
        userId: user.uid,
        userName: user.displayName ?? 'User',
        action: 'upgraded',
        entityType: 'subscription',
        entityName: tierId.toUpperCase(),
        details: {
          'method': 'razorpay_direct',
          'payment_id': paymentData?['payment_id'],
          'signature': paymentData?['signature'],
          'order_id': paymentData?['order_id'],
        },
      );

      // 3. Optional: Store payment record for auditing
      if (paymentData != null) {
        await FirebaseFirestore.instance.collection('payments').add({
          'userId': user.uid,
          'userEmail': user.email,
          'tierId': tierId,
          'amount': state.tiers.firstWhere((t) => t.id == tierId).price,
          'status': 'captured',
          'metadata': paymentData,
          'timestamp': FieldValue.serverTimestamp(),
        });
      }

      await _loadUserSubscription(user.uid);
      state = state.copyWith(loading: false);
    } catch (e) {
      state = state.copyWith(error: ErrorHandler.userFriendlyError(e), loading: false);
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
