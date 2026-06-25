import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/onboarding_provider.dart';
import '../../services/auth_service.dart';
import 'step_welcome.dart';
import 'step_transactions.dart';
import 'step_goals.dart';
import 'step_settings.dart';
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

    if (_checkedUserId != user?.uid && user != null && syncStatus.value == true) {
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
        if (onboarding.step == OnboardingStep.smartInput || onboarding.step == OnboardingStep.manualAdd)
          StepTransactionsOverlay(step: onboarding.step),
        if (onboarding.step == OnboardingStep.goals)
          const StepGoalsOverlay(),
        if (onboarding.step == OnboardingStep.settings)
          const StepSettingsOverlay(),
        if (onboarding.step == OnboardingStep.complete)
          StepComplete(onFinish: () async {
            if (user != null) {
              await ref.read(onboardingProvider.notifier).completeOnboarding(user.uid);
            }
          }),
      ],
    );
  }
}
