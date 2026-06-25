import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../providers/onboarding_provider.dart';
import '../../services/auth_service.dart';
import '../../theme/colors.dart';
import 'step_welcome.dart';
import 'step_complete.dart';

class OnboardingCoordinator extends ConsumerStatefulWidget {
  const OnboardingCoordinator({super.key});

  @override
  ConsumerState<OnboardingCoordinator> createState() => _OnboardingCoordinatorState();
}

class _OnboardingCoordinatorState extends ConsumerState<OnboardingCoordinator> {
  String? _checkedUserId;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final syncStatus = ref.watch(userSyncProvider);

    if (_checkedUserId != user?.uid && user != null && syncStatus.valueOrNull == true) {
      _checkedUserId = user.uid;
      Future.microtask(() {
        ref.read(onboardingProvider.notifier).checkAndStart(user.uid);
      });
    }

    ref.listen<OnboardingState>(onboardingProvider, (_, state) {
      if (!state.isActive) return;
      switch (state.step) {
        case OnboardingStep.goals:
          context.go('/goals');
        case OnboardingStep.settings:
          context.go('/settings');
        case OnboardingStep.smartInput:
        case OnboardingStep.manualAdd:
          if (GoRouterState.of(context).uri.toString() != '/') context.go('/');
        default:
      }
    });

    final onboarding = ref.watch(onboardingProvider);
    if (!onboarding.isActive) return const SizedBox.shrink();

    return Stack(
      children: [
        if (onboarding.step == OnboardingStep.welcome)
          const StepWelcome(),
        if (onboarding.step == OnboardingStep.complete)
          StepComplete(onFinish: () async {
            if (user != null) {
              await ref.read(onboardingProvider.notifier).completeOnboarding(user.uid);
            }
          }),
        if (onboarding.step == OnboardingStep.smartInput)
          _StepOverlay(
            icon: PhosphorIcons.magicWand(PhosphorIconsStyle.fill),
            title: 'Log Your First Transaction',
            description: 'Try typing "income 50000 salary" in the bar below and press send, or tap the \u{1F3A4} mic and say "spent 200 on groceries"\n\nOnce a transaction is detected, we\'ll move to the next step.',
            stepIndicator: 'Step 2 of 5',
            onSkip: () => ref.read(onboardingProvider.notifier).advanceStep(),
          ),
        if (onboarding.step == OnboardingStep.manualAdd)
          _StepOverlay(
            icon: PhosphorIcons.plusCircle(PhosphorIconsStyle.fill),
            title: 'Add a Manual Expense',
            description: 'Tap the + button at the bottom, pick a category (e.g. Food), enter the amount, add a note, then tap Save\n\nYou\'ll automatically advance when the transaction is saved.',
            stepIndicator: 'Step 3 of 5',
            onSkip: () => ref.read(onboardingProvider.notifier).advanceStep(),
          ),
        if (onboarding.step == OnboardingStep.goals)
          _StepOverlay(
            icon: PhosphorIcons.target(PhosphorIconsStyle.fill),
            title: 'Set Your First Goal',
            description: 'Tap the + button, choose a category (e.g. "Emergency Fund"), set the target amount and deadline, then tap Save\n\nWe\'ll auto-advance once your goal is created.',
            stepIndicator: 'Step 4 of 5',
            onSkip: () => ref.read(onboardingProvider.notifier).advanceStep(),
          ),
        if (onboarding.step == OnboardingStep.settings)
          _StepOverlay(
            icon: PhosphorIcons.user(PhosphorIconsStyle.fill),
            title: 'Personalize Your Profile',
            description: 'Scroll down to "More about you", write a short bio about yourself, then tap Save Changes\n\nYou\'ll auto-advance once your profile is updated.',
            stepIndicator: 'Step 5 of 5',
            onSkip: () => ref.read(onboardingProvider.notifier).advanceStep(),
          ),
      ],
    );
  }
}

class _StepOverlay extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final String stepIndicator;
  final VoidCallback? onSkip;

  const _StepOverlay({
    required this.icon,
    required this.title,
    required this.description,
    required this.stepIndicator,
    this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black.withOpacity(0.7),
      child: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.primaryColor.withOpacity(0.15),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 48, color: AppColors.primaryColor),
                    ),
                    const SizedBox(height: 32),
                    Text(title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      )),
                    const SizedBox(height: 16),
                    Text(description,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        color: Colors.white.withOpacity(0.8),
                        fontWeight: FontWeight.w500,
                        height: 1.5,
                      )),
                    const SizedBox(height: 32),
                    if (onSkip != null)
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: onSkip,
                          icon: const Icon(Icons.arrow_forward_ios, size: 14),
                          label: const Text('Skip This Step'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white70,
                            side: BorderSide(color: Colors.white.withOpacity(0.2)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(stepIndicator,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.3),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      )),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 16,
              child: TextButton(
                onPressed: onSkip,
                style: TextButton.styleFrom(
                  backgroundColor: Colors.black38,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
                child: const Text('Skip', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
