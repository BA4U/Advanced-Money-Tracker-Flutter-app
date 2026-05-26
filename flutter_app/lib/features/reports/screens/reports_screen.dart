import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../../transactions/models/transaction.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';

final reportsProvider = FutureProvider.family<ReportsData, String>((ref, userId) async {
  final firestore = ref.read(firestoreServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  
  // Fetch all transactions to avoid index error on date filter
  final snapshot = await firestore.transactions
      .where('userId', isEqualTo: activeWorkspaceId)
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

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  int _viewIndex = 0; // 0: Overview, 1: Calendar
  DateTime _calendarDate = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final reportsAsync = ref.watch(reportsProvider(user.uid));
    final perms = ref.watch(workspacePermissionsProvider);

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      appBar: AppBar(
        title: const Text('Financial Reports', style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          reportsAsync.when(
            data: (data) => RbacHelper.canExportData(perms)
                ? IconButton(
                    icon: Icon(PhosphorIcons.downloadSimple(), color: AppColors.primaryColor),
                    onPressed: () {
                      ref.read(pdfServiceProvider).generateTransactionsReport(
                        data.transactions, 
                        'Financial Report - ${DateFormat('MMMM yyyy').format(_calendarDate)}'
                      );
                    },
                  )
                : const SizedBox.shrink(),
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          _buildViewToggle(),
          Expanded(
            child: reportsAsync.when(
              loading: () => const LoadingWidget(),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (data) => _viewIndex == 0 
                  ? _ReportsOverview(data: data) 
                  : _CalendarReport(data: data, initialDate: _calendarDate, onDateChanged: (d) => setState(() => _calendarDate = d)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildViewToggle() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withOpacity(0.5)),
      ),
      child: Row(
        children: [
          _ToggleBtn(
            label: 'Overview', 
            isSelected: _viewIndex == 0, 
            onTap: () => setState(() => _viewIndex = 0),
            icon: PhosphorIcons.chartPie(),
          ),
          _ToggleBtn(
            label: 'Calendar', 
            isSelected: _viewIndex == 1, 
            onTap: () => setState(() => _viewIndex = 1),
            icon: PhosphorIcons.calendar(),
          ),
        ],
      ),
    );
  }
}

class _ToggleBtn extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final IconData icon;

  const _ToggleBtn({required this.label, required this.isSelected, required this.onTap, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primaryColor : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: isSelected ? Colors.white : AppColors.textMuted),
              const SizedBox(width: 8),
              Text(label, style: TextStyle(
                color: isSelected ? Colors.white : AppColors.textMuted,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              )),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportsOverview extends StatelessWidget {
  final ReportsData data;
  const _ReportsOverview({required this.data});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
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
          const SizedBox(height: 32),

          const Text('Monthly Breakdown', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
          const SizedBox(height: 16),
          if (data.monthlyData.isEmpty)
            const EmptyState(message: 'No data for this year')
          else
            ...data.monthlyData.entries.map((entry) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(width: 80, child: Text(entry.key, style: const TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w600))),
                  Expanded(child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: data.monthlyData.values.isNotEmpty
                          ? (entry.value / data.monthlyData.values.reduce((a, b) => a > b ? a : b)).clamp(0, 1)
                          : 0,
                      backgroundColor: AppColors.bgElevated,
                      valueColor: const AlwaysStoppedAnimation(AppColors.expense),
                      minHeight: 24,
                    ),
                  )),
                  const SizedBox(width: 12),
                  SizedBox(width: 90, child: Text(Formatters.compactCurrency(entry.value),
                      textAlign: TextAlign.right, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textMain))),
                ],
              ),
            )),

          const SizedBox(height: 40),
          const Text('Category Breakdown', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
          const SizedBox(height: 16),
          if (data.categoryData.isEmpty)
            const EmptyState(message: 'No expense data')
          else
            ...data.categoryData.entries.map((entry) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border.withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8, height: 24,
                    decoration: BoxDecoration(
                      color: AppColors.primaryColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(entry.key, style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w600, fontSize: 15)),
                  ),
                  Text(Formatters.compactCurrency(entry.value),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.textMain)),
                ],
              ),
            )),

          const SizedBox(height: 40),
        ],
      ),
    );
  }
}

class _CalendarReport extends StatelessWidget {
  final ReportsData data;
  final DateTime initialDate;
  final ValueChanged<DateTime> onDateChanged;

  const _CalendarReport({required this.data, required this.initialDate, required this.onDateChanged});

  @override
  Widget build(BuildContext context) {
    final firstDay = DateTime(initialDate.year, initialDate.month, 1);
    final lastDay = DateTime(initialDate.year, initialDate.month + 1, 0);
    final prevMonthLastDay = DateTime(initialDate.year, initialDate.month, 0);
    
    final daysInMonth = lastDay.day;
    final startingWeekday = firstDay.weekday % 7; // 0=Sunday
    
    final List<DateTime> calendarDays = [];
    
    // Fill previous month padding
    for (int i = startingWeekday - 1; i >= 0; i--) {
      calendarDays.add(DateTime(prevMonthLastDay.year, prevMonthLastDay.month, prevMonthLastDay.day - i));
    }
    
    // Fill current month
    for (int i = 1; i <= daysInMonth; i++) {
      calendarDays.add(DateTime(initialDate.year, initialDate.month, i));
    }
    
    // Fill next month padding
    final remaining = 42 - calendarDays.length;
    for (int i = 1; i <= remaining; i++) {
      calendarDays.add(DateTime(initialDate.year, initialDate.month + 1, i));
    }

    return Column(
      children: [
        _buildCalendarHeader(),
        _buildWeekdayHeader(),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              childAspectRatio: 0.7,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
            ),
            itemCount: 42,
            itemBuilder: (context, index) {
              final day = calendarDays[index];
              final isCurrentMonth = day.month == initialDate.month;
              final dayTxns = data.transactions.where((t) {
                final d = DateTime.fromMillisecondsSinceEpoch(t.date);
                return d.year == day.year && d.month == day.month && d.day == day.day;
              }).toList();

              double dayIncome = 0;
              double dayExpense = 0;
              for (final tx in dayTxns) {
                if (tx.type == 'income') dayIncome += tx.amount;
                else dayExpense += tx.amount;
              }

              return InkWell(
                onTap: dayTxns.isEmpty ? null : () => _showDayBreakdown(context, day, dayTxns),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  decoration: BoxDecoration(
                    color: isCurrentMonth ? AppColors.surface : AppColors.bgDeep.withOpacity(0.5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border.withOpacity(0.2)),
                  ),
                  child: Column(
                    children: [
                      const SizedBox(height: 4),
                      Text('${day.day}', 
                        style: TextStyle(
                          fontSize: 12, 
                          fontWeight: FontWeight.bold,
                          color: isCurrentMonth ? AppColors.textMain : AppColors.textMuted,
                        )),
                      const Spacer(),
                      if (dayIncome > 0)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          decoration: BoxDecoration(color: AppColors.income.withOpacity(0.1), borderRadius: BorderRadius.circular(2)),
                          child: Text('+${Formatters.compactCurrency(dayIncome)}', 
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 8, color: AppColors.income, fontWeight: FontWeight.bold)),
                        ),
                      if (dayExpense > 0)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          decoration: BoxDecoration(color: AppColors.expense.withOpacity(0.1), borderRadius: BorderRadius.circular(2)),
                          child: Text('-${Formatters.compactCurrency(dayExpense)}', 
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 8, color: AppColors.expense, fontWeight: FontWeight.bold)),
                        ),
                      const SizedBox(height: 2),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCalendarHeader() {
    final monthName = DateFormat('MMMM yyyy').format(initialDate);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: Icon(PhosphorIcons.caretLeft(), color: AppColors.textMain),
            onPressed: () => onDateChanged(DateTime(initialDate.year, initialDate.month - 1)),
          ),
          Text(monthName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textMain)),
          IconButton(
            icon: Icon(PhosphorIcons.caretRight(), color: AppColors.textMain),
            onPressed: () => onDateChanged(DateTime(initialDate.year, initialDate.month + 1)),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekdayHeader() {
    final days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    return Row(
      children: days.map((d) => Expanded(
        child: Center(
          child: Text(d, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
        ),
      )).toList(),
    );
  }

  void _showDayBreakdown(BuildContext context, DateTime day, List<Transaction> txns) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(DateFormat('EEEE, MMM dd, yyyy').format(day),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
            const SizedBox(height: 16),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: txns.length,
                itemBuilder: (context, index) {
                  final tx = txns[index];
                  final isIncome = tx.type == 'income';
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: (isIncome ? AppColors.income : AppColors.expense).withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isIncome ? PhosphorIcons.trendUp() : PhosphorIcons.trendDown(),
                        color: isIncome ? AppColors.income : AppColors.expense,
                        size: 18,
                      ),
                    ),
                    title: Text(tx.note.isNotEmpty ? tx.note : tx.category,
                        style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textMain)),
                    subtitle: Text(tx.category, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                    trailing: Text(
                      '${isIncome ? '+' : '-'}${Formatters.compactCurrency(tx.amount)}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: isIncome ? AppColors.income : AppColors.expense,
                      ),
                    ),
                  );
                },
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
