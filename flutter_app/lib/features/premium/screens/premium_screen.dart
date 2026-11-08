import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/payment_service.dart';
import '../../../core/services/revenuecat_service.dart';
import '../providers/premium_provider.dart';
import '../models/subscription_tier.dart';

class SubscriptionScreen extends ConsumerStatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  ConsumerState<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends ConsumerState<SubscriptionScreen> {
  late PaymentService _paymentService;
  bool _isVerifying = false;
  bool _isYearly = true; // Default to yearly for best user value
  String? _selectedTierId;
  final Set<String> _expandedTierIds = {};

  @override
  void initState() {
    super.initState();
    _paymentService = PaymentService(
      onPaymentSuccess: _handlePaymentSuccess,
      onPaymentError: _handlePaymentError,
      onVerificationStarted: _handleVerificationStarted,
      onEntitlementLost: _handleEntitlementLost,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(premiumProvider.notifier).fetchTiers();
    });
  }

  void _handleEntitlementLost() {
    ref.read(premiumProvider.notifier).downgradeToFree();
  }

  @override
  void dispose() {
    _paymentService.dispose();
    super.dispose();
  }

  void _handleVerificationStarted() {
    if (mounted) setState(() => _isVerifying = true);
  }

  void _handlePaymentSuccess(String tierId, {Map<String, dynamic>? paymentData}) {
    if (!mounted) return;
    setState(() => _isVerifying = false);
    ref.read(premiumProvider.notifier).upgradeUserTier(tierId, paymentData: paymentData);
    _showSuccessSnackBar(tierId.toUpperCase());
    Navigator.pop(context);
  }

  void _showSuccessSnackBar(String planName) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('You\'re now on the $planName plan!'),
        backgroundColor: AppColors.income,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _handlePaymentError(String message) {
    if (!mounted) return;
    setState(() => _isVerifying = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.danger,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _startPurchase(SubscriptionTier tier) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    if (tier.price <= 0) return;

    final price = _isYearly ? (tier.yearlyPrice ?? (tier.price * 10)) : tier.price;

    _paymentService.startUpgrade(
      tierId: tier.id,
      amount: price,
      name: user.displayName ?? 'User',
      email: user.email ?? '',
      userId: user.uid,
      keyId: '',
      billingCycle: _isYearly ? 'yearly' : 'monthly',
    );
  }

  Future<void> _restorePurchases() async {
    if (kIsWeb) return;
    _handleVerificationStarted();
    try {
      final rc = RevenueCatService();
      final customerInfo = await rc.restorePurchases();
      if (rc.hasEntitlement(customerInfo)) {
        final tierId = rc.getTier(customerInfo);
        _showSuccessSnackBar('Restored ${tierId.toUpperCase()}!');
      } else {
        _handlePaymentError('No active subscriptions found to restore.');
      }
    } catch (e) {
      _handlePaymentError('Could not restore purchases: $e');
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  Future<void> _manageSubscription() async {
    String? url;
    try {
      final info = await Purchases.getCustomerInfo();
      url = info.managementURL;
    } catch (e) {
      debugPrint('Could not fetch RevenueCat managementURL: $e');
    }
    url ??= 'https://play.google.com/store/account/subscriptions';
    if (!mounted) return;
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      _handlePaymentError('Could not open subscription management.');
    }
  }

  Future<void> _openLegal(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Could not open URL $url: $e');
    }
  }

  void _toggleExpand(String tierId) {
    setState(() {
      if (_expandedTierIds.contains(tierId)) {
        _expandedTierIds.remove(tierId);
      } else {
        _expandedTierIds.add(tierId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(premiumProvider);
    final currentTier = state.currentUserTier;
    final effectiveTiers = state.tiers.isNotEmpty ? state.tiers : PremiumState.defaultTiers;
    final paidTiers = effectiveTiers.where((t) => t.id != 'free').toList();

    // Default selection to next higher plan or Savvy
    if (_selectedTierId == null && paidTiers.isNotEmpty) {
      if (currentTier != null && currentTier.id == 'premium') {
        _selectedTierId = 'pro';
      } else {
        _selectedTierId = paidTiers.first.id;
      }
    }

    final selectedTier = paidTiers.firstWhere(
      (t) => t.id == _selectedTierId,
      orElse: () => paidTiers.isNotEmpty ? paidTiers.first : effectiveTiers.first,
    );

    final isWide = MediaQuery.of(context).size.width > 900;
    final isSelectedCurrent = currentTier?.id == selectedTier.id;

    return Stack(
      children: [
        Scaffold(
          backgroundColor: AppColors.bgDeep,
          body: (state.loading && state.tiers.isEmpty)
              ? const Center(child: CircularProgressIndicator(color: AppColors.primaryColor))
              : Stack(
                  children: [
                    // Background financial ascent visual backdrop
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: _PaywallHeaderBackground(),
                    ),

                    // Main scrollable content
                    SafeArea(
                      bottom: false,
                      child: Column(
                        children: [
                          // Top bar with Back button
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            child: Row(
                              children: [
                                Material(
                                  color: Colors.black.withOpacity(0.35),
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: () {
                                      if (Navigator.canPop(context)) {
                                        Navigator.pop(context);
                                      } else {
                                        context.go('/');
                                      }
                                    },
                                    child: const Padding(
                                      padding: EdgeInsets.all(8),
                                      child: Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 16),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Scrollable body
                          Expanded(
                            child: SingleChildScrollView(
                              padding: EdgeInsets.fromLTRB(
                                isWide ? 40 : 16,
                                10,
                                isWide ? 40 : 16,
                                140, // Generous padding for sticky bottom CTA dock
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 820),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      // Main Title
                                      const Text(
                                        'Choose Your Plan',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 26,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -0.5,
                                        ),
                                      ),

                                      const SizedBox(height: 8),

                                      // Subtitle
                                      const Padding(
                                        padding: EdgeInsets.symmetric(horizontal: 16),
                                        child: Text(
                                          'Get personalized AI coaching, unlimited workspaces,\nand automated tracking to grow your money faster.',
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          style: TextStyle(
                                            color: AppColors.textMuted,
                                            fontSize: 13,
                                            height: 1.45,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),

                                      const SizedBox(height: 20),

                                      // Billing Cycle Switcher (Monthly vs Yearly)
                                      _buildBillingToggle(),

                                      const SizedBox(height: 22),

                                      // Active Plan Banner if already subscribed
                                      if (currentTier != null && currentTier.id != 'free') ...[
                                        _buildActivePlanBanner(currentTier, state),
                                        const SizedBox(height: 18),
                                      ],

                                      // Plan Cards (Savvy & Pro Max)
                                      if (paidTiers.isEmpty)
                                        const Padding(
                                          padding: EdgeInsets.all(32),
                                          child: Text(
                                            'Loading subscription tiers...',
                                            style: TextStyle(color: AppColors.textMuted),
                                          ),
                                        )
                                      else if (isWide)
                                        Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: paidTiers.map((tier) {
                                            return Expanded(
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                                child: _SelectablePlanCard(
                                                  tier: tier,
                                                  isSelected: _selectedTierId == tier.id,
                                                  isCurrent: currentTier?.id == tier.id,
                                                  isYearly: _isYearly,
                                                  isExpanded: _expandedTierIds.contains(tier.id),
                                                  onSelect: () => setState(() => _selectedTierId = tier.id),
                                                  onToggleExpand: () => _toggleExpand(tier.id),
                                                  expiresAt: currentTier?.id == tier.id ? state.expiresAt : null,
                                                ),
                                              ),
                                            );
                                          }).toList(),
                                        )
                                      else
                                        Column(
                                          children: paidTiers.map((tier) {
                                            return Padding(
                                              padding: const EdgeInsets.only(bottom: 18),
                                              child: _SelectablePlanCard(
                                                tier: tier,
                                                isSelected: _selectedTierId == tier.id,
                                                isCurrent: currentTier?.id == tier.id,
                                                isYearly: _isYearly,
                                                isExpanded: _expandedTierIds.contains(tier.id),
                                                onSelect: () => setState(() => _selectedTierId = tier.id),
                                                onToggleExpand: () => _toggleExpand(tier.id),
                                                expiresAt: currentTier?.id == tier.id ? state.expiresAt : null,
                                              ),
                                            );
                                          }).toList(),
                                        ),

                                      const SizedBox(height: 20),

                                      // Continue on Free tier link
                                      if (currentTier == null || currentTier.id == 'free')
                                        TextButton(
                                          onPressed: () => Navigator.pop(context),
                                          child: const Text(
                                            'Continue on Free Plan (Basic tracking)',
                                            style: TextStyle(
                                              color: AppColors.textMuted,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Sticky Bottom CTA Dock
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: _buildStickyBottomDock(
                        context: context,
                        selectedTier: selectedTier,
                        isCurrent: isSelectedCurrent,
                        onPurchase: () => _startPurchase(selectedTier),
                        onRestore: _restorePurchases,
                        onManage: _manageSubscription,
                      ),
                    ),
                  ],
                ),
        ),

        // Verification / Loading Overlay
        if (_isVerifying)
          Container(
            color: Colors.black87,
            child: const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: AppColors.primaryColor),
                  SizedBox(height: 16),
                  Text(
                    'Processing secure payment...',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  // Monthly vs Yearly Switcher
  Widget _buildBillingToggle() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border.withOpacity(0.35)),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ToggleButton(
            label: 'Monthly',
            isActive: !_isYearly,
            onTap: () => setState(() => _isYearly = false),
          ),
          _ToggleButton(
            label: 'Yearly',
            isActive: _isYearly,
            onTap: () => setState(() => _isYearly = true),
            hasDiscount: true,
          ),
        ],
      ),
    );
  }

  // Active Plan Status Banner
  Widget _buildActivePlanBanner(SubscriptionTier currentTier, PremiumState state) {
    final endsFormatted = state.expiresAt != null
        ? DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(state.expiresAt!))
        : null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.income.withOpacity(0.4)),
      ),
      child: Row(
        children: [
          Icon(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), color: AppColors.income, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your Active Plan: ${currentTier.name}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                ),
                if (endsFormatted != null)
                  Text(
                    'Active until $endsFormatted',
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
              ],
            ),
          ),
          TextButton(
            onPressed: _manageSubscription,
            child: const Text(
              'Manage',
              style: TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  // Sticky Bottom CTA Dock
  Widget _buildStickyBottomDock({
    required BuildContext context,
    required SubscriptionTier selectedTier,
    required bool isCurrent,
    required VoidCallback onPurchase,
    required VoidCallback onRestore,
    required VoidCallback onManage,
  }) {
    final isPro = selectedTier.id == 'pro';
    final buttonColor = isCurrent
        ? AppColors.bgElevated
        : (isPro ? const Color(0xFF9333EA) : const Color(0xFFD97706));
    final shadowColor = isPro ? const Color(0xFFA855F7) : const Color(0xFFF59E0B);

    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.of(context).padding.bottom + 14),
      decoration: BoxDecoration(
        color: AppColors.bgDeep.withOpacity(0.96),
        border: Border(
          top: BorderSide(color: AppColors.border.withOpacity(0.35), width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.6),
            blurRadius: 20,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ElevatedButton(
            onPressed: isCurrent ? onManage : onPurchase,
            style: ElevatedButton.styleFrom(
              backgroundColor: buttonColor,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 54),
              elevation: isCurrent ? 0 : 4,
              shadowColor: shadowColor.withOpacity(0.4),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!isCurrent)
                  Icon(
                    isPro ? PhosphorIcons.crownSimple(PhosphorIconsStyle.fill) : PhosphorIcons.lightning(PhosphorIconsStyle.fill),
                    size: 18,
                  ),
                if (!isCurrent) const SizedBox(width: 8),
                Text(
                  isCurrent
                      ? 'Manage Active Subscription'
                      : 'Continue with ${selectedTier.name}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 0.2),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (!kIsWeb) ...[
                GestureDetector(
                  onTap: onRestore,
                  child: const Text(
                    'Restore Purchases',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Text('•', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                ),
              ],
              GestureDetector(
                onTap: onManage,
                child: const Text(
                  'Manage',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: Text('•', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
              ),
              GestureDetector(
                onTap: () => _openLegal('https://advancedmoneytracker.web.app/privacy'),
                child: const Text(
                  'Privacy & Terms',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Selectable Plan Card (Clean, Non-Overlapping Mobile Hierarchy)
// ─────────────────────────────────────────────────────────────────────────────

class _SelectablePlanCard extends StatelessWidget {
  final SubscriptionTier tier;
  final bool isSelected;
  final bool isCurrent;
  final bool isYearly;
  final bool isExpanded;
  final VoidCallback onSelect;
  final VoidCallback onToggleExpand;
  final int? expiresAt;

  const _SelectablePlanCard({
    required this.tier,
    required this.isSelected,
    required this.isCurrent,
    required this.isYearly,
    required this.isExpanded,
    required this.onSelect,
    required this.onToggleExpand,
    this.expiresAt,
  });

  @override
  Widget build(BuildContext context) {
    final isPro = tier.id == 'pro';
    final displayPrice = isYearly ? (tier.yearlyPrice ?? (tier.price * 10)) : tier.price;
    final displayOriginalPrice = isYearly ? tier.originalYearlyPrice : tier.originalPrice;
    final monthlyEquiv = isYearly ? (displayPrice / 12).round() : null;
    final discountPercent = isYearly ? tier.yearlyDiscountPercent : tier.monthlyDiscountPercent;

    // Savvy: Yellow Golden Gradient | Pro Max: Purple Gradient
    final gradientColors = isPro
        ? (isSelected
            ? const [
                Color(0xFF2C1343), // Rich royal purple
                Color(0xFF1E0A30),
                Color(0xFF130620),
              ]
            : const [
                Color(0xFF1F0C30),
                Color(0xFF150722),
                Color(0xFF0E0416),
              ])
        : (isSelected
            ? const [
                Color(0xFF3B2807), // Rich yellow golden gradient
                Color(0xFF281B03),
                Color(0xFF170F02),
              ]
            : const [
                Color(0xFF261903),
                Color(0xFF1B1102),
                Color(0xFF100A01),
              ]);

    final cardBorderColor = isPro
        ? (isSelected ? const Color(0xFFA855F7) : const Color(0xFFA855F7).withOpacity(0.35))
        : (isSelected ? const Color(0xFFF59E0B) : const Color(0xFFF59E0B).withOpacity(0.35));

    final accentColor = isPro ? const Color(0xFFA855F7) : const Color(0xFFF59E0B);

    return GestureDetector(
      onTap: onSelect,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradientColors,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: cardBorderColor, width: isSelected ? 2 : 1),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: accentColor.withOpacity(0.28),
                    blurRadius: 22,
                    spreadRadius: 1,
                    offset: const Offset(0, 4),
                  )
                ]
              : null,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: Radio/Checkmark + Tier Icon + Plan Name + Eye-catching badge
            Row(
              children: [
                // Radio indicator
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected ? accentColor : Colors.transparent,
                    border: Border.all(
                      color: isSelected ? accentColor : AppColors.textMuted.withOpacity(0.5),
                      width: 2,
                    ),
                  ),
                  child: isSelected
                      ? const Icon(Icons.check, size: 14, color: Colors.white)
                      : null,
                ),
                const SizedBox(width: 10),
                // Tier Icon (Crown for Pro Max, Lightning for Savvy)
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: accentColor.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: accentColor.withOpacity(0.3),
                      width: 1,
                    ),
                  ),
                  child: Icon(
                    isPro ? PhosphorIcons.crown(PhosphorIconsStyle.fill) : PhosphorIcons.lightning(PhosphorIconsStyle.fill),
                    size: 16,
                    color: accentColor,
                  ),
                ),
                const SizedBox(width: 8),
                // Plan Name
                Text(
                  tier.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                    letterSpacing: -0.3,
                  ),
                ),
                const Spacer(),
                // Eye-catching Badge
                if (tier.badge != null)
                  _buildEyeCatchingBadge(tier.badge!, isPro: isPro)
                else if (isCurrent)
                  _buildActiveBadge(),
              ],
            ),

            const SizedBox(height: 14),

            // Row 2: Dedicated Price Block (Never cramped or overflowing)
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '₹${displayPrice.toInt()}',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  isYearly ? '/year' : '/month',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (displayOriginalPrice != null && displayOriginalPrice > displayPrice) ...[
                  const SizedBox(width: 10),
                  Text(
                    '₹${displayOriginalPrice.toInt()}',
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.textMuted,
                      decoration: TextDecoration.lineThrough,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                if (discountPercent != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: accentColor.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '-$discountPercent%',
                      style: TextStyle(
                        color: accentColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ],
            ),

            // Yearly monthly equivalent callout
            if (monthlyEquiv != null) ...[
              const SizedBox(height: 5),
              Text(
                'Works out to ₹$monthlyEquiv / month',
                style: TextStyle(
                  color: accentColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],

            const SizedBox(height: 10),

            // Row 3: Plan value proposition / Tagline
            Text(
              isPro
                  ? 'For those who want to achieve their financial goals'
                  : 'For those who want to save their money',
              style: TextStyle(
                color: isPro
                    ? const Color(0xFFE9D5FF)
                    : const Color(0xFFFDE68A),
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),

            const SizedBox(height: 14),
            Divider(color: accentColor.withOpacity(0.2), height: 1),
            const SizedBox(height: 12),

            // Row 4: Expandable / Collapsible Benefits
            InkWell(
              onTap: onToggleExpand,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Text(
                      isExpanded ? 'Hide plan features' : 'View all features (${tier.features.length})',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      isExpanded ? PhosphorIcons.caretUp() : PhosphorIcons.caretDown(),
                      color: Colors.white,
                      size: 14,
                    ),
                  ],
                ),
              ),
            ),

            AnimatedCrossFade(
              firstChild: const SizedBox.shrink(),
              secondChild: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: tier.features.map(
                    (feature) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            PhosphorIcons.checkCircle(PhosphorIconsStyle.fill),
                            color: accentColor,
                            size: 16,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              feature,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ).toList(),
                ),
              ),
              crossFadeState: isExpanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
              duration: const Duration(milliseconds: 200),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEyeCatchingBadge(String badgeText, {required bool isPro}) {
    if (isPro) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF581C87), Color(0xFF3B0764)],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFFC084FC).withOpacity(0.7),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFA855F7).withOpacity(0.35),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              PhosphorIcons.sketchLogo(PhosphorIconsStyle.fill),
              size: 13,
              color: const Color(0xFFE9D5FF),
            ),
            const SizedBox(width: 4),
            Text(
              badgeText,
              style: const TextStyle(
                color: Color(0xFFF3E8FF),
                fontWeight: FontWeight.w900,
                fontSize: 10.5,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
      );
    } else {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF78350F), Color(0xFF451A03)],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFFF59E0B).withOpacity(0.7),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFF59E0B).withOpacity(0.35),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              PhosphorIcons.fire(PhosphorIconsStyle.fill),
              size: 14,
              color: const Color(0xFFFBBF24),
            ),
            const SizedBox(width: 4),
            Text(
              badgeText,
              style: const TextStyle(
                color: Color(0xFFFEF3C7),
                fontWeight: FontWeight.w900,
                fontSize: 10.5,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
      );
    }
  }

  Widget _buildActiveBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.income.withOpacity(0.18),
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Text(
        'ACTIVE',
        style: TextStyle(
          color: AppColors.income,
          fontWeight: FontWeight.w800,
          fontSize: 11,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Toggle Option for Monthly vs Yearly
// ─────────────────────────────────────────────────────────────────────────────

class _ToggleButton extends StatelessWidget {
  final String label;
  final bool isActive;
  final VoidCallback onTap;
  final bool hasDiscount;

  const _ToggleButton({
    required this.label,
    required this.isActive,
    required this.onTap,
    this.hasDiscount = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primaryColor : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: isActive ? Colors.white : AppColors.textMuted,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
            if (hasDiscount) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isActive ? Colors.white.withOpacity(0.25) : AppColors.income.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'SAVE 20%',
                  style: TextStyle(
                    color: isActive ? Colors.white : AppColors.income,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Clean Atmospheric Ambient Glow Backdrop
// ─────────────────────────────────────────────────────────────────────────────

class _PaywallHeaderBackground extends StatelessWidget {
  const _PaywallHeaderBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 280,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0.0, -0.7),
          radius: 1.1,
          colors: [
            AppColors.primaryColor.withOpacity(0.16),
            AppColors.cyan.withOpacity(0.05),
            Colors.transparent,
          ],
          stops: const [0.0, 0.5, 1.0],
        ),
      ),
    );
  }
}
