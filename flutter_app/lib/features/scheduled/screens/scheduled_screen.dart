import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../models/recurring_transaction.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final recurringProvider = FutureProvider.family<List<RecurringTransaction>, String>((ref, userId) async {
  final firestore = ref.read(firestoreServiceProvider);
  final snapshot = await firestore.userRecurring(userId).get();
  return snapshot.docs
      .map((doc) => RecurringTransaction.fromMap(doc.data() as Map<String, dynamic>, doc.id))
      .toList();
});

class ScheduledScreen extends ConsumerWidget {
  const ScheduledScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final recurringAsync = ref.watch(recurringProvider(user.uid));

    return recurringAsync.when(
      loading: () => const LoadingWidget(),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (items) => items.isEmpty
          ? const EmptyState(message: 'No scheduled transactions', actionLabel: 'Add Recurring')
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                final isDue = item.isProcessingDue;
                return Container(
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDue ? AppColors.warning.withOpacity(0.5) : AppColors.border,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40, height: 40,
                            decoration: BoxDecoration(
                              color: (item.type == 'income' ? AppColors.income : AppColors.expense).withOpacity(0.15),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              PhosphorIcons.clockCounterClockwise(),
                              color: item.type == 'income' ? AppColors.income : AppColors.expense,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.description,
                                  style: const TextStyle(fontWeight: FontWeight.bold)),
                                Text(item.frequency.substring(0, 1).toUpperCase() + item.frequency.substring(1),
                                  style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(Formatters.compactCurrency(item.amount),
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: item.type == 'income' ? AppColors.income : AppColors.expense,
                                )),
                              Text(item.category, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(PhosphorIcons.clock(), size: 14, color: AppColors.textMuted),
                          const SizedBox(width: 4),
                          Text('Next: ${Formatters.date(item.nextDueDate)}',
                            style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                          const Spacer(),
                          if (isDue)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppColors.warning.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text('DUE', style: TextStyle(color: AppColors.warning, fontSize: 10, fontWeight: FontWeight.bold)),
                            ),
                          const SizedBox(width: 8),
                          Icon(
                            item.active ? PhosphorIcons.toggleLeft() : PhosphorIcons.toggleRight(),
                            color: item.active ? AppColors.success : AppColors.textMuted,
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
