import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../providers/premium_provider.dart';
import '../models/subscription_tier.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class PremiumScreen extends ConsumerWidget {
  const PremiumScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(premiumProvider);

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: AppColors.textMain, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: state.loading 
        ? const Center(child: CircularProgressIndicator(color: AppColors.primaryColor))
        : SingleChildScrollView(
            child: Column(
              children: [
                const SizedBox(height: 20),
                Text('PRICING', 
                  style: TextStyle(color: Colors.orange.shade400, fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 2)),
                const SizedBox(height: 12),
                RichText(
                  textAlign: TextAlign.center,
                  text: const TextSpan(
                    style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: -1),
                    children: [
                      TextSpan(text: 'Simple ', style: TextStyle(color: Colors.white)),
                      TextSpan(text: 'pricing', style: TextStyle(color: Colors.orange)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Start free. Upgrade when you need more.', 
                  style: TextStyle(color: AppColors.textMuted, fontSize: 16, fontWeight: FontWeight.w500)),
                const SizedBox(height: 48),
                
                if (state.tiers.isEmpty)
                   const Padding(
                     padding: EdgeInsets.all(40),
                     child: Center(child: Text('No plans available right now.', style: TextStyle(color: AppColors.textMuted))),
                   )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      children: state.tiers.map((tier) => _PricingCard(tier: tier)).toList(),
                    ),
                  ),
                  
                const SizedBox(height: 60),
                const Center(
                  child: Text('Secured by Razorpay', 
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
    );
  }
}

class _PricingCard extends StatelessWidget {
  final SubscriptionTier tier;
  const _PricingCard({required this.tier});

  @override
  Widget build(BuildContext context) {
    final isPro = tier.id == 'premium' || tier.isGlowing; // Make Premium the highlighted one
    final isMax = tier.id == 'pro';
    final isFree = tier.id == 'free';
    
    // Gradient for the recommended plan
    final gradient = isPro ? LinearGradient(
      colors: [Colors.orange.shade700, Colors.orange.shade400],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ) : null;
    
    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(
          color: isPro ? Colors.orange.shade500 : (isMax ? Colors.purple.shade400 : AppColors.border.withOpacity(0.3)),
          width: isPro || isMax ? 2 : 1.5,
        ),
        gradient: isPro ? LinearGradient(
          colors: [Colors.orange.withOpacity(0.1), AppColors.surface],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ) : null,
        boxShadow: isPro ? [
          BoxShadow(color: Colors.orange.withOpacity(0.15), blurRadius: 40, offset: const Offset(0, 10))
        ] : (isMax ? [
          BoxShadow(color: Colors.purple.withOpacity(0.1), blurRadius: 30, offset: const Offset(0, 10))
        ] : []),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (isPro)
            Positioned(
              top: -14,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(
                    gradient: gradient,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 10)]
                  ),
                  child: const Text('Most Popular', 
                    style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Column(
                    children: [
                      Text(tier.name, 
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: isPro ? Colors.orange.shade400 : (isMax ? Colors.purple.shade300 : Colors.white))),
                      if (isMax) ...[
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: Colors.purple.withOpacity(0.2), borderRadius: BorderRadius.circular(4)),
                          child: const Text('UNLIMITED AI ACCESS', style: TextStyle(color: Colors.purple, fontSize: 10, fontWeight: FontWeight.bold)),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text('₹', 
                            style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: isPro ? Colors.orange.shade400 : Colors.white)),
                          Text(tier.price.toInt().toString(), 
                            style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: -1)),
                          if (!isFree)
                            Text(' /${tier.billingCycle == 'monthly' ? 'mo' : 'mo'}', 
                              style: const TextStyle(fontSize: 14, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(isFree ? 'For personal tracking' : (isPro ? 'Best for shared finances' : 'For ultimate wealth building'),
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                
                // Why buy this section
                Text('What you get:', style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 14, fontWeight: FontWeight.w800)),
                const SizedBox(height: 16),
                
                ...tier.features.map((f) => Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), color: isPro ? Colors.orange.shade400 : (isMax ? Colors.purple.shade400 : const Color(0xFF10B981)), size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(f, 
                          style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w500, fontSize: 14, height: 1.4)),
                      ),
                    ],
                  ),
                )),
                const SizedBox(height: 32),
                ElevatedButton(
                  onPressed: isFree ? null : () {
                    // Razorpay implementation here
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isPro ? Colors.orange.shade500 : (isMax ? Colors.purple.shade500 : AppColors.surface),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 60),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: isFree ? BorderSide.none : BorderSide(color: isMax ? Colors.purple.shade400 : AppColors.border, width: 1)
                    ),
                    elevation: isPro || isMax ? 4 : 0,
                  ),
                  child: Text(isFree ? 'Current Plan' : (isPro ? 'Start Free Trial' : 'Upgrade to Pro Max'), 
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: isFree ? AppColors.textMuted : Colors.white)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
