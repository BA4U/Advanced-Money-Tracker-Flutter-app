import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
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
    final isWeb = MediaQuery.of(context).size.width > 900;

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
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

          // Grouping transactions by date
          final Map<String, List<Transaction>> groupedTransactions = {};
          final sortedDates = <String>[];

          for (var tx in filtered) {
            final date = DateTime.fromMillisecondsSinceEpoch(tx.date);
            final dateKey = DateTime(date.year, date.month, date.day).toIso8601String();
            if (!groupedTransactions.containsKey(dateKey)) {
              groupedTransactions[dateKey] = [];
              sortedDates.add(dateKey);
            }
            groupedTransactions[dateKey]!.add(tx);
          }

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('History', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: AppColors.textMain)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (RbacHelper.canExportData(perms))
                            _ActionBtn(
                              icon: PhosphorIcons.fileCsv(), 
                              onTap: () {
                                ref.read(pdfServiceProvider).exportToCsv(transactions);
                              },
                              label: 'Export CSV',
                            ),
                          if (RbacHelper.canCreateTransactions(perms))
                            _ActionBtn(
                              icon: PhosphorIcons.scan(), 
                              onTap: () => context.push('/scan'),
                              label: 'Scan',
                            ),
                          if (RbacHelper.canCreateTransactions(perms))
                            ElevatedButton.icon(
                              onPressed: () => _showAddTransaction(context),
                              icon: Icon(PhosphorIcons.plus(), size: 18),
                              label: const Text('Add Entry'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryColor,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _buildFilterBar(isWeb),
                const SizedBox(height: 24),
                Expanded(
                  child: filtered.isEmpty
                      ? const EmptyState(message: 'No transactions found')
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 100),
                          itemCount: sortedDates.length,
                          itemBuilder: (context, dateIndex) {
                            final dateKey = sortedDates[dateIndex];
                            final dayTransactions = groupedTransactions[dateKey]!;
                            
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _DateHeader(
                                  dateKey: dateKey, 
                                  count: dayTransactions.length,
                                ),
                                const SizedBox(height: 12),
                                ...dayTransactions.map((tx) => _TransactionCard(
                                  tx: tx, 
                                  currency: currency,
                                  isWeb: isWeb,
                                  onTap: RbacHelper.canEditTransactions(perms) ? () => _showEditTransaction(context, tx) : null,
                                )),
                                const SizedBox(height: 24),
                              ],
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showAddTransaction(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const TransactionModal(),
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

  Widget _buildFilterBar(bool isWeb) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
      ),
      child: isWeb 
        ? Row(
            children: [
              _FilterChip(
                label: 'All Activity', 
                selected: _filter == 'all', 
                onTap: () => setState(() => _filter = 'all'),
                icon: PhosphorIcons.rows(),
              ),
              const SizedBox(width: 12),
              _FilterChip(
                label: 'Income Only', 
                selected: _filter == 'income', 
                onTap: () => setState(() => _filter = 'income'),
                icon: PhosphorIcons.trendUp(),
                activeColor: AppColors.income,
              ),
              const SizedBox(width: 12),
              _FilterChip(
                label: 'Expenses Only', 
                selected: _filter == 'expense', 
                onTap: () => setState(() => _filter = 'expense'),
                icon: PhosphorIcons.trendDown(),
                activeColor: AppColors.expense,
              ),
              const Spacer(),
              _DateRangeSelector(
                dateRange: _dateRange, 
                onTap: _pickDateRange,
                onClear: () => setState(() => _dateRange = null),
              ),
            ],
          )
        : Column(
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
              _DateRangeSelector(
                dateRange: _dateRange, 
                onTap: _pickDateRange,
                onClear: () => setState(() => _dateRange = null),
              ),
            ],
          ),
    );
  }

  Future<void> _pickDateRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: _dateRange,
    );
    if (range != null) setState(() => _dateRange = range);
  }
}

class _DateHeader extends StatelessWidget {
  final String dateKey;
  final int count;
  const _DateHeader({required this.dateKey, required this.count});

  String _getRelativeDate(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final d = DateTime(date.year, date.month, date.day);

    if (d == today) return 'Today';
    if (d == yesterday) return 'Yesterday';
    return DateFormat('EEEE, MMM dd').format(date);
  }

  @override
  Widget build(BuildContext context) {
    final date = DateTime.parse(dateKey);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface.withOpacity(0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withOpacity(0.1)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            _getRelativeDate(date),
            style: const TextStyle(
              color: AppColors.textMain,
              fontWeight: FontWeight.w900,
              fontSize: 14,
              letterSpacing: -0.2,
            ),
          ),
          Text(
            '$count ${count == 1 ? 'Transaction' : 'Transactions'}',
            style: TextStyle(
              color: AppColors.textMuted.withOpacity(0.8),
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _ActionBtn({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border.withOpacity(0.5)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.primaryColor),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(color: AppColors.textMain, fontSize: 13, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}

class _DateRangeSelector extends StatelessWidget {
  final DateTimeRange? dateRange;
  final VoidCallback onTap;
  final VoidCallback onClear;
  const _DateRangeSelector({required this.dateRange, required this.onTap, required this.onClear});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.bgDeep,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PhosphorIcons.calendar(), size: 18, color: AppColors.primaryColor),
            const SizedBox(width: 12),
            Text(
              dateRange == null 
                  ? 'Select Date Range' 
                  : '${Formatters.dateShort(dateRange!.start.millisecondsSinceEpoch)} - ${Formatters.dateShort(dateRange!.end.millisecondsSinceEpoch)}',
              style: const TextStyle(color: AppColors.textMain, fontSize: 13, fontWeight: FontWeight.w700),
            ),
            if (dateRange != null) ...[
              const SizedBox(width: 12),
              GestureDetector(
                onTap: onClear,
                child: Icon(PhosphorIcons.xCircle(PhosphorIconsStyle.fill), size: 18, color: AppColors.textMuted),
              ),
            ],
          ],
        ),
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: selected ? Colors.white : AppColors.textMuted),
            const SizedBox(width: 8),
            Text(label,
              style: TextStyle(
                color: selected ? Colors.white : AppColors.textMuted,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                fontSize: 13,
              )),
          ],
        ),
      ),
    );
  }
}

class _TransactionCard extends StatelessWidget {
  final Transaction tx;
  final String currency;
  final bool isWeb;
  final VoidCallback? onTap;
  const _TransactionCard({required this.tx, required this.currency, required this.isWeb, this.onTap});

  IconData _getIcon(String? iconName, bool isIncome) {
    switch (iconName) {
      case 'money': return PhosphorIcons.money();
      case 'briefcase': return PhosphorIcons.briefcase();
      case 'bag': return PhosphorIcons.bag();
      case 'gameController': return PhosphorIcons.gameController();
      case 'piggyBank': return PhosphorIcons.piggyBank();
      case 'chartLineUp': return PhosphorIcons.chartLineUp();
      case 'pizza': return PhosphorIcons.pizza();
      case 'car': return PhosphorIcons.car();
      case 'house': return PhosphorIcons.house();
      case 'lightning': return PhosphorIcons.lightning();
      case 'heart': return PhosphorIcons.heart();
      case 'tag': return PhosphorIcons.tag();
      default: return isIncome ? PhosphorIcons.trendUp() : PhosphorIcons.trendDown();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isIncome = tx.type == 'income';
    final color = isIncome ? AppColors.income : AppColors.expense;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Container(
            padding: EdgeInsets.all(isWeb ? 24 : 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border.withOpacity(0.2)),
            ),
            child: Row(
              children: [
                Container(
                  width: 54, height: 54,
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    _getIcon(tx.icon, isIncome),
                    color: color,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tx.note.isNotEmpty ? tx.note : tx.category,
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: isWeb ? 18 : 16, color: AppColors.textMain),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.bgDeep,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(tx.category,
                                style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w700)),
                          ),
                          Text(Formatters.dateShort(tx.date),
                              style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w500)),
                          if (tx.createdByName != null && isWeb)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.primaryColor.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'By ${tx.createdByName}',
                                style: const TextStyle(color: AppColors.primaryColor, fontSize: 10, fontWeight: FontWeight.w800),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 20),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('${isIncome ? '+' : '-'}${Formatters.compactCurrency(tx.amount, currencyCode: currency)}',
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w900,
                        fontSize: isWeb ? 22 : 18,
                      )),
                    if (isWeb)
                      Text(tx.type.toUpperCase(), style: TextStyle(color: color.withOpacity(0.5), fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
