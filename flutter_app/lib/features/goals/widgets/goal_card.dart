import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/services/auth_service.dart';
import '../models/goal.dart';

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remaining = (goal.targetAmount - goal.currentSaved).clamp(0.0, goal.targetAmount);
    final dateStr = DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(goal.targetDate));
    final isExpired = goal.targetDate < DateTime.now().millisecondsSinceEpoch;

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
                        Expanded(
                          child: Text(
                            goal.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: compact ? 20 : 22, color: AppColors.textMain, letterSpacing: -0.5),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.primaryColor.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            (goal.category ?? 'GENERAL').toUpperCase(),
                            style: const TextStyle(fontSize: 10, color: AppColors.primaryColor, fontWeight: FontWeight.w900, letterSpacing: 0.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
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
                        const Text('Progress', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textMain)),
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
                        Text('Remaining: ${Formatters.compactCurrency(remaining, currencyCode: currency ?? 'INR')}',
                          style: const TextStyle(fontSize: 13, color: AppColors.textMuted, fontWeight: FontWeight.w700)),
                        if (goal.progress >= 1)
                          const Text('ACHIEVED!', style: TextStyle(color: AppColors.success, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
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
              child: _GoalSmartTip(goal: goal, isExpired: isExpired),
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
          tipText = isPremium 
            ? "Want to achieve this sooner? See your personalized AI strategy."
            : "Want to hit this target faster? Unlock AI Smart Strategies.";
        }

        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              if (isPremium) {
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
