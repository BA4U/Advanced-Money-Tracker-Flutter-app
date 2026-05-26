import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../models/transaction.dart';
import '../widgets/transaction_modal.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';

final transactionsProvider = StreamProvider.family<List<Transaction>, String>((ref, userId) {
  final firestore = ref.read(firestoreServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  
  return firestore.transactions
      .where('userId', isEqualTo: activeWorkspaceId)
      .snapshots()
      .map((snapshot) {
    final txs = snapshot.docs
        .map((doc) => Transaction.fromMap(doc.data() as Map<String, dynamic>, doc.id))
        .toList();
    txs.sort((a, b) => b.date.compareTo(a.date));
    return txs;
  });
});

final userCurrencyProvider = FutureProvider.family<String, String>((ref, userId) async {
  final firestore = ref.read(firestoreServiceProvider);
  final doc = await firestore.userDoc(userId).get();
  if (doc.exists) {
    return doc.data()?['currency'] as String? ?? 'INR';
  }
  return 'INR';
});

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  String _filter = 'all';
  DateTimeRange? _dateRange;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final txAsync = ref.watch(transactionsProvider(user.uid));
    final currencyAsync = ref.watch(userCurrencyProvider(user.uid));
    final perms = ref.watch(workspacePermissionsProvider);

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      appBar: AppBar(
        title: const Text('Transactions', style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          txAsync.when(
            data: (transactions) => RbacHelper.canExportData(perms)
                ? IconButton(
                    icon: Icon(PhosphorIcons.filePdf(), color: AppColors.primaryColor),
                    tooltip: 'Export PDF',
                    onPressed: () {
                      final title = 'Transactions Report - ${DateTime.now().year}';
                      ref.read(pdfServiceProvider).generateTransactionsReport(transactions, title);
                    },
                  )
                : const SizedBox.shrink(),
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: txAsync.when(
        loading: () => const LoadingWidget(message: 'Loading your history...'),
        error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: AppColors.danger))),
        data: (transactions) {
          var filtered = transactions;
          if (_filter == 'income') {
            filtered = transactions.where((t) => t.type == 'income').toList();
          } else if (_filter == 'expense') {
            filtered = transactions.where((t) => t.type == 'expense').toList();
          }

          if (_dateRange != null) {
            filtered = filtered.where((t) {
              final date = DateTime.fromMillisecondsSinceEpoch(t.date);
              return date.isAfter(_dateRange!.start.subtract(const Duration(days: 1))) &&
                     date.isBefore(_dateRange!.end.add(const Duration(days: 1)));
            }).toList();
          }

          final currency = currencyAsync.value ?? 'INR';

          return Column(
            children: [
              _buildFilterBar(),
              Expanded(
                child: filtered.isEmpty
                    ? const EmptyState(message: 'No transactions found')
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          return _TransactionCard(
                            tx: filtered[index], 
                            currency: currency,
                            onTap: RbacHelper.canEditTransactions(perms) ? () => _showEditTransaction(context, filtered[index]) : null,
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: RbacHelper.canCreateTransactions(perms)
          ? FloatingActionButton(
              onPressed: () => _showAddTransaction(context),
              backgroundColor: AppColors.primaryColor,
              child: Icon(PhosphorIcons.plus(), color: Colors.white),
            )
          : null,
    );
  }

  void _showAddTransaction(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => TransactionModal(),
    );
  }

  void _showEditTransaction(BuildContext context, Transaction tx) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => TransactionModal(transaction: tx),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          Row(
            children: [
              _FilterChip(
                label: 'All', 
                selected: _filter == 'all', 
                onTap: () => setState(() => _filter = 'all'),
                icon: PhosphorIcons.rows(),
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: 'Income', 
                selected: _filter == 'income', 
                onTap: () => setState(() => _filter = 'income'),
                icon: PhosphorIcons.trendUp(),
                activeColor: AppColors.income,
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: 'Spent', 
                selected: _filter == 'expense', 
                onTap: () => setState(() => _filter = 'expense'),
                icon: PhosphorIcons.trendDown(),
                activeColor: AppColors.expense,
              ),
            ],
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: () async {
              final range = await showDateRangePicker(
                context: context,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
                initialDateRange: _dateRange,
              );
              if (range != null) setState(() => _dateRange = range);
            },
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border.withOpacity(0.2)),
              ),
              child: Row(
                children: [
                  Icon(PhosphorIcons.calendar(), size: 18, color: AppColors.primaryColor),
                  const SizedBox(width: 8),
                  Text(
                    _dateRange == null 
                        ? 'Select Date Range' 
                        : '${Formatters.dateShort(_dateRange!.start.millisecondsSinceEpoch)} - ${Formatters.dateShort(_dateRange!.end.millisecondsSinceEpoch)}',
                    style: const TextStyle(color: AppColors.textMain, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  if (_dateRange != null)
                    GestureDetector(
                      onTap: () => setState(() => _dateRange = null),
                      child: Icon(PhosphorIcons.xCircle(), size: 18, color: AppColors.textMuted),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData icon;
  final Color? activeColor;

  const _FilterChip({
    required this.label, 
    required this.selected, 
    required this.onTap, 
    required this.icon,
    this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = activeColor ?? AppColors.primaryColor;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? color.withOpacity(0.1) : AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? color.withOpacity(0.5) : AppColors.border.withOpacity(0.3),
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: selected ? color : AppColors.textMuted),
              const SizedBox(width: 6),
              Text(label,
                style: TextStyle(
                  color: selected ? AppColors.textMain : AppColors.textMuted,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 13,
                )),
            ],
          ),
        ),
      ),
    );
  }
}

class _TransactionCard extends StatelessWidget {
  final Transaction tx;
  final String currency;
  final VoidCallback? onTap;
  const _TransactionCard({required this.tx, required this.currency, this.onTap});

  @override
  Widget build(BuildContext context) {
    final isIncome = tx.type == 'income';
    final color = isIncome ? AppColors.income : AppColors.expense;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border.withOpacity(0.2)),
            ),
            child: Row(
              children: [
                Container(
                  width: 48, height: 48,
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    isIncome ? PhosphorIcons.trendUp() : PhosphorIcons.trendDown(),
                    color: color,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tx.note.isNotEmpty ? tx.note : tx.category,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: AppColors.textMain),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.bgElevated,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(tx.category,
                                style: const TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w600)),
                          ),
                          Text(Formatters.dateShort(tx.date),
                              style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                          if (tx.createdByName != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.primaryColor.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'by ${tx.createdByName!.split(' ').first}',
                                style: const TextStyle(
                                    color: AppColors.primaryColor,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text('${isIncome ? '+' : '-'}${Formatters.compactCurrency(tx.amount, currencyCode: currency)}',
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                  )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
