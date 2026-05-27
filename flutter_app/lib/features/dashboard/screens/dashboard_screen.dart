import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../transactions/models/transaction.dart';
import '../../goals/models/goal.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart' as firestore_api;
import 'package:go_router/go_router.dart';
import '../../transactions/widgets/transaction_modal.dart';
import '../widgets/smart_ai_input.dart';
import '../widgets/dashboard_pie_chart.dart';
import '../../workspace/providers/workspace_provider.dart';

// Time range state
enum TimeRange { week, month, all }
final timeRangeProvider = StateProvider<TimeRange>((ref) => TimeRange.month);

// Streams for each component
final transactionsStreamProvider = StreamProvider.family<List<Transaction>, String>((ref, workspaceId) {
  return ref.read(firestoreServiceProvider).transactions
      .where('userId', isEqualTo: workspaceId)
      .snapshots()
      .map((snap) => snap.docs
          .map((doc) => Transaction.fromMap(doc.data() as Map<String, dynamic>, doc.id))
          .toList());
});

final goalsStreamProvider = StreamProvider.family<List<Goal>, String>((ref, workspaceId) {
  return ref.read(firestoreServiceProvider).userGoals(workspaceId)
      .snapshots()
      .map((snap) => snap.docs
          .map((doc) => Goal.fromMap(doc.data() as Map<String, dynamic>, doc.id))
          .toList());
});

final userProfileStreamProvider = StreamProvider.family<Map<String, dynamic>, String>((ref, userId) {
  return ref.read(firestoreServiceProvider).userDoc(userId)
      .snapshots()
      .map((doc) => doc.data() ?? {});
});

// Combined Stream for Real-time Dashboard
final dashboardDataStreamProvider = StreamProvider.family<DashboardData, String>((ref, userId) {
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  final range = ref.watch(timeRangeProvider);
  
  final txStream = ref.watch(transactionsStreamProvider(activeWorkspaceId).stream);
  final goalsStream = ref.watch(goalsStreamProvider(activeWorkspaceId).stream);
  final userStream = ref.watch(userProfileStreamProvider(userId).stream);

  return CombineLatestStream.combine3(
    txStream,
    goalsStream,
    userStream,
    (List<Transaction> transactions, List<Goal> goals, Map<String, dynamic> userData) {
      final name = userData['displayName'] as String? ?? 'User';
      final currency = userData['currency'] as String? ?? 'INR';
      
      final now = DateTime.now();
      int startTimestamp = 0;
      
      if (range == TimeRange.week) {
        final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
        startTimestamp = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day).millisecondsSinceEpoch;
      } else if (range == TimeRange.month) {
        startTimestamp = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
      }
      
      double totalIncome = 0;
      double totalExpense = 0;
      double totalBalance = 0;
      Map<String, double> categoryBreakdown = {};

      final sortedTx = [...transactions];
      sortedTx.sort((a, b) => b.date.compareTo(a.date));

      for (final tx in sortedTx) {
        // Total balance is always all-time
        if (tx.type == 'income') {
          totalBalance += tx.amount;
        } else {
          totalBalance -= tx.amount;
        }

        // Filters for range stats
        if (range == TimeRange.all || tx.date >= startTimestamp) {
          if (tx.type == 'income') {
            totalIncome += tx.amount;
          } else {
            totalExpense += tx.amount;
            categoryBreakdown[tx.category] = (categoryBreakdown[tx.category] ?? 0) + tx.amount;
          }
        }
      }

      return DashboardData(
        name: name,
        totalIncome: totalIncome,
        totalExpense: totalExpense,
        transactions: sortedTx,
        goals: goals,
        currency: currency,
        balance: totalBalance,
        categoryBreakdown: categoryBreakdown,
      );
    },
  );
});

class DashboardData {
  final String name;
  final double totalIncome;
  final double totalExpense;
  final List<Transaction> transactions;
  final List<Goal> goals;
  final String currency;
  final double balance;
  final Map<String, double> categoryBreakdown;

  DashboardData({
    required this.name,
    required this.totalIncome,
    required this.totalExpense,
    required this.transactions,
    required this.goals,
    required this.currency,
    required this.balance,
    required this.categoryBreakdown,
  });
}

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authAsync = ref.watch(authStateProvider);
    
    return authAsync.when(
      loading: () => const LoadingWidget(message: 'Authenticating...'),
      error: (e, _) => Center(child: Text('Auth Error: $e')),
      data: (user) {
        if (user == null) return const SizedBox();

        final dataAsync = ref.watch(dashboardDataStreamProvider(user.uid));

        return dataAsync.when(
          skipLoadingOnReload: true,
          loading: () => const LoadingWidget(message: 'Loading dashboard...'),
          error: (e, stack) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(PhosphorIcons.warningCircle(), size: 48, color: AppColors.danger),
                  const SizedBox(height: 16),
                  Text('Error: $e', style: const TextStyle(color: AppColors.danger), textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => ref.invalidate(dashboardDataStreamProvider(user.uid)),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
          data: (data) => _DashboardView(data: data),
        );
      },
    );
  }
}

class _DashboardView extends ConsumerWidget {
  final DashboardData data;
  const _DashboardView({required this.data});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(dashboardDataStreamProvider(ref.read(authServiceProvider).currentUser!.uid));
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header with Brand Blue Greeting
            RichText(
              text: TextSpan(
                style: const TextStyle(fontSize: 24, letterSpacing: -0.5),
                children: [
                  const TextSpan(
                    text: 'Good Afternoon, ',
                    style: TextStyle(fontWeight: FontWeight.w400, color: AppColors.textMuted),
                  ),
                  TextSpan(
                    text: data.name == 'User' ? 'Welcome' : data.name.split(' ').first,
                    style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.primaryColor),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            
            _TotalBalanceCard(balance: data.balance, currency: data.currency, income: data.totalIncome, expense: data.totalExpense),
            const SizedBox(height: 32),

            const _SectionHeader(title: 'Log Income & Expenses', actionLabel: '', onAction: null),
            const SizedBox(height: 12),
            SmartAiInput(currency: data.currency),
            const SizedBox(height: 40),

            const _SectionHeader(title: 'Expense Breakdown', actionLabel: '', onAction: null),
            const SizedBox(height: 12),
            DashboardPieChart(data: data.categoryBreakdown, currency: data.currency, totalIncome: data.totalIncome),
            const SizedBox(height: 40),

            _SectionHeader(title: 'Recent Activity', actionLabel: 'View All', onAction: () => context.push('/transactions')),
            const SizedBox(height: 16),
            
            if (data.transactions.isEmpty)
              _EmptyDashboardState(message: 'No transactions yet', icon: PhosphorIcons.ghost())
            else
              ...data.transactions.take(5).map((tx) => _TransactionItem(tx: tx, currency: data.currency)),
              
            const SizedBox(height: 40),
            
            _SectionHeader(title: 'Savings Goals', actionLabel: 'View All', onAction: () => context.push('/goals')),
            const SizedBox(height: 16),
            
            if (data.goals.isEmpty)
              _EmptyDashboardState(message: 'Set your first goal!', icon: PhosphorIcons.target())
            else
              ...data.goals.take(3).map((goal) => _GoalCard(goal: goal, currency: data.currency)),
            
            const SizedBox(height: 120),
          ],
        ),
      ),
    );
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Morning';
    if (hour < 17) return 'Afternoon';
    return 'Evening';
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String actionLabel;
  final VoidCallback? onAction;
  const _SectionHeader({required this.title, required this.actionLabel, required this.onAction});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textMain)),
        if (onAction != null && actionLabel.isNotEmpty)
          TextButton(
            onPressed: onAction,
            child: Text(actionLabel, style: const TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.bold, fontSize: 13)),
          ),
      ],
    );
  }
}

class _EmptyDashboardState extends StatelessWidget {
  final String message;
  final IconData icon;
  const _EmptyDashboardState({required this.message, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 40, color: AppColors.textMuted.withOpacity(0.2)),
          const SizedBox(height: 12),
          Text(message, style: const TextStyle(color: AppColors.textMuted, fontSize: 13, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _TotalBalanceCard extends ConsumerWidget {
  final double balance;
  final String currency;
  final double income;
  final double expense;

  const _TotalBalanceCard({
    required this.balance,
    required this.currency,
    required this.income,
    required this.expense,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final range = ref.watch(timeRangeProvider);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withOpacity(0.05)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Total Net Balance',
                  style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.5)),
              _TimeRangeDropdown(
                current: range,
                onChanged: (val) => ref.read(timeRangeProvider.notifier).state = val,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(Formatters.compactCurrency(balance, currencyCode: currency),
              style: const TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w900, letterSpacing: -1)),
          const SizedBox(height: 24),
          Row(
            children: [
              _MiniStat(
                label: range == TimeRange.all ? 'Total Income' : '${_rangeLabel(range)} Income', 
                amount: income, currency: currency, icon: PhosphorIcons.trendUp(), color: const Color(0xFF22C55E)
              ),
              const SizedBox(width: 20),
              Container(width: 1, height: 24, color: Colors.white.withOpacity(0.1)),
              const SizedBox(width: 20),
              _MiniStat(
                label: range == TimeRange.all ? 'Total Spent' : '${_rangeLabel(range)} Spent', 
                amount: expense, currency: currency, icon: PhosphorIcons.trendDown(), color: const Color(0xFFEF4444)
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _rangeLabel(TimeRange range) {
    switch (range) {
      case TimeRange.week: return 'Weekly';
      case TimeRange.month: return 'Monthly';
      case TimeRange.all: return 'Total';
    }
  }
}

class _TimeRangeDropdown extends StatelessWidget {
  final TimeRange current;
  final ValueChanged<TimeRange> onChanged;

  const _TimeRangeDropdown({required this.current, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<TimeRange>(
      initialValue: current,
      onSelected: onChanged,
      offset: const Offset(0, 40),
      color: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.border)),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_getLabel(current),
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
            const SizedBox(width: 4),
            Icon(PhosphorIcons.caretDown(), size: 12, color: Colors.white70),
          ],
        ),
      ),
      itemBuilder: (context) => [
        _buildItem(TimeRange.week, 'Weekly'),
        _buildItem(TimeRange.month, 'Monthly'),
        _buildItem(TimeRange.all, 'All Time'),
      ],
    );
  }

  String _getLabel(TimeRange range) {
    if (range == TimeRange.week) return 'Weekly';
    if (range == TimeRange.month) return 'Monthly';
    return 'All Time';
  }

  PopupMenuItem<TimeRange> _buildItem(TimeRange value, String label) {
    final isSelected = current == value;
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Text(label, style: TextStyle(
            color: isSelected ? AppColors.primaryColor : AppColors.textMain,
            fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
            fontSize: 13,
          )),
          if (isSelected) ...[
            const Spacer(),
            Icon(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), size: 16, color: AppColors.primaryColor),
          ],
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final double amount;
  final String currency;
  final IconData icon;
  final Color color;

  const _MiniStat({
    required this.label,
    required this.amount,
    required this.currency,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: color, size: 14),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 0.5)),
            Text(Formatters.compactCurrency(amount, currencyCode: currency),
                style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w800)),
          ],
        ),
      ],
    );
  }
}

class _TransactionItem extends StatelessWidget {
  final Transaction tx;
  final String currency;
  const _TransactionItem({required this.tx, required this.currency});

  @override
  Widget build(BuildContext context) {
    final isIncome = tx.type == 'income';
    final color = isIncome ? AppColors.income : AppColors.expense;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border.withOpacity(0.2)),
      ),
      child: Row(
        children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isIncome ? PhosphorIcons.trendUp() : PhosphorIcons.trendDown(),
              color: color,
              size: 20,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tx.note.isNotEmpty ? tx.note : tx.category,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.textMain)),
                const SizedBox(height: 2),
                Text(tx.category, style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${isIncome ? '+' : '-'}${Formatters.compactCurrency(tx.amount, currencyCode: currency)}',
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                )),
              Text(_formatDate(tx.date), style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }

  String _formatDate(int timestamp) {
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    if (date.day == now.day && date.month == now.month && date.year == now.year) {
      return 'Today';
    }
    return '${date.day}/${date.month}';
  }
}

class _GoalCard extends StatelessWidget {
  final Goal goal;
  final String currency;
  const _GoalCard({required this.goal, required this.currency});

  @override
  Widget build(BuildContext context) {
    final remaining = (goal.targetAmount - goal.currentSaved).clamp(0.0, goal.targetAmount);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border.withOpacity(0.2)),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 10, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  goal.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.textMain),
                ),
              ),
              const SizedBox(width: 8),
              Text('${(goal.progress * 100).toInt()}%',
                style: const TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.w900, fontSize: 14)),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: goal.progress,
              backgroundColor: AppColors.bgElevated,
              valueColor: const AlwaysStoppedAnimation(AppColors.primaryColor),
              minHeight: 6,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Rem: ${Formatters.compactCurrency(remaining, currencyCode: currency)}',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600)),
              Text(Formatters.compactCurrency(goal.targetAmount, currencyCode: currency),
                style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
  }
}
