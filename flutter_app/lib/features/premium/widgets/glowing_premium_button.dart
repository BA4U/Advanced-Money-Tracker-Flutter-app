import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/colors.dart';
import '../providers/premium_provider.dart';
import '../open_paywall.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/utils/l10n_ext.dart';

class GlowingPremiumButton extends ConsumerStatefulWidget {
  const GlowingPremiumButton({super.key});

  @override
  ConsumerState<GlowingPremiumButton> createState() => _GlowingPremiumButtonState();
}

class _GlowingPremiumButtonState extends ConsumerState<GlowingPremiumButton> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _glowAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _glowAnimation = Tween<double>(begin: 2.0, end: 12.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPremium = ref.watch(isPremiumProvider);
    final isPro = ref.watch(isProProvider);
    final tier = ref.watch(userSubscriptionProvider);
    final expiresAt = ref.watch(subscriptionExpiryProvider);
    final expiryText = (expiresAt != null)
        ? 'Ends on ${DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(expiresAt))}'
        : null;

    // Determine colors and labels based on tier
    List<Color> gradientColors;
    String title;
    String subtitle;
    IconData icon;

    if (isPro) {
      gradientColors = [const Color(0xFFF472B6), const Color(0xFFDB2777)]; // Pink/Magenta for Pro
      title = '${tier?.name ?? 'Pro Max'} Member';
      subtitle = expiryText ?? 'Elite AI Features Active';
      icon = PhosphorIcons.sketchLogo(PhosphorIconsStyle.fill);
    } else if (isPremium) {
      gradientColors = [const Color(0xFF818CF8), const Color(0xFF6366F1)]; // Indigo for Premium
      title = '${tier?.name ?? 'Savvy'} Member';
      subtitle = expiryText ?? 'AI Coach Unlocked';
      icon = PhosphorIcons.crown(PhosphorIconsStyle.fill);
    } else {
      gradientColors = [AppColors.goldenYellow, const Color(0xFFD4AF37)]; // Gold for Free
      title = context.l10n.goPremium;
      subtitle = context.l10n.unlockAICoach;
      icon = PhosphorIcons.crown();
    }

    return AnimatedBuilder(
      animation: _glowAnimation,
      builder: (context, child) {
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: gradientColors.first.withOpacity(0.3),
                blurRadius: _glowAnimation.value,
                spreadRadius: _glowAnimation.value / 4,
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                if (Scaffold.maybeOf(context)?.isDrawerOpen ?? false) {
                  Navigator.pop(context);
                }
                openPaywall(context);
              },
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: gradientColors,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      color: isPremium || isPro ? Colors.white : Colors.black,
                      size: 22
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isPremium || isPro ? Colors.white : Colors.black, 
                              fontWeight: FontWeight.w900, 
                              fontSize: 14, 
                              letterSpacing: -0.2
                            )),
                          const SizedBox(height: 2),
                          Text(subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isPremium || isPro ? Colors.white.withOpacity(0.8) : Colors.black54, 
                              fontSize: 10.5, 
                              fontWeight: FontWeight.w600
                            )),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, 
                      color: isPremium || isPro ? Colors.white.withOpacity(0.8) : Colors.black54, 
                      size: 20
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
