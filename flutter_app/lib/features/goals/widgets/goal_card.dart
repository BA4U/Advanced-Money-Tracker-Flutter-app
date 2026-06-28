import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/suggestion_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../dashboard/screens/dashboard_screen.dart';
import '../../transactions/providers/category_provider.dart';
import '../../transactions/models/category_type.dart';
import '../models/goal.dart';
import '../../../core/utils/l10n_ext.dart';

class GoalCard extends ConsumerWidget {
  final Goal goal;
  final VoidCallback? onTap;
  final String? currency;
  final bool compact;

  const GoalCard({
    super.key,
    required this.goal,
    this.onTap,
    this.currency,
    this.compact = false,
  });

  IconData _getIcon(String? iconName) {
    switch (iconName) {
      case 'money': return PhosphorIcons.money();
      case 'briefcase': return PhosphorIcons.briefcase();
      case 'bag': return PhosphorIcons.bag();
      case 'gameController': return PhosphorIcons.gameController();
      case 'piggyBank': return PhosphorIcons.piggyBank();
      case 'chartLineUp': return PhosphorIcons.chartLineUp();
      case 'target': return PhosphorIcons.target();
      case 'calendarCheck': return PhosphorIcons.calendarCheck();
      case 'pizza': return PhosphorIcons.pizza();
      case 'car': return PhosphorIcons.car();
      case 'house': return PhosphorIcons.house();
      case 'lightning': return PhosphorIcons.lightning();
      case 'heart': return PhosphorIcons.heart();
      default: return PhosphorIcons.tag();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remaining = (goal.targetAmount - goal.currentSaved).clamp(0.0, goal.targetAmount);
    final dateStr = DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(goal.targetDate));
    final isExpired = goal.targetDate < DateTime.now().millisecondsSinceEpoch;
    
    final categories = ref.watch(categoryTypesProvider).valueOrNull ?? [];
    final categoryType = categories.firstWhere(
      (c) => c.name.toLowerCase() == (goal.category ?? '').toLowerCase(),
      orElse: () => CategoryType(id: '', name: goal.category ?? 'General', transactionType: 'goal', color: '#3B82F6', icon: 'tag'),
    );

    Color catColor;
    try {
      catColor = Color(int.parse(categoryType.color.replaceAll('#', '0xFF')));
    } catch (_) {
      catColor = AppColors.primaryColor;
    }

    return Container(
      margin: EdgeInsets.only(bottom: compact ? 0 : 20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 24, offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(28),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: catColor.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(_getIcon(categoryType.icon), color: catColor, size: 24),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                goal.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w900, fontSize: compact ? 18 : 20, color: AppColors.textMain, letterSpacing: -0.5),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                (goal.category ?? 'GENERAL').toUpperCase(),
                                style: TextStyle(fontSize: 10, color: catColor, fontWeight: FontWeight.w900, letterSpacing: 0.5),
                              ),
                            ],
                          ),
                        ),
                        if (goal.progress >= 1)
                          Icon(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), color: AppColors.success, size: 24),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      spacing: 20,
                      runSpacing: 10,
                      children: [
                        _GoalMeta(icon: PhosphorIcons.calendarBlank(), text: dateStr, color: AppColors.primaryColor),
                        _GoalMeta(icon: PhosphorIcons.target(), text: Formatters.compactCurrency(goal.targetAmount, currencyCode: currency ?? 'INR'), color: AppColors.textMuted),
                        _GoalMeta(icon: PhosphorIcons.piggyBank(), text: Formatters.compactCurrency(goal.currentSaved, currencyCode: currency ?? 'INR'), color: AppColors.success),
                      ],
                    ),
                    const SizedBox(height: 28),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(context.l10n.goalProgress, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textMain)),
                        Text('${(goal.progress * 100).toInt()}%', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.primaryColor)),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(100),
                      child: LinearProgressIndicator(
                        value: goal.progress,
                        backgroundColor: AppColors.bgDeep,
                        valueColor: AlwaysStoppedAnimation(goal.progress >= 1 ? AppColors.success : AppColors.primaryColor),
                        minHeight: 12,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text('${context.l10n.remaining}: ${Formatters.compactCurrency(remaining, currencyCode: currency ?? 'INR')}',
                            style: const TextStyle(fontSize: 13, color: AppColors.textMuted, fontWeight: FontWeight.w700),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (goal.progress >= 1)
                          const Padding(
                            padding: EdgeInsets.only(left: 8.0),
                            child: Text('ACHIEVED!', style: TextStyle(color: AppColors.success, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          
          if (!compact)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                children: [
                  // --- SAVING DISCIPLINE RISK ---
                  if (goal.progress < 1.0 && !isExpired) ...[
                    StreamBuilder<Map<String, dynamic>>(
                      stream: ref.read(suggestionServiceProvider).configStream,
                      builder: (context, snapshot) {
                        final config = snapshot.data ?? {};
                        final user = ref.read(currentUserProvider);
                        final balance = ref.watch(netBalanceProvider(user?.uid ?? ''));

                        return FutureBuilder<DocumentSnapshot>(
                          future: ref.read(firestoreServiceProvider).userDoc(user?.uid ?? '').get(),
                          builder: (context, userSnap) {
                            final userData = userSnap.data?.data() as Map<String, dynamic>? ?? {};
                            final tier = userData['tier'] ?? 'free';
                            
                            final suggestion = ref.read(suggestionServiceProvider).getGoalSuggestion(
                              config: config,
                              tier: tier,
                              monthlyRequired: goal.monthlyRequired,
                              impact: goal.missImpact,
                              goalName: goal.name,
                              userBalance: balance,
                            );

                            return Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => context.push('/subscription'),
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AppColors.warning.withOpacity(0.05),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: AppColors.warning.withOpacity(0.1)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Row(
                                              children: [
                                                Icon(PhosphorIcons.trendUp(PhosphorIconsStyle.fill), color: AppColors.warning, size: 16),
                                                const SizedBox(width: 8),
                                                const Expanded(
                                                  child: Text('Monthly Saving Needed:', 
                                                    style: TextStyle(color: AppColors.warning, fontSize: 11, fontWeight: FontWeight.bold),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(Formatters.compactCurrency(goal.monthlyRequired, currencyCode: currency ?? 'INR'),
                                            style: const TextStyle(color: AppColors.warning, fontSize: 12, fontWeight: FontWeight.w900)),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              suggestion,
                                              style: const TextStyle(color: AppColors.textMain, fontSize: 12, fontWeight: FontWeight.w600, height: 1.3),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Icon(PhosphorIcons.caretRight(), color: AppColors.warning, size: 14),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }
                        );
                      }
                    ),
                    const SizedBox(height: 16),
                  ],
                ],
              ),
            ),
        ],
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
