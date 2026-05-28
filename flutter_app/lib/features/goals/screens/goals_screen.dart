import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../models/goal.dart';
import '../widgets/goal_modal.dart';
import '../widgets/goal_card.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

enum GoalSort { date, targetAmount, savedAmount }

final goalSortProvider = StateProvider<GoalSort>((ref) => GoalSort.date);

final goalsStreamProvider = StreamProvider.family<List<Goal>, String>((ref, userId) {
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

class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final goalsAsync = ref.watch(goalsStreamProvider(user.uid));
    final perms = ref.watch(workspacePermissionsProvider);
    final sortMode = ref.watch(goalSortProvider);
    final isWeb = MediaQuery.of(context).size.width > 900;

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: goalsAsync.when(
        loading: () => const LoadingWidget(message: 'Loading your goals...'),
        error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: AppColors.danger))),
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

          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSummarySection(totalTarget, totalSaved, remaining, overallPercent, isWeb),
                const SizedBox(height: 40),
                _buildSortToolbar(ref),
                const SizedBox(height: 24),
                if (isWeb)
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 20,
                      mainAxisSpacing: 20,
                      mainAxisExtent: 180,
                    ),
                    itemCount: goals.length,
                    itemBuilder: (context, index) => GoalCard(
                      goal: goals[index],
                      onTap: RbacHelper.canEditGoals(perms) ? () => _showEditGoal(context, goals[index]) : null,
                    ),
                  )
                else
                  ...goals.map((goal) => Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: GoalCard(
                      goal: goal,
                      onTap: RbacHelper.canEditGoals(perms) ? () => _showEditGoal(context, goal) : null,
                    ),
                  )),
                const SizedBox(height: 100),
              ],
            ),
          );
        },
      ),
      floatingActionButton: (!isWeb && RbacHelper.canCreateGoals(perms))
          ? FloatingActionButton(
              onPressed: () => _showAddGoal(context),
              backgroundColor: AppColors.primaryColor,
              child: Icon(PhosphorIcons.plus(), color: Colors.white),
            )
          : null,
    );
  }

  Widget _buildSortToolbar(WidgetRef ref) {
    final sortMode = ref.watch(goalSortProvider);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const Text('Active Goals', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.textMain)),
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
              items: const [
                DropdownMenuItem(value: GoalSort.date, child: Text('Soonest First')),
                DropdownMenuItem(value: GoalSort.targetAmount, child: Text('Highest Target')),
                DropdownMenuItem(value: GoalSort.savedAmount, child: Text('Most Saved')),
              ],
              onChanged: (v) => ref.read(goalSortProvider.notifier).state = v!,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummarySection(double target, double saved, double remaining, double percent, bool isWeb) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: _MiniSummaryCard(label: 'TOTAL TARGET', value: target, color: AppColors.textMain)),
            const SizedBox(width: 16),
            Expanded(child: _MiniSummaryCard(label: 'TOTAL SAVED', value: saved, color: AppColors.success)),
            if (isWeb) ...[
              const SizedBox(width: 16),
              Expanded(child: _MiniSummaryCard(label: 'REMAINING', value: remaining, color: AppColors.textMuted)),
            ]
          ],
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border.withOpacity(0.3)),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('OVERALL PROGRESS', style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1)),
                  Text('${(percent * 100).toInt()}%', style: const TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.w900, fontSize: 18)),
                ],
              ),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: LinearProgressIndicator(
                  value: percent,
                  minHeight: 12,
                  backgroundColor: AppColors.bgDeep,
                  valueColor: const AlwaysStoppedAnimation(AppColors.primaryColor),
                ),
              ),
              if (!isWeb) ...[
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Remaining: ${Formatters.compactCurrency(remaining)}', style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
                    const Text('Keep pushing!', style: TextStyle(color: AppColors.success, fontSize: 12, fontWeight: FontWeight.w900)),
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
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1)),
          const SizedBox(height: 8),
          Text(Formatters.compactCurrency(value), style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }
}
