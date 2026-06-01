import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/payment_service.dart';
import '../providers/premium_provider.dart';
import '../models/subscription_tier.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class PremiumScreen extends ConsumerStatefulWidget {
  const PremiumScreen({super.key});

  @override
  ConsumerState<PremiumScreen> createState() => _PremiumScreenState();
}

class _PremiumScreenState extends ConsumerState<PremiumScreen> {
  late PaymentService _paymentService;
  bool _isVerifying = false;

  @override
  void initState() {
    super.initState();
    _paymentService = PaymentService(
      onPaymentSuccess: _handlePaymentSuccess,
      onPaymentError: _handlePaymentError,
      onVerificationStarted: _handleVerificationStarted,
    );
  }

  @override
  void dispose() {
    _paymentService.dispose();
    super.dispose();
  }

  void _handleVerificationStarted() {
    setState(() => _isVerifying = true);
  }

  void _handlePaymentSuccess(String tierId) {
    setState(() => _isVerifying = false);
    ref.read(premiumProvider.notifier).upgradeUserTier(tierId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('🎉 You\'re now on the ${tierId.toUpperCase()} plan!'),
        backgroundColor: Colors.green,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
    Navigator.pop(context);
  }

  void _handlePaymentError(String message) {
    setState(() => _isVerifying = false);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.danger,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _startPurchase(SubscriptionTier tier) {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    _paymentService.startUpgrade(
      tierId: tier.id,
      amount: tier.price,
      name: user.displayName ?? 'User',
      email: user.email ?? '',
      userId: user.uid,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(premiumProvider);
    final isWeb = MediaQuery.of(context).size.width > 900;

    return Stack(
      children: [
        Scaffold(
      backgroundColor: AppColors.bgDeep,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: const Text('Plans & Pricing', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
        leading: IconButton(
          icon: const Icon(Icons.close, color: AppColors.textMain),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: state.loading 
        ? const Center(child: CircularProgressIndicator(color: AppColors.primaryColor))
        : SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: isWeb ? 40 : 20, vertical: 12),
            child: Column(
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.orange.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(PhosphorIcons.crown(PhosphorIconsStyle.fill), color: Colors.orange, size: 12),
                        const SizedBox(width: 6),
                        Text('PREMIUM ACCESS', style: TextStyle(color: Colors.orange.shade400, fontWeight: FontWeight.w900, fontSize: 9, letterSpacing: 1)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isWeb ? 'Choose the plan that fits your growth' : 'Power up your\nfinancial journey',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: isWeb ? 32 : 24, fontWeight: FontWeight.w900, color: Colors.white, height: 1.1),
                ),
                const SizedBox(height: 24),
                
                if (state.tiers.isEmpty)
                  const Center(child: Text('No plans available.', style: TextStyle(color: AppColors.textMuted)))
                else if (isWeb)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: state.tiers.map((tier) => Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: _PricingCard(
                          tier: tier, 
                          onPurchase: () => _startPurchase(tier),
                          isCurrent: state.currentUserTier?.id == tier.id,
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
                        isCurrent: state.currentUserTier?.id == tier.id,
                      ),
                    )).toList(),
                  ),
                
                const SizedBox(height: 40),
                const Text(
                  'Powered by Razorpay & Adapty',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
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
                    'Verifying payment...',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _PricingCard extends StatelessWidget {
  final SubscriptionTier tier;
  final VoidCallback onPurchase;
  final bool isCurrent;
  
  const _PricingCard({
    required this.tier, 
    required this.onPurchase,
    required this.isCurrent,
  });

  @override
  Widget build(BuildContext context) {
    final isPremium = tier.id == 'premium';
    final isMax = tier.id == 'pro';
    final isFree = tier.id == 'free';
    
    final accentColor = isPremium ? Colors.orange.shade500 : (isMax ? Colors.purple.shade400 : Colors.green.shade400);
    
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(
          color: isCurrent ? accentColor : AppColors.border.withOpacity(0.15),
          width: isCurrent ? 2 : 1,
        ),
        boxShadow: isCurrent ? [
          BoxShadow(color: accentColor.withOpacity(0.1), blurRadius: 30, spreadRadius: 2)
        ] : null,
      ),
      child: Column(
        children: [
          if (isPremium)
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
                Text(tier.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('₹', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: accentColor)),
                    Text(tier.price.toInt().toString(), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: Colors.white)),
                    if (!isFree)
                      const Text('/mo', style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.bold)),
                  ],
                ),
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
                  onPressed: (isCurrent || isFree) ? null : onPurchase,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: (isCurrent || isFree) ? AppColors.bgElevated : accentColor,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  child: Text(
                    isCurrent ? 'Current Plan' : 'Get Started', 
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
}
