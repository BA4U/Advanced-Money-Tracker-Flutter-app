import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../../transactions/models/transaction.dart';
import '../models/trip.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final tripDetailProvider = FutureProvider.family<TripDetailData, String>((ref, tripId) async {
  final firestore = ref.read(firestoreServiceProvider);
  final tripDoc = await firestore.trips.doc(tripId).get();
  if (!tripDoc.exists) throw Exception('Trip not found');
  final trip = Trip.fromMap(tripDoc.data()! as Map<String, dynamic>, tripDoc.id);

  final txSnapshot = await firestore.transactions
      .where('tripId', isEqualTo: tripId)
      .get();
  final transactions = txSnapshot.docs
      .map((doc) => Transaction.fromMap(doc.data() as Map<String, dynamic>, doc.id))
      .toList();

  double totalSpent = 0;
  for (final tx in transactions.where((t) => t.type == 'expense')) {
    totalSpent += tx.amount;
  }

  return TripDetailData(trip: trip, transactions: transactions, totalSpent: totalSpent);
});

class TripDetailData {
  final Trip trip;
  final List<Transaction> transactions;
  final double totalSpent;

  TripDetailData({required this.trip, required this.transactions, required this.totalSpent});
}

class TripDetailScreen extends ConsumerWidget {
  final String tripId;
  const TripDetailScreen({super.key, required this.tripId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(tripDetailProvider(tripId));

    return detailAsync.when(
      loading: () => const LoadingWidget(),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (data) {
        final isOverBudget = data.totalSpent > data.trip.budget;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    width: 48, height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.primaryColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(PhosphorIcons.airplane(), color: AppColors.primaryColor),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(data.trip.name,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
                        Text('Status: ${data.trip.status}',
                          style: TextStyle(color: data.trip.status == 'active' ? AppColors.success : AppColors.textMuted)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Budget vs spent
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _BudgetInfo(label: 'Budget', amount: data.trip.budget, color: AppColors.info),
                        _BudgetInfo(label: 'Spent', amount: data.totalSpent, color: isOverBudget ? AppColors.danger : AppColors.success),
                        _BudgetInfo(label: 'Left', amount: data.trip.budget - data.totalSpent,
                            color: isOverBudget ? AppColors.danger : AppColors.success),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: data.trip.budget > 0 ? (data.totalSpent / data.trip.budget).clamp(0, 1) : 0,
                        backgroundColor: AppColors.bgElevated,
                        valueColor: AlwaysStoppedAnimation(isOverBudget ? AppColors.danger : AppColors.success),
                        minHeight: 8,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(isOverBudget ? 'Over Budget!' : 'Under Budget',
                      style: TextStyle(
                        color: isOverBudget ? AppColors.danger : AppColors.success,
                        fontWeight: FontWeight.w600,
                      )),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              const Text('Trip Expenses', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              if (data.transactions.isEmpty)
                const EmptyState(message: 'No expenses yet')
              else
                ...data.transactions.map((tx) => Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 36, height: 36,
                        decoration: BoxDecoration(
                          color: (tx.type == 'income' ? AppColors.income : AppColors.expense).withOpacity(0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          tx.type == 'income' ? PhosphorIcons.trendUp() : PhosphorIcons.trendDown(),
                          color: tx.type == 'income' ? AppColors.income : AppColors.expense,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(tx.note.isNotEmpty ? tx.note : tx.category)),
                      Text(Formatters.compactCurrency(tx.amount),
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                )),
            ],
          ),
        );
      },
    );
  }
}

class _BudgetInfo extends StatelessWidget {
  final String label;
  final double amount;
  final Color color;

  const _BudgetInfo({required this.label, required this.amount, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
        const SizedBox(height: 4),
        Text(Formatters.compactCurrency(amount),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: color)),
      ],
    );
  }
}
