import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/utils/error_handler.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/onboarding/spotlight_helper.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../models/goal.dart';
import '../widgets/goal_modal.dart';
import '../widgets/goal_card.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/utils/l10n_ext.dart';

enum GoalSort { date, targetAmount, savedAmount }

final goalSortProvider = StateProvider<GoalSort>((ref) => GoalSort.date);

final goalsStreamProvider = StreamProvider.family<List<Goal>, String>((ref, userId) {
  // EDGE CASE FIX: Wait for user sync
  final syncStatus = ref.watch(userSyncProvider);
  if (syncStatus.valueOrNull != true) return const Stream.empty();

  final firestore = ref.read(firestoreServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  
  return firestore.userGoals(activeWorkspaceId).snapshots().map((snapshot) {
    final list = snapshot.docs
        .map((doc) => Goal.fromMap(doc.data() as Map<String, dynamic>, doc.id))
        .toList();
        
    list.sort((a, b) => (b.createdAt).compareTo(a.createdAt));
    return list;
  });
});

class GoalsScreen extends ConsumerStatefulWidget {
  const GoalsScreen({super.key});

  @override
  ConsumerState<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends ConsumerState<GoalsScreen> {
  final _createGoalKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final onboarding = ref.watch(onboardingProvider);

    ref.listen(goalsStreamProvider(user.uid), (prev, next) {
      if (!ref.read(onboardingProvider).isActive) return;
      final prevCount = prev?.valueOrNull?.length ?? 0;
      final nextCount = next.valueOrNull?.length ?? 0;
      if (nextCount > prevCount && prev != null && prev.hasValue) {
        ref.read(onboardingProvider.notifier).markGoalCreated();
      }
    });

    final goalsAsync = ref.watch(goalsStreamProvider(user.uid));
    final perms = ref.watch(workspacePermissionsProvider);
    final sortMode = ref.watch(goalSortProvider);
    final isWeb = MediaQuery.of(context).size.width > 900;

    return Stack(
      children: [
        Scaffold(
          backgroundColor: AppColors.bgDeep,
          body: goalsAsync.when(
        loading: () => const LoadingWidget(message: 'Loading your goals...'),
        error: (e, _) => Center(child: Text(ErrorHandler.userFriendlyError(e), style: const TextStyle(color: AppColors.danger))),
        data: (rawGoals) {
          if (rawGoals.isEmpty) {
            return EmptyState(
              message: 'Plan targets. Track progress. Stay on pace.', 
              actionLabel: RbacHelper.canCreateGoals(perms) ? 'Create New Goal' : null, 
              onAction: RbacHelper.canCreateGoals(perms) ? () => _showAddGoal(context) : null,
            );
          }

          final goals = [...rawGoals];
          if (sortMode == GoalSort.date) {
            goals.sort((a, b) => (a.targetDate ?? 0).compareTo(b.targetDate ?? 0));
          } else if (sortMode == GoalSort.targetAmount) {
            goals.sort((a, b) => b.targetAmount.compareTo(a.targetAmount));
          } else if (sortMode == GoalSort.savedAmount) {
            goals.sort((a, b) => b.currentSaved.compareTo(a.currentSaved));
          }

          final totalTarget = goals.fold(0.0, (sum, g) => sum + g.targetAmount);
          final totalSaved = goals.fold(0.0, (sum, g) => sum + g.currentSaved);
          final remaining = totalTarget - totalSaved;
          final overallPercent = totalTarget > 0 ? (totalSaved / totalTarget) : 0.0;

          return Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.l10n.goalsSubtitle,
                      style: const TextStyle(fontSize: 18, color: AppColors.white, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 16),
                    _buildSummarySection(context, totalTarget, totalSaved, remaining, overallPercent, isWeb),
                    const SizedBox(height: 32),
                    _buildSortToolbar(ref),
                    const SizedBox(height: 20),
                    if (isWeb)
                      _buildWebGoalGrid(context, goals, perms)
                    else
                      ...goals.map((goal) => GoalCard(
                        goal: goal,
                        compact: false,
                        onTap: RbacHelper.canEditGoals(perms) ? () => _showEditGoal(context, goal) : null,
                      )),
                    const SizedBox(height: 24),
                    if (RbacHelper.canCreateGoals(perms))
                      _buildAddGoalButton(context, isWeb),
                    const SizedBox(height: 100),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
    if (onboarding.isActive && onboarding.step == OnboardingStep.goals)
      SpotlightOverlay(
        targetKey: _createGoalKey,
        title: 'Set Your First Goal',
        description: 'Tap the + button below to create a goal.\n\n'
            'Step 1: Choose a category — try "Emergency Fund" or "Trip".\n'
            'Step 2: Set a target amount and deadline.\n'
            'Step 3: Tap Save — that is it!',
        stepIndicator: 'Step 4 of 5',
        onSkip: () => ref.read(onboardingProvider.notifier).advanceStep(),
      ),
  ],
);
  }

  /// Two-column layout that lets each card keep its natural height,
  /// avoiding the dead space caused by fixed aspect-ratio grid cells.
  Widget _buildWebGoalGrid(BuildContext context, List<Goal> goals, dynamic perms) {
    final left = <Widget>[];
    final right = <Widget>[];
    for (var i = 0; i < goals.length; i++) {
      // GoalCard already applies a bottom margin in non-compact mode.
      final card = GoalCard(
        goal: goals[i],
        compact: false,
        onTap: RbacHelper.canEditGoals(perms) ? () => _showEditGoal(context, goals[i]) : null,
      );
      (i.isEven ? left : right).add(card);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Column(children: left)),
        const SizedBox(width: 24),
        Expanded(child: Column(children: right)),
      ],
    );
  }

  Widget _buildAddGoalButton(BuildContext context, bool isWeb) {
    return Center(
      child: Container(
        key: _createGoalKey,
        width: double.infinity,
        constraints: BoxConstraints(maxWidth: isWeb ? 400 : double.infinity),
        child: ElevatedButton.icon(
          onPressed: () => _showAddGoal(context),
          icon: Icon(PhosphorIcons.plus(PhosphorIconsStyle.bold), size: 20),
          label: Text(context.l10n.createNewGoal.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14, letterSpacing: 1)),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryColor,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            elevation: 8,
            shadowColor: AppColors.primaryColor.withOpacity(0.4),
          ),
        ),
      ),
    );
  }

  Widget _buildSortToolbar(WidgetRef ref) {
    final sortMode = ref.watch(goalSortProvider);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(ref.context.l10n.activeGoals, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.textMain)),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border.withOpacity(0.5)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<GoalSort>(
              value: sortMode,
              icon: Icon(PhosphorIcons.caretDown(), size: 14, color: AppColors.textMuted),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textMain),
              items: [
                DropdownMenuItem(value: GoalSort.date, child: Text(ref.context.l10n.soonestFirst)),
                DropdownMenuItem(value: GoalSort.targetAmount, child: Text(ref.context.l10n.highestTarget)),
                DropdownMenuItem(value: GoalSort.savedAmount, child: Text(ref.context.l10n.mostSaved)),
              ],
              onChanged: (v) => ref.read(goalSortProvider.notifier).state = v!,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummarySection(BuildContext context, double target, double saved, double remaining, double percent, bool isWeb) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: _MiniSummaryCard(label: context.l10n.goalTarget.toUpperCase(), value: target, color: AppColors.textMain)),
            const SizedBox(width: 12),
            Expanded(child: _MiniSummaryCard(label: context.l10n.goalCurrent.toUpperCase(), value: saved, color: AppColors.success)),
            if (isWeb) ...[
              const SizedBox(width: 12),
              Expanded(child: _MiniSummaryCard(label: context.l10n.left.toUpperCase(), value: remaining, color: AppColors.textMuted)),
            ]
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border.withOpacity(0.3)),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(context.l10n.goalProgress.toUpperCase(), style: const TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1)),
                  Text('${(percent * 100).toInt()}%', style: const TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.w900, fontSize: 16)),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: percent,
                  minHeight: 10,
                  backgroundColor: AppColors.bgDeep,
                  valueColor: const AlwaysStoppedAnimation(AppColors.primaryColor),
                ),
              ),
              if (!isWeb) ...[
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('${context.l10n.left}: ${Formatters.compactCurrency(remaining)}', style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600)),
                    const Text('Keep pushing!', style: TextStyle(color: AppColors.success, fontSize: 11, fontWeight: FontWeight.w900)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  void _showAddGoal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const GoalModal(),
    );
  }

  void _showEditGoal(BuildContext context, Goal goal) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => GoalModal(goal: goal),
    );
  }
}

class _MiniSummaryCard extends StatelessWidget {
  final String label;
  final double value;
  final Color color;
  const _MiniSummaryCard({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(Formatters.compactCurrency(value), style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }
}
