import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/onboarding_provider.dart';
import '../../services/auth_service.dart';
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

    final isFullScreen = onboarding.step == OnboardingStep.welcome || onboarding.step == OnboardingStep.complete;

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
        if (!isFullScreen)
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            right: 16,
            child: TextButton(
              onPressed: () => ref.read(onboardingProvider.notifier).advanceStep(),
              style: TextButton.styleFrom(
                backgroundColor: Colors.black38,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
              child: const Text('Skip', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
            ),
          ),
      ],
    );
  }
}
