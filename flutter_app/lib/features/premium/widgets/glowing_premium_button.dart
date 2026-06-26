import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/colors.dart';
import '../providers/premium_provider.dart';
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
    
    // If they have the highest tier (Pro), we hide the upgrade button
    if (isPro) return const SizedBox.shrink();

    return AnimatedBuilder(
      animation: _glowAnimation,
      builder: (context, child) {
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: (isPremium ? Colors.purple : AppColors.primaryColor).withOpacity(0.3),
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
                context.push('/subscription');
              },
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isPremium 
                      ? [const Color(0xFF6366F1), const Color(0xFFA855F7)] // Purple gradient for Pro upgrade
                      : [AppColors.goldenYellow, const Color(0xFFD4AF37)], // Golden yellow gradient for Premium
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Icon(
                      isPremium ? PhosphorIcons.crown(PhosphorIconsStyle.fill) : PhosphorIcons.crown(),
                      color: Colors.black,
                      size: 22
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(isPremium ? context.l10n.upgradeToPro : context.l10n.goPremium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 14, letterSpacing: -0.2)),
                          const SizedBox(height: 2),
                          Text(isPremium ? context.l10n.unlockProMax : context.l10n.unlockAICoach,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.black54, fontSize: 10.5, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.black54, size: 20),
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
