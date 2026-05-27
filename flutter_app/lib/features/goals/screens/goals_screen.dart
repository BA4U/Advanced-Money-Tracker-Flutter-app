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
import '../../../core/widgets/premium_guard.dart';
import '../../../core/services/gemini_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';

enum GoalSort { date, targetAmount, savedAmount }

final goalSortProvider = StateProvider<GoalSort>((ref) => GoalSort.date);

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
    final sortMode = ref.watch(goalSortProvider);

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

          // Apply Sorting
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
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSummarySection(totalTarget, totalSaved, remaining, overallPercent),
                const SizedBox(height: 24),
                _buildSortToolbar(ref),
                const SizedBox(height: 24),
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

  Widget _buildSortToolbar(WidgetRef ref) {
    final sortMode = ref.watch(goalSortProvider);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const Text('All Goals', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textMain)),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border.withOpacity(0.3)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<GoalSort>(
              value: sortMode,
              icon: Icon(PhosphorIcons.caretDown(), size: 14, color: AppColors.textMuted),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textMain),
              items: [
                DropdownMenuItem(value: GoalSort.date, child: Text('Soonest')),
                DropdownMenuItem(value: GoalSort.targetAmount, child: Text('Target Amount')),
                DropdownMenuItem(value: GoalSort.savedAmount, child: Text('Saved Amount')),
              ],
              onChanged: (v) => ref.read(goalSortProvider.notifier).state = v!,
            ),
          ),
        ),
      ],
    );
  }

  void _deleteGoal(BuildContext context, WidgetRef ref, Goal goal) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Delete Goal?', style: TextStyle(color: AppColors.textMain)),
        content: Text('Are you sure you want to delete "${goal.name}"?', style: const TextStyle(color: AppColors.textMuted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final user = ref.read(currentUserProvider);
      final workspaceId = ref.read(activeWorkspaceProvider) ?? user?.uid;
      await ref.read(firestoreServiceProvider).goals.doc(goal.id).delete();
      if (user != null && workspaceId != null) {
        await ref.read(firestoreServiceProvider).recordLog(
          workspaceId: workspaceId,
          userId: user.uid,
          userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
          action: 'deleted',
          entityType: 'goal',
          entityName: goal.name,
        );
      }
    }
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

class _GoalCard extends ConsumerWidget {
  final Goal goal;
  final VoidCallback? onTap;
  const _GoalCard({required this.goal, this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remaining = (goal.targetAmount - goal.currentSaved).clamp(0.0, goal.targetAmount);
    final dateStr = DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(goal.targetDate));
    final isExpired = goal.targetDate < DateTime.now().millisecondsSinceEpoch;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 20, offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Main Card Content (Click to Edit)
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  goal.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: AppColors.textMain, letterSpacing: -0.5),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: AppColors.bgElevated,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  (goal.category ?? 'GENERAL').toUpperCase(),
                                  style: const TextStyle(fontSize: 10, color: AppColors.textMuted, fontWeight: FontWeight.w900, letterSpacing: 0.5),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [
                        _GoalMeta(icon: PhosphorIcons.calendarBlank(), text: dateStr, color: AppColors.primaryColor),
                        _GoalMeta(icon: PhosphorIcons.target(), text: Formatters.compactCurrency(goal.targetAmount), color: AppColors.textMuted),
                        _GoalMeta(icon: PhosphorIcons.piggyBank(), text: Formatters.compactCurrency(goal.currentSaved), color: AppColors.success),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Progress', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textMain)),
                        Text('${(goal.progress * 100).toInt()}%', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.textMain)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: LinearProgressIndicator(
                        value: goal.progress,
                        backgroundColor: AppColors.bgElevated,
                        valueColor: AlwaysStoppedAnimation(goal.progress >= 1 ? AppColors.success : AppColors.primaryColor),
                        minHeight: 10,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('Remaining: ${Formatters.compactCurrency(remaining)}',
                      style: const TextStyle(fontSize: 13, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
          
          // Separate Click Target for Tip
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: _GoalSmartTip(goal: goal, isExpired: isExpired),
          ),
        ],
      ),
    );
  }
}

class _CircleActionBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final Color color;
  const _CircleActionBtn({required this.icon, required this.onTap, required this.color});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.bgElevated,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, size: 18, color: color),
      ),
    );
  }
}

class _GoalMeta extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;
  const _GoalMeta({required this.icon, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textMain)),
      ],
    );
  }
}

class _GoalSmartTip extends ConsumerWidget {
  final Goal goal;
  final bool isExpired;
  const _GoalSmartTip({required this.goal, required this.isExpired});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<DocumentSnapshot>(
      future: FirebaseFirestore.instance.collection('users').doc(ref.read(currentUserProvider)?.uid).get(),
      builder: (context, snapshot) {
        final userData = snapshot.data?.data() as Map<String, dynamic>? ?? {};
        final tier = userData['tier'] ?? 'free';
        final isPremium = tier == 'premium' || tier == 'pro';
        
        String tipText;
        if (isExpired && goal.progress < 1.0) {
          tipText = "Target date passed. Let AI help you re-plan this!";
        } else if (goal.progress >= 1.0) {
          tipText = "Goal achieved! Get ideas for your next milestone.";
        } else {
          // Curiosity driven text
          tipText = isPremium 
            ? "Want to achieve this sooner? See your personalized AI strategy."
            : "Want to hit this target faster? Unlock AI Smart Strategies.";
        }

        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              if (isPremium) {
                // TODO: Open AI Insight Modal with full context
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Analyzing your finances for the best strategy...'), backgroundColor: AppColors.primaryColor),
                );
              } else {
                context.push('/premium');
              }
            },
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.primaryColor.withOpacity(0.08),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.primaryColor.withOpacity(0.15)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tipText,
                      style: const TextStyle(color: AppColors.primaryColor, fontSize: 13, fontWeight: FontWeight.w700, height: 1.4),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(PhosphorIcons.caretRight(PhosphorIconsStyle.bold), color: AppColors.primaryColor, size: 16),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
