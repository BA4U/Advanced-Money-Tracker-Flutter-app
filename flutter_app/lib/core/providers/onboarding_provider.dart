import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum OnboardingStep { welcome, smartInput, manualAdd, goals, settings, complete }

class OnboardingState {
  final bool isActive;
  final OnboardingStep step;
  final bool transactionCreated;
  final bool goalCreated;
  final bool aboutMeUpdated;

  const OnboardingState({
    this.isActive = false,
    this.step = OnboardingStep.welcome,
    this.transactionCreated = false,
    this.goalCreated = false,
    this.aboutMeUpdated = false,
  });

  OnboardingState copyWith({
    bool? isActive,
    OnboardingStep? step,
    bool? transactionCreated,
    bool? goalCreated,
    bool? aboutMeUpdated,
  }) {
    return OnboardingState(
      isActive: isActive ?? this.isActive,
      step: step ?? this.step,
      transactionCreated: transactionCreated ?? this.transactionCreated,
      goalCreated: goalCreated ?? this.goalCreated,
      aboutMeUpdated: aboutMeUpdated ?? this.aboutMeUpdated,
    );
  }
}

class OnboardingNotifier extends StateNotifier<OnboardingState> {
  OnboardingNotifier() : super(const OnboardingState());

  Future<void> checkAndStart(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final completed = prefs.getBool('onboarding_${uid}') ?? false;
    if (!completed) {
      state = const OnboardingState(isActive: true, step: OnboardingStep.welcome);
    }
  }

  void advanceStep() {
    final steps = OnboardingStep.values;
    final currentIndex = steps.indexOf(state.step);
    if (currentIndex < steps.length - 1) {
      state = state.copyWith(step: steps[currentIndex + 1]);
    }
  }

  void skipStep() {
    advanceStep();
  }

  void markTransactionCreated() {
    if (state.step == OnboardingStep.smartInput) {
      state = state.copyWith(transactionCreated: true, step: OnboardingStep.manualAdd);
    } else if (state.step == OnboardingStep.manualAdd) {
      state = state.copyWith(transactionCreated: true, step: OnboardingStep.goals);
    }
  }

  void markGoalCreated() {
    state = state.copyWith(goalCreated: true);
    if (state.step == OnboardingStep.goals) {
      advanceStep();
    }
  }

  void markAboutMeUpdated() {
    state = state.copyWith(aboutMeUpdated: true);
    if (state.step == OnboardingStep.settings) {
      advanceStep();
    }
  }

  Future<void> completeOnboarding(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarding_${uid}', true);
    state = const OnboardingState();
  }
}

final onboardingProvider = StateNotifierProvider<OnboardingNotifier, OnboardingState>((ref) {
  return OnboardingNotifier();
});
