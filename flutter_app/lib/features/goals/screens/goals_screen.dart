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
import 'package:phosphor_flutter/phosphor_flutter.dart';

final goalsProvider = FutureProvider.family<List<Goal>, String>((ref, userId) async {
  final firestore = ref.read(firestoreServiceProvider);
  final snapshot = await firestore.userGoals(userId).get();
  return snapshot.docs
      .map((doc) => Goal.fromMap(doc.data() as Map<String, dynamic>, doc.id))
      .toList();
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

    final goalsAsync = ref.watch(goalsProvider(user.uid));

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: goalsAsync.when(
        loading: () => const LoadingWidget(message: 'Loading goals...'),
        error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: AppColors.danger))),
        data: (goals) => goals.isEmpty
            ? EmptyState(
                message: 'No goals yet', 
                actionLabel: 'Add Goal', 
                onAction: () => _showAddGoal(context)
              )
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: goals.length,
                itemBuilder: (context, index) {
                  final goal = goals[index];
                  return _GoalCard(goal: goal);
                },
              ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddGoal(context),
        backgroundColor: AppColors.primaryColor,
        child: Icon(PhosphorIcons.plus(), color: Colors.white),
      ),
    );
  }

  void _showAddGoal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => GoalModal(),
    );
  }
}

class _GoalCard extends StatelessWidget {
  final Goal goal;
  const _GoalCard({required this.goal});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 4)),
        ],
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
    );
  }
}
