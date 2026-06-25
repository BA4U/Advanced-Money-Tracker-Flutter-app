import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../providers/onboarding_provider.dart';
import '../../theme/colors.dart';

class StepWelcome extends ConsumerWidget {
  const StepWelcome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      color: AppColors.bgDeep,
      child: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 2),
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: AppColors.primaryColor.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                PhosphorIcons.coin(PhosphorIconsStyle.fill),
                size: 80,
                color: AppColors.primaryColor,
              ),
            ),
            const SizedBox(height: 40),
            const Text(
              'Welcome to\nAdvanced Money Tracker',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w900,
                color: AppColors.textMain,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 48),
              child: Text(
                'Track expenses, hit savings goals, and grow your wealth — all in one place.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w500,
                  height: 1.4,
                ),
              ),
            ),
            const Spacer(flex: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton(
                  onPressed: () => ref.read(onboardingProvider.notifier).advanceStep(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  child: const Text(
                    "Let's Start",
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () {
                final notifier = ref.read(onboardingProvider.notifier);
                notifier.skipStep();
              },
              child: Text(
                'Skip',
                style: TextStyle(color: AppColors.textMuted.withOpacity(0.6), fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 48),
            Text(
              'Step 1 of 5',
              style: TextStyle(color: AppColors.textMuted.withOpacity(0.4), fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
