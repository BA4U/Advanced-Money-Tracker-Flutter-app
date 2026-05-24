import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../../transactions/models/transaction.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final reportsProvider = FutureProvider.family<ReportsData, String>((ref, userId) async {
  final firestore = ref.read(firestoreServiceProvider);
  
  // Fetch all transactions to avoid index error on date filter
  final snapshot = await firestore.transactions
      .where('userId', isEqualTo: userId)
      .get();

  final transactions = snapshot.docs
      .map((doc) => Transaction.fromMap(doc.data() as Map<String, dynamic>, doc.id))
      .toList();
  // Sort locally by date descending
  transactions.sort((a, b) => b.date.compareTo(a.date));

  final now = DateTime.now();
  final startOfYear = DateTime(now.year, 1, 1).millisecondsSinceEpoch;
  final currentYearTxns = transactions.where((t) => t.date >= startOfYear).toList();

  double totalIncome = 0, totalExpense = 0;
  for (final tx in currentYearTxns) {
    if (tx.type == 'income') totalIncome += tx.amount;
    else totalExpense += tx.amount;
  }

  // Monthly breakdown
  final monthlyData = <String, double>{};
  final monthlyIncome = <String, double>{};
  for (final tx in currentYearTxns) {
    final date = DateTime.fromMillisecondsSinceEpoch(tx.date);
    final key = '${date.year}-${date.month.toString().padLeft(2, '0')}';
    if (tx.type == 'expense') {
      monthlyData.update(key, (v) => v + tx.amount, ifAbsent: () => tx.amount);
    } else {
      monthlyIncome.update(key, (v) => v + tx.amount, ifAbsent: () => tx.amount);
    }
  }

  // Category breakdown
  final categoryData = <String, double>{};
  for (final tx in currentYearTxns.where((t) => t.type == 'expense')) {
    categoryData.update(tx.category, (v) => v + tx.amount, ifAbsent: () => tx.amount);
  }

  return ReportsData(
    totalIncome: totalIncome,
    totalExpense: totalExpense,
    transactions: transactions,
    monthlyData: monthlyData,
    monthlyIncome: monthlyIncome,
    categoryData: categoryData,
  );
});

class ReportsData {
  final double totalIncome;
  final double totalExpense;
  final List<Transaction> transactions;
  final Map<String, double> monthlyData;
  final Map<String, double> monthlyIncome;
  final Map<String, double> categoryData;

  ReportsData({
    required this.totalIncome,
    required this.totalExpense,
    required this.transactions,
    required this.monthlyData,
    required this.monthlyIncome,
    required this.categoryData,
  });

  double get netSavings => totalIncome - totalExpense;
}

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final reportsAsync = ref.watch(reportsProvider(user.uid));

    return reportsAsync.when(
      loading: () => const LoadingWidget(),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (data) => SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Summary cards
            Row(
              children: [
                _SummaryCard(label: 'Income', amount: data.totalIncome, color: AppColors.income),
                const SizedBox(width: 12),
                _SummaryCard(label: 'Expense', amount: data.totalExpense, color: AppColors.expense),
                const SizedBox(width: 12),
                _SummaryCard(label: 'Net Savings', amount: data.netSavings,
                    color: data.netSavings >= 0 ? AppColors.success : AppColors.danger),
              ],
            ),
            const SizedBox(height: 24),

            const Text('Monthly Breakdown', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            if (data.monthlyData.isEmpty)
              const EmptyState(message: 'No data for this year')
            else
              ...data.monthlyData.entries.map((entry) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(width: 70, child: Text(entry.key, style: const TextStyle(color: AppColors.textMuted))),
                    Expanded(child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: data.monthlyData.values.isNotEmpty
                            ? (entry.value / data.monthlyData.values.reduce((a, b) => a > b ? a : b)).clamp(0, 1)
                            : 0,
                        backgroundColor: AppColors.bgElevated,
                        valueColor: const AlwaysStoppedAnimation(AppColors.expense),
                        minHeight: 20,
                      ),
                    )),
                    const SizedBox(width: 12),
                    SizedBox(width: 80, child: Text(Formatters.compactCurrency(entry.value),
                        textAlign: TextAlign.right, style: const TextStyle(fontSize: 13))),
                  ],
                ),
              )),

            const SizedBox(height: 24),
            const Text('Category Breakdown', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            if (data.categoryData.isEmpty)
              const EmptyState(message: 'No expense data')
            else
              ...data.categoryData.entries.map((entry) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(entry.key, style: const TextStyle(color: AppColors.textMain)),
                    ),
                    const SizedBox(width: 12),
                    Text(Formatters.compactCurrency(entry.value),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              )),

            const SizedBox(height: 24),
            Center(
              child: OutlinedButton.icon(
                onPressed: () {},
                icon: Icon(PhosphorIcons.filePdf()),
                label: const Text('Download PDF Report'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String label;
  final double amount;
  final Color color;

  const _SummaryCard({required this.label, required this.amount, required this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
            const SizedBox(height: 4),
            Text(Formatters.compactCurrency(amount),
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: color)),
          ],
        ),
      ),
    );
  }
}
