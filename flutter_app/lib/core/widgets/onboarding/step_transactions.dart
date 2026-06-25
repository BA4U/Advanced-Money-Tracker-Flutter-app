import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../providers/onboarding_provider.dart';
import '../../theme/colors.dart';

class StepTransactionsOverlay extends ConsumerWidget {
  final OnboardingStep step;
  const StepTransactionsOverlay({super.key, required this.step});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSmartInput = step == OnboardingStep.smartInput;

    return Container(
      color: Colors.black.withOpacity(0.55),
      child: Column(
        children: [
          const Spacer(),
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.fromLTRB(28, 16, 28, 28),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40, height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border.withOpacity(0.3),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.primaryColor.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        isSmartInput ? PhosphorIcons.magicWand() : PhosphorIcons.plusCircle(PhosphorIconsStyle.fill),
                        color: AppColors.primaryColor,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        isSmartInput ? 'Quick Log Your Income' : 'Add an Expense',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textMain,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  isSmartInput
                    ? 'Try typing "income 50,000" in the Quick Log text bar above, or tap the 🎤 mic button to speak it. The fastest way to log income!'
                    : 'Tap the + button below to add a manual expense. Pick a category, enter the amount, and add a note.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w500,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: () => ref.read(onboardingProvider.notifier).markTransactionCreated(),
                    icon: Icon(PhosphorIcons.check(PhosphorIconsStyle.bold), size: 20),
                    label: Text(
                      isSmartInput ? "I added income! ✅" : "I added an expense! ✅",
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.success,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      elevation: 0,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () => ref.read(onboardingProvider.notifier).skipStep(),
                    child: Text(
                      'Skip',
                      style: TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Center(
                  child: Text(
                    'Step ${isSmartInput ? '2' : '3'} of 5',
                    style: TextStyle(color: AppColors.textMuted.withOpacity(0.4), fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
