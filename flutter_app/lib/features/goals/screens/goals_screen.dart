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
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

// Changed to StreamProvider for Real-time Syncing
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

final goalIcons = {
  'general': PhosphorIcons.coin(),
  'trip': PhosphorIcons.airplane(),
  'emergency': PhosphorIcons.shieldCheck(),
  'purchase': PhosphorIcons.shoppingCart(),
};

class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final goalsAsync = ref.watch(goalsStreamProvider(user.uid));
    final perms = ref.watch(workspacePermissionsProvider);

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: goalsAsync.when(
        loading: () => const LoadingWidget(message: 'Loading your goals...'),
        error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: AppColors.danger))),
        data: (goals) {
          if (goals.isEmpty) {
            return EmptyState(
              message: 'Plan targets. Track progress. Stay on pace.', 
              actionLabel: RbacHelper.canCreateGoals(perms) ? 'Create New Goal' : null, 
              onAction: RbacHelper.canCreateGoals(perms) ? () => _showAddGoal(context) : null,
            );
          }

          final totalTarget = goals.fold(0.0, (sum, g) => sum + g.targetAmount);
          final totalSaved = goals.fold(0.0, (sum, g) => sum + g.currentSaved);
          final remaining = totalTarget - totalSaved;
          final overallPercent = totalTarget > 0 ? (totalSaved / totalTarget) : 0.0;

          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSummarySection(totalTarget, totalSaved, remaining, overallPercent),
                const SizedBox(height: 32),
                const Text('All Goals', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textMain)),
                const SizedBox(height: 16),
                ...goals.map((goal) => _GoalCard(
                  goal: goal,
                  onTap: RbacHelper.canEditGoals(perms) ? () => _showEditGoal(context, goal) : null,
                )),
              ],
            ),
          );
        },
      ),
      floatingActionButton: RbacHelper.canCreateGoals(perms)
          ? FloatingActionButton(
              onPressed: () => _showAddGoal(context),
              backgroundColor: AppColors.primaryColor,
              child: Icon(PhosphorIcons.plus(), color: Colors.white),
            )
          : null,
    );
  }

  Widget _buildSummarySection(double target, double saved, double remaining, double percent) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: _MiniSummaryCard(label: 'Total Target', value: target, color: AppColors.textMain)),
            const SizedBox(width: 12),
            Expanded(child: _MiniSummaryCard(label: 'Total Saved', value: saved, color: AppColors.success)),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(20),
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
                  const Text('Overall Progress', style: TextStyle(color: AppColors.textMuted, fontSize: 13, fontWeight: FontWeight.w600)),
                  Text('${(percent * 100).toInt()}%', style: const TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.w900, fontSize: 16)),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: percent,
                  minHeight: 10,
                  backgroundColor: AppColors.bgElevated,
                  valueColor: const AlwaysStoppedAnimation(AppColors.primaryColor),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Remaining: ${Formatters.compactCurrency(remaining)}', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                  const Text('Keep going!', style: TextStyle(color: AppColors.success, fontSize: 12, fontWeight: FontWeight.bold)),
                ],
              ),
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
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(Formatters.compactCurrency(value), style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _GoalCard extends StatelessWidget {
  final Goal goal;
  final VoidCallback? onTap;
  const _GoalCard({required this.goal, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border.withOpacity(0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primaryColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        goalIcons[goal.category] ?? PhosphorIcons.coin(),
                        color: AppColors.primaryColor, size: 22,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(goal.name,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: AppColors.textMain)),
                          const SizedBox(height: 2),
                          Text('Target: ${Formatters.compactCurrency(goal.targetAmount)}',
                            style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w500)),
                        ],
                      ),
                    ),
                    if (goal.category != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.bgElevated,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(goal.category!.toUpperCase(),
                          style: const TextStyle(fontSize: 10, color: AppColors.textMuted, fontWeight: FontWeight.bold)),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(
                    value: goal.progress,
                    backgroundColor: AppColors.bgElevated,
                    valueColor: AlwaysStoppedAnimation(
                      goal.progress >= 1 ? AppColors.success : AppColors.primaryColor,
                    ),
                    minHeight: 8,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('${Formatters.compactCurrency(goal.currentSaved)} saved',
                      style: const TextStyle(fontSize: 13, color: AppColors.textMain, fontWeight: FontWeight.w600)),
                    Text('${(goal.progress * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primaryColor)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
