import '../../../core/services/in_app_review_service.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/suggestion_service.dart';
import '../../premium/open_paywall.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/gemini_service.dart';
import '../../../core/services/financial_snapshot_service.dart';
import '../../dashboard/screens/dashboard_screen.dart';
import '../../transactions/providers/category_provider.dart';
import '../../transactions/models/category_type.dart';
import '../models/goal.dart';
import '../../../core/utils/l10n_ext.dart';
import '../../workspace/providers/workspace_provider.dart';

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
    // A goal at 100% is the happiest moment in the app: the right time for
    // Google's rating card (once per goal, subject to the service's rules).
    if (goal.progress >= 1) {
      unawaited(InAppReviewService.goalReached(goal.id ?? ''));
    }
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
                    Consumer(
                      builder: (context, ref, child) {
                        final user = ref.read(authServiceProvider).currentUser;
                        final userProfileAsync = ref.watch(userProfileStreamProvider(user?.uid ?? ''));
                        final balance = ref.watch(netBalanceProvider(user?.uid ?? ''));
                        
                        return userProfileAsync.maybeWhen(
                          data: (userData) {
                            final tier = userData['tier'] ?? 'free';
                            final isPaid = tier == 'premium' || tier == 'pro';
                            
                            // Get config for fallback templates
                            // Note: SuggestionService config is used for free users
                            final suggestion = ref.read(suggestionServiceProvider).getGoalSuggestion(
                              config: {}, // We can pass cached config if needed
                              tier: tier,
                              monthlyRequired: goal.monthlyRequired,
                              impact: goal.missImpact,
                              goalName: goal.name,
                              userBalance: balance,
                            );

                            return Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: isPaid
                                    ? () {
                                        final contextStr = 'Goal: ${goal.name}, Target: ${Formatters.compactCurrency(goal.targetAmount, currencyCode: currency ?? 'INR')}, Saved: ${Formatters.compactCurrency(goal.currentSaved, currencyCode: currency ?? 'INR')}, Monthly Required: ${Formatters.compactCurrency(goal.monthlyRequired, currencyCode: currency ?? 'INR')}, Target Date: ${DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(goal.targetDate))}, Current Balance: ${Formatters.compactCurrency(balance, currencyCode: currency ?? 'INR')}.';
                                        final question = 'Deep AI Analysis for my goal "${goal.name}". Can I realistically reach this on time? Give me actionable adjustments and timeline projection.';
                                        context.push('/ai-coach', extra: {'context': contextStr, 'question': question});
                                      }
                                    : () => openPaywall(context),
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isPaid ? AppColors.primaryColor.withOpacity(0.05) : AppColors.warning.withOpacity(0.05),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: isPaid ? AppColors.primaryColor.withOpacity(0.15) : AppColors.warning.withOpacity(0.1)),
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
                                                Icon(
                                                  isPaid ? PhosphorIcons.robot(PhosphorIconsStyle.fill) : PhosphorIcons.trendUp(PhosphorIconsStyle.fill),
                                                  color: isPaid ? AppColors.primaryColor : AppColors.warning, size: 16),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(isPaid ? 'Deep AI Analysis:' : 'Monthly Saving Needed:', 
                                                    style: TextStyle(color: isPaid ? AppColors.primaryColor : AppColors.warning, fontSize: 11, fontWeight: FontWeight.bold),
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
                                          Icon(PhosphorIcons.caretRight(), color: isPaid ? AppColors.primaryColor : AppColors.warning, size: 14),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                          orElse: () => const SizedBox.shrink(),
                        );
                      }
                    ),
                    const SizedBox(height: 16),
                  ]
                  // --- OVERDUE: target date passed, goal not yet complete ---
                  else if (goal.progress < 1.0 && isExpired) ...[
                    Consumer(
                      builder: (context, ref, child) {
                        final user = ref.read(authServiceProvider).currentUser;
                        final userProfileAsync = ref.watch(userProfileStreamProvider(user?.uid ?? ''));

                        return userProfileAsync.maybeWhen(
                          data: (userData) {
                            final tier = userData['tier'] ?? 'free';
                            final isPaid = tier == 'premium' || tier == 'pro';

                            final suggestion = ref.read(suggestionServiceProvider).getOverdueGoalSuggestion(
                              tier: tier,
                              remaining: remaining,
                              goalName: goal.name,
                            );

                            return Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: isPaid
                                    ? () {
                                        final contextStr = 'Goal: ${goal.name}, Target: ${Formatters.compactCurrency(goal.targetAmount, currencyCode: currency ?? 'INR')}, Saved: ${Formatters.compactCurrency(goal.currentSaved, currencyCode: currency ?? 'INR')}, Target Date (passed): $dateStr.';
                                        final question = 'My goal "${goal.name}" passed its target date and isn\'t complete. Give me a new realistic timeline and a catch-up plan.';
                                        context.push('/ai-coach', extra: {'context': contextStr, 'question': question});
                                      }
                                    : () => openPaywall(context),
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AppColors.danger.withOpacity(0.05),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: AppColors.danger.withOpacity(0.15)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(PhosphorIcons.calendarX(PhosphorIconsStyle.fill), color: AppColors.danger, size: 16),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(isPaid ? 'Deep AI Analysis:' : 'Goal Overdue:',
                                              style: TextStyle(color: AppColors.danger, fontSize: 11, fontWeight: FontWeight.bold),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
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
                                          Icon(PhosphorIcons.caretRight(), color: AppColors.danger, size: 14),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                          orElse: () => const SizedBox.shrink(),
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

void _showGoalAnalysis(BuildContext context, WidgetRef ref, Goal goal, double balance, String? currency) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => _GoalAnalysisSheet(goal: goal, balance: balance, currency: currency),
  );
}

class _GoalAnalysisSheet extends ConsumerStatefulWidget {
  final Goal goal;
  final double balance;
  final String? currency;
  const _GoalAnalysisSheet({required this.goal, required this.balance, this.currency});

  @override
  ConsumerState<_GoalAnalysisSheet> createState() => _GoalAnalysisSheetState();
}

class _GoalAnalysisSheetState extends ConsumerState<_GoalAnalysisSheet> {
  String? _analysis;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadAnalysis();
  }

  Future<void> _loadAnalysis() async {
    try {
      final user = ref.read(authServiceProvider).currentUser;
      if (user == null) return;
      final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

      final snapshot = await ref.read(financialSnapshotServiceProvider).build(workspaceId);

      final query = '''Analyze this goal in detail:
- Name: ${widget.goal.name}
- Target: ${widget.goal.targetAmount}
- Saved so far: ${widget.goal.currentSaved}
- Monthly required: ${widget.goal.monthlyRequired}
- Target date: ${DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(widget.goal.targetDate))}
- Current balance: ${widget.balance}

Give me:
1. A **feasibility assessment** — can I realistically reach this goal on time?
2. **Actionable adjustments** — specific monthly saving targets and spending cuts
3. **Timeline projection** — if I save X/month, when will I reach the target?
4. **Risk factors** — what could derail this goal?
5. **Priority ranking** — should this goal take priority over other financial goals?

Base your advice on the financial data provided above.''';

      final result = await ref.read(geminiServiceProvider).getFinancialAdvice(
        user.uid,
        query,
        snapshot,
      );

      if (mounted) {
        setState(() {
          _analysis = result;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.75,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.symmetric(vertical: 12),
            width: 40, height: 4,
            decoration: BoxDecoration(color: AppColors.textMuted.withOpacity(0.3), borderRadius: BorderRadius.circular(2)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Icon(PhosphorIcons.robot(PhosphorIconsStyle.fill), color: AppColors.primaryColor, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Deep AI Analysis: ${widget.goal.name}',
                    style: const TextStyle(color: AppColors.textMain, fontSize: 16, fontWeight: FontWeight.bold),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          const Divider(color: AppColors.border),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: AppColors.primaryColor))
                : _analysis == null
                    ? const Center(child: Text('Unable to generate analysis.'))
                    : Markdown(
                        data: _analysis!,
                        styleSheet: MarkdownStyleSheet(
                          h1: const TextStyle(color: AppColors.textMain, fontSize: 18, fontWeight: FontWeight.bold),
                          h2: const TextStyle(color: AppColors.textMain, fontSize: 16, fontWeight: FontWeight.bold),
                          p: const TextStyle(color: AppColors.textMain, fontSize: 14, height: 1.5),
                          strong: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold),
                          listBullet: const TextStyle(color: AppColors.textMuted),
                          code: const TextStyle(color: AppColors.primaryColor, fontSize: 13),
                        ),
                      ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  style: TextButton.styleFrom(foregroundColor: AppColors.primaryColor),
                  child: const Text('Close'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
