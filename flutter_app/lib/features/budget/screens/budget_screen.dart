import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart' as firestore_api;
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final budgetProvider = FutureProvider.family<BudgetData, String>((ref, userId) async {
  final firestore = ref.read(firestoreServiceProvider);
  final now = DateTime.now();
  final startOfMonth = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;

  // Parallelize fetches
  final results = await Future.wait([
    firestore.userCategories(userId).get(),
    firestore.transactions.where('userId', isEqualTo: userId).where('date', isGreaterThanOrEqualTo: startOfMonth).get(),
    firestore.userDoc(userId).get(),
  ]);

  final catSnapshot = results[0] as firestore_api.QuerySnapshot;
  final txSnapshot = results[1] as firestore_api.QuerySnapshot;
  final userDoc = results[2] as firestore_api.DocumentSnapshot;

  final categories = catSnapshot.docs.map((doc) {
    final data = doc.data() as Map<String, dynamic>;
    return {
      'id': doc.id,
      'name': data['name'] as String? ?? '',
      'budgetLimit': (data['budgetLimit'] as num?)?.toDouble() ?? 0,
      'color': data['color'] as String? ?? '#3B82F6',
    };
  }).toList();

  final transactions = txSnapshot.docs.map((doc) => doc.data() as Map<String, dynamic>).toList();

  final spentByCategory = <String, double>{};
  double totalSpentMonth = 0;
  double totalIncomeMonth = 0;

  for (final tx in transactions) {
    final amount = (tx['amount'] as num?)?.toDouble() ?? 0;
    if (tx['type'] == 'expense') {
      final cat = tx['category'] as String? ?? 'General';
      spentByCategory.update(cat, (v) => v + amount, ifAbsent: () => amount);
      totalSpentMonth += amount;
    } else {
      totalIncomeMonth += amount;
    }
  }

  final userData = (userDoc.exists ? userDoc.data() : {}) as Map<String, dynamic>? ?? {};
  final monthlySavingsGoal = (userData['monthlySavingsGoal'] as num?)?.toDouble() ?? 0;
  final monthlyEarningGoal = (userData['monthlyEarningGoal'] as num?)?.toDouble() ?? 0;

  return BudgetData(
    categories: categories,
    spentByCategory: spentByCategory,
    monthlySavingsGoal: monthlySavingsGoal,
    monthlyEarningGoal: monthlyEarningGoal,
    totalSpentMonth: totalSpentMonth,
    totalIncomeMonth: totalIncomeMonth,
    currency: userData['currency'] as String? ?? 'USD',
  );
});

class BudgetData {
  final List<Map<String, dynamic>> categories;
  final Map<String, double> spentByCategory;
  final double monthlySavingsGoal;
  final double monthlyEarningGoal;
  final double totalSpentMonth;
  final double totalIncomeMonth;
  final String currency;

  BudgetData({
    required this.categories,
    required this.spentByCategory,
    required this.monthlySavingsGoal,
    required this.monthlyEarningGoal,
    required this.totalSpentMonth,
    required this.totalIncomeMonth,
    required this.currency,
  });
}

class BudgetScreen extends ConsumerWidget {
  const BudgetScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final budgetAsync = ref.watch(budgetProvider(user.uid));

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: budgetAsync.when(
        loading: () => const LoadingWidget(message: 'Analyzing your budget...'),
        error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: AppColors.danger))),
        data: (data) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Monthly Goals Section
              const Text('Financial Goals', 
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textMain)),
              const SizedBox(height: 16),
              _GoalCard(
                label: 'Monthly Earning', 
                current: data.totalIncomeMonth, 
                target: data.monthlyEarningGoal, 
                currency: data.currency,
                icon: PhosphorIcons.trendUp(),
                color: AppColors.income,
              ),
              const SizedBox(height: 12),
              _GoalCard(
                label: 'Monthly Savings', 
                current: data.totalIncomeMonth - data.totalSpentMonth, 
                target: data.monthlySavingsGoal, 
                currency: data.currency,
                icon: PhosphorIcons.piggyBank(),
                color: AppColors.primaryColor,
              ),
              
              const SizedBox(height: 32),
              
              // Category Budgets
              const Text('Category Budgets', 
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textMain)),
              const SizedBox(height: 16),
              if (data.categories.isEmpty)
                const EmptyState(message: 'No budget categories set up')
              else
                ...data.categories.map((cat) => _CategoryBudgetCard(
                  name: cat['name'], 
                  limit: cat['budgetLimit'], 
                  spent: data.spentByCategory[cat['name']] ?? 0,
                  currency: data.currency,
                )),
            ],
          ),
        ),
      ),
    );
  }
}

class _GoalCard extends StatelessWidget {
  final String label;
  final double current;
  final double target;
  final String currency;
  final IconData icon;
  final Color color;

  const _GoalCard({
    required this.label, required this.current, required this.target, 
    required this.currency, required this.icon, required this.color
  });

  @override
  Widget build(BuildContext context) {
    final safeCurrent = current < 0 ? 0.0 : current;
    final percent = target > 0 ? (safeCurrent / target).clamp(0, 1) : 0.0;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 12),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textMain, fontSize: 15)),
              const Spacer(),
              Text('${(percent * 100).toInt()}%', 
                  style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 14)),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: percent.toDouble(),
              backgroundColor: AppColors.bgElevated,
              valueColor: AlwaysStoppedAnimation(color),
              minHeight: 8,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(Formatters.compactCurrency(current, currencyCode: currency), 
                  style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w700)),
              Text('Goal: ${Formatters.compactCurrency(target, currencyCode: currency)}', 
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w500)),
            ],
          ),
        ],
      ),
    );
  }
}

class _CategoryBudgetCard extends StatelessWidget {
  final String name;
  final double limit;
  final double spent;
  final String currency;

  const _CategoryBudgetCard({required this.name, required this.limit, required this.spent, required this.currency});

  @override
  Widget build(BuildContext context) {
    final percent = limit > 0 ? (spent / limit).clamp(0.0, 1.0) : 0.0;
    final isOver = spent > limit;
    final statusColor = isOver ? AppColors.danger : percent > 0.8 ? AppColors.warning : AppColors.success;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border.withOpacity(0.2)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.textMain)),
              const Spacer(),
              Text(isOver ? 'Over Budget' : '${(percent * 100).toInt()}% used',
                  style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: percent.toDouble(),
              backgroundColor: AppColors.bgElevated,
              valueColor: AlwaysStoppedAnimation(statusColor),
              minHeight: 6,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(Formatters.compactCurrency(spent, currencyCode: currency),
                  style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w600, fontSize: 13)),
              Text('Limit: ${Formatters.compactCurrency(limit, currencyCode: currency)}',
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w500)),
            ],
          ),
        ],
      ),
    );
  }
}
