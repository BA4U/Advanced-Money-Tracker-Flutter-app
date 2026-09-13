import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/payment_service.dart';
import '../providers/premium_provider.dart';
import '../models/subscription_tier.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class SubscriptionScreen extends ConsumerStatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  ConsumerState<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends ConsumerState<SubscriptionScreen> {
  late PaymentService _paymentService;
  bool _isVerifying = false;
  bool _isYearly = false;
  bool _paywallAttempted = false;

  @override
  void initState() {
    super.initState();
    _paymentService = PaymentService(
      onPaymentSuccess: _handlePaymentSuccess,
      onPaymentError: _handlePaymentError,
      onVerificationStarted: _handleVerificationStarted,
      onEntitlementLost: _handleEntitlementLost,
    );
  }

  void _handleEntitlementLost() {
    // Downgrade to free when RevenueCat reports entitlement loss
    ref.read(premiumProvider.notifier).downgradeToFree();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Only auto-launch the purchase paywall for a free/unknown-tier user.
    // An already-subscribed user landing here (redirected by openPaywall())
    // should see their plan status instead of an immediate repeat purchase
    // prompt.
    final currentTier = ref.read(premiumProvider).currentUserTier;
    final isFreeOrUnknown = currentTier == null || currentTier.id == 'free';
    if (!kIsWeb && !_paywallAttempted && isFreeOrUnknown) {
      _paywallAttempted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _presentPaywall());
    }
  }

  @override
  void dispose() {
    _paymentService.dispose();
    super.dispose();
  }

  Future<void> _presentPaywall() async {
    if (!mounted) return;
    _handleVerificationStarted();
    await _paymentService.presentPaywall();
    if (!mounted) return;
    setState(() => _isVerifying = false);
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
        backgroundColor: Colors.green,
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
    final state = ref.read(premiumProvider);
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(premiumProvider);
    final currentTier = state.currentUserTier;

    return Stack(
      children: [
        Scaffold(
          backgroundColor: AppColors.bgDeep,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            centerTitle: true,
            title: const Text('Subscription', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
            leading: IconButton(
              icon: const Icon(Icons.close, color: AppColors.textMain),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          body: state.loading
            ? const Center(child: CircularProgressIndicator(color: AppColors.primaryColor))
            : kIsWeb
              ? _buildWebPricing(context, state, currentTier)
              : _buildMobileView(state, currentTier),
        ),
        if (_isVerifying)
          Container(
            color: Colors.black54,
            child: const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: AppColors.primaryColor),
                  SizedBox(height: 16),
                  Text(
                    'Loading purchase options...',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  // Mobile: free/unknown-tier users go through the RevenueCat paywall
  // auto-launched in didChangeDependencies — this is only what's visible
  // behind/after it (e.g. if dismissed without buying). Already-subscribed
  // users are redirected here (via openPaywall()) instead of relaunching the
  // paywall, so they get a status view instead of a confusing repeat "buy"
  // prompt.
  Widget _buildMobileView(PremiumState state, SubscriptionTier? currentTier) {
    if (currentTier != null && currentTier.id != 'free') {
      return _buildYourPlanView(currentTier, state);
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PhosphorIcons.crownSimple(PhosphorIconsStyle.fill), color: AppColors.primaryColor, size: 48),
            const SizedBox(height: 16),
            const Text(
              'Choose a plan to unlock premium features',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _presentPaywall,
              icon: const Icon(Icons.rocket_launch, size: 18),
              label: const Text('View Plans', style: TextStyle(fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildYourPlanView(SubscriptionTier tier, PremiumState state) {
    final isYearly = state.billingCycle == 'yearly';
    final displayPrice = isYearly ? (tier.yearlyPrice ?? (tier.price * 10)) : tier.price;
    final accentColor = tier.id == 'pro' ? Colors.purple.shade400 : Colors.orange.shade500;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: accentColor.withOpacity(0.1), shape: BoxShape.circle),
              child: Icon(PhosphorIcons.crown(PhosphorIconsStyle.fill), color: accentColor, size: 40),
            ),
            const SizedBox(height: 16),
            Text(tier.name,
                style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(
              '₹${displayPrice.toInt()}${isYearly ? '/yr' : '/mo'}',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 14, fontWeight: FontWeight.w600),
            ),
            if (state.expiresAt != null) ...[
              const SizedBox(height: 4),
              Text(
                'Ends on ${DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(state.expiresAt!))}',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 28),
            ElevatedButton.icon(
              onPressed: _manageSubscription,
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Manage Subscription', style: TextStyle(fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: accentColor,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _presentPaywall,
              child: const Text('Compare other plans',
                  style: TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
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

  // Web has no RevenueCat paywall (no Flutter Web support), so this custom
  // Firestore-tier UI + Razorpay checkout remains the only web purchase path.
  Widget _buildWebPricing(BuildContext context, PremiumState state, SubscriptionTier? currentTier) {
    final isWide = MediaQuery.of(context).size.width > 900;
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 20, vertical: 12),
      child: Column(
        children: [
          Center(
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border.withOpacity(0.1)),
              ),
              padding: const EdgeInsets.all(4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ToggleOption(
                    label: 'Monthly',
                    isActive: !_isYearly,
                    onTap: () => setState(() => _isYearly = false),
                  ),
                  _ToggleOption(
                    label: 'Yearly',
                    isActive: _isYearly,
                    onTap: () => setState(() => _isYearly = true),
                    hasDiscount: true,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),

          if (state.tiers.isEmpty)
            const Center(child: Text('No plans available.', style: TextStyle(color: AppColors.textMuted)))
          else if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: state.tiers.map((tier) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _PricingCard(
                    tier: tier,
                    onPurchase: () => _startPurchase(tier),
                    isCurrent: currentTier?.id == tier.id,
                    isYearly: _isYearly,
                    expiresAt: currentTier?.id == tier.id ? state.expiresAt : null,
                  ),
                ),
              )).toList(),
            )
          else
            Column(
              children: state.tiers.map((tier) => Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: _PricingCard(
                  tier: tier,
                  onPurchase: () => _startPurchase(tier),
                  isCurrent: currentTier?.id == tier.id,
                  isYearly: _isYearly,
                  expiresAt: currentTier?.id == tier.id ? state.expiresAt : null,
                ),
              )).toList(),
            ),

          const SizedBox(height: 40),
          Text(
            'Secure payments via Razorpay',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _ToggleOption extends StatelessWidget {
  final String label;
  final bool isActive;
  final VoidCallback onTap;
  final bool hasDiscount;

  const _ToggleOption({
    required this.label,
    required this.isActive,
    required this.onTap,
    this.hasDiscount = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primaryColor : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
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
                  color: Colors.green.shade400.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text('2 MONTHS FREE', style: TextStyle(color: Colors.green.shade400, fontSize: 8, fontWeight: FontWeight.w900)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PricingCard extends StatefulWidget {
  final SubscriptionTier tier;
  final VoidCallback onPurchase;
  final bool isCurrent;
  final bool isYearly;
  final int? expiresAt;

  const _PricingCard({
    required this.tier,
    required this.onPurchase,
    required this.isCurrent,
    this.isYearly = false,
    this.expiresAt,
  });

  @override
  State<_PricingCard> createState() => _PricingCardState();
}

class _PricingCardState extends State<_PricingCard> {
  Timer? _timer;
  Duration _remaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    _updateRemaining();
    if (widget.tier.offerEndsAt != null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _updateRemaining());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _updateRemaining() {
    if (widget.tier.offerEndsAt == null) return;
    Duration diff = Duration(milliseconds: widget.tier.offerEndsAt! - DateTime.now().millisecondsSinceEpoch);
    if (diff.isNegative) diff = Duration.zero;
    if (_remaining != diff) {
      setState(() => _remaining = diff);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tier = widget.tier;
    final isPremium = tier.id == 'premium';
    final isMax = tier.id == 'pro';
    final isFree = tier.id == 'free';

    final accentColor = isPremium ? Colors.orange.shade500 : (isMax ? Colors.purple.shade400 : Colors.green.shade400);
    final displayPrice = widget.isYearly ? (tier.yearlyPrice ?? (tier.price * 10)) : tier.price;
    final displayOriginalPrice = widget.isYearly ? tier.originalYearlyPrice : tier.originalPrice;
    final discountPercent = widget.isYearly ? tier.yearlyDiscountPercent : tier.monthlyDiscountPercent;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(
          color: widget.isCurrent ? accentColor : AppColors.border.withOpacity(0.15),
          width: widget.isCurrent ? 2 : 1,
        ),
        boxShadow: widget.isCurrent ? [
          BoxShadow(color: accentColor.withOpacity(0.1), blurRadius: 30, spreadRadius: 2)
        ] : null,
      ),
      child: Column(
        children: [
          if (widget.isCurrent)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: accentColor,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('YOUR CURRENT PLAN',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
                  if (widget.expiresAt != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        'Ends on ${DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(widget.expiresAt!))}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
            )
          else if (isPremium)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: Colors.orange.shade500,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
              ),
              child: const Text('MOST POPULAR',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(tier.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
                    if (tier.offerLabel != null && discountPercent != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.red.shade400.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.red.shade400.withOpacity(0.3)),
                        ),
                        child: Text(tier.offerLabel!, style: TextStyle(color: Colors.red.shade400, fontSize: 9, fontWeight: FontWeight.w900)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    if (displayOriginalPrice != null && displayOriginalPrice > displayPrice) ...[
                      Text('₹${displayOriginalPrice.toInt()}',
                        style: const TextStyle(
                          fontSize: 16,
                          color: AppColors.textMuted,
                          decoration: TextDecoration.lineThrough,
                          fontWeight: FontWeight.w600,
                        )),
                      const SizedBox(width: 8),
                    ],
                    Text('₹', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: accentColor)),
                    Text(displayPrice.toInt().toString(), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: Colors.white)),
                    if (!isFree)
                      Text(widget.isYearly ? '/yr' : '/mo', style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.bold)),
                    if (discountPercent != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.green.shade400.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text('-${discountPercent}%',
                          style: TextStyle(color: Colors.green.shade400, fontSize: 11, fontWeight: FontWeight.w900)),
                      ),
                    ],
                  ],
                ),
                if (widget.isYearly && !isFree)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Best value — works out to ₹${(displayPrice / 12).toStringAsFixed(0)}/mo',
                      style: TextStyle(color: Colors.green.shade400, fontSize: 10, fontWeight: FontWeight.bold),
                    ),
                  ),
                if (tier.offerEndsAt != null && _remaining.inSeconds > 0) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(PhosphorIcons.clockCountdown(), color: Colors.red.shade300, size: 14),
                      const SizedBox(width: 6),
                      Text(
                        _formatDuration(_remaining),
                        style: TextStyle(color: Colors.red.shade300, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                const Divider(color: AppColors.border, height: 1),
                const SizedBox(height: 20),
                ...tier.features.map((f) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), color: accentColor, size: 16),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(f, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.3)),
                      ),
                    ],
                  ),
                )).toList(),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: (widget.isCurrent || isFree) ? null : widget.onPurchase,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: (widget.isCurrent || isFree) ? AppColors.bgElevated : accentColor,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  child: Text(
                    widget.isCurrent ? 'Active Plan' : 'Get Started',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatDuration(Duration d) {
    if (d.inDays > 0) {
      return '${d.inDays}d ${d.inHours.remainder(24)}h ${d.inMinutes.remainder(60)}m left';
    }
    if (d.inHours > 0) {
      return '${d.inHours}h ${d.inMinutes.remainder(60)}m ${d.inSeconds.remainder(60)}s left';
    }
    return '${d.inMinutes}m ${d.inSeconds.remainder(60)}s left';
  }
}
