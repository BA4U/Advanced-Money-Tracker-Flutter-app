import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

final dashboardDataProvider = FutureProvider.family<DashboardData, String>((ref, userId) async {
  final firestore = ref.read(firestoreServiceProvider);
  
  try {
    final results = await Future.wait([
      firestore.transactions.where('userId', isEqualTo: userId).get(),
      firestore.userGoals(userId).get(),
      firestore.userDoc(userId).get(),
    ]).timeout(const Duration(seconds: 15));

    final txSnapshot = results[0] as firestore_api.QuerySnapshot;
    final goalsSnapshot = results[1] as firestore_api.QuerySnapshot;
    final userDoc = results[2] as firestore_api.DocumentSnapshot;

    final transactions = txSnapshot.docs
        .map((doc) => Transaction.fromMap(doc.data() as Map<String, dynamic>, doc.id))
        .toList();
    transactions.sort((a, b) => b.date.compareTo(a.date));

    final goals = goalsSnapshot.docs
        .map((doc) => Goal.fromMap(doc.data() as Map<String, dynamic>, doc.id))
        .toList();

    Map<String, dynamic> userData = {};
    if (userDoc.exists) {
      userData = userDoc.data() as Map<String, dynamic>;
    } else {
      final authUser = ref.read(authServiceProvider).currentUser;
      if (authUser != null) {
        await firestore.createUserProfile(
          uid: authUser.uid,
          email: authUser.email ?? '',
          displayName: authUser.displayName,
        );
      }
    }
    
    final name = userData['displayName'] as String? ?? 'User';
    final currency = userData['currency'] as String? ?? 'INR';
    
    final now = DateTime.now();
    final startOfMonth = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
    
    double totalIncome = 0;
    double totalExpense = 0;
    double totalBalance = 0;

    for (final tx in transactions) {
      if (tx.type == 'income') {
        totalBalance += tx.amount;
        if (tx.date >= startOfMonth) totalIncome += tx.amount;
      } else {
        totalBalance -= tx.amount;
        if (tx.date >= startOfMonth) totalExpense += tx.amount;
      }
    }

    return DashboardData(
      name: name,
      totalIncome: totalIncome,
      totalExpense: totalExpense,
      transactions: transactions,
      goals: goals,
      currency: currency,
      balance: totalBalance,
    );
  } catch (e) {
    return DashboardData(
      name: 'User',
      totalIncome: 0,
      totalExpense: 0,
      transactions: [],
      goals: [],
      currency: 'INR',
      balance: 0,
    );
  }
});

class DashboardData {
  final String name;
  final double totalIncome;
  final double totalExpense;
  final List<Transaction> transactions;
  final List<Goal> goals;
  final String currency;
  final double balance;

  DashboardData({
    required this.name,
    required this.totalIncome,
    required this.totalExpense,
    required this.transactions,
    required this.goals,
    required this.currency,
    required this.balance,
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

        final dataAsync = ref.watch(dashboardDataProvider(user.uid));

        return dataAsync.when(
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
                    onPressed: () => ref.refresh(dashboardDataProvider(user.uid)),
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

class _DashboardView extends StatelessWidget {
  final DashboardData data;
  const _DashboardView({required this.data});

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;

    return RefreshIndicator(
      onRefresh: () async {
        // Trigger a refresh logic
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Good ${_getGreeting()},',
                        style: const TextStyle(fontSize: 14, color: AppColors.textMuted, fontWeight: FontWeight.w500)),
                    Text(data.name.split(' ').first,
                        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: AppColors.textMain, letterSpacing: -0.5)),
                  ],
                ),
                _ActionButtons(),
              ],
            ),
            const SizedBox(height: 32),
            
            _TotalBalanceCard(balance: data.balance, currency: data.currency),
            const SizedBox(height: 28),

            Row(
              children: [
                Expanded(child: _StatCard(
                  label: 'Income',
                  amount: data.totalIncome,
                  currency: data.currency,
                  color: AppColors.income,
                  icon: PhosphorIcons.trendUp(),
                )),
                const SizedBox(width: 16),
                Expanded(child: _StatCard(
                  label: 'Spent',
                  amount: data.totalExpense,
                  currency: data.currency,
                  color: AppColors.expense,
                  icon: PhosphorIcons.trendDown(),
                )),
              ],
            ),
            const SizedBox(height: 40),

            _SectionHeader(title: 'Recent Activity', actionLabel: 'View All', onAction: () => context.push('/transactions')),
            const SizedBox(height: 16),
            
            if (data.transactions.isEmpty)
              _EmptyDashboardState(message: 'No transactions yet', icon: PhosphorIcons.ghost())
            else
              ...data.transactions.take(5).map((tx) => _TransactionItem(tx: tx, currency: data.currency)),
              
            const SizedBox(height: 32),
            
            _SectionHeader(title: 'Savings Goals', actionLabel: 'View All', onAction: () => context.push('/goals')),
            const SizedBox(height: 16),
            
            if (data.goals.isEmpty)
              _EmptyDashboardState(message: 'Set your first goal!', icon: PhosphorIcons.target())
            else
              ...data.goals.take(3).map((goal) => _GoalCard(goal: goal, currency: data.currency)),
              
            const SizedBox(height: 100),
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
  final VoidCallback onAction;
  const _SectionHeader({required this.title, required this.actionLabel, required this.onAction});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textMain)),
        TextButton(
          onPressed: onAction,
          child: Text(actionLabel, style: const TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.bold)),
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
          Text(message, style: const TextStyle(color: AppColors.textMuted, fontSize: 14, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _TotalBalanceCard extends StatelessWidget {
  final double balance;
  final String currency;
  const _TotalBalanceCard({required this.balance, required this.currency});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF3688FB), Color(0xFF00A3FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF3688FB).withOpacity(0.4),
            blurRadius: 25,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Total Balance',
                  style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.5)),
              Icon(PhosphorIcons.shieldCheck(), color: Colors.white.withOpacity(0.5), size: 18),
            ],
          ),
          const SizedBox(height: 10),
          Text(Formatters.compactCurrency(balance, currencyCode: currency),
              style: const TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w900, letterSpacing: -1)),
          const SizedBox(height: 20),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(PhosphorIcons.chartLineUp(), size: 12, color: Colors.white),
                    const SizedBox(width: 5),
                    const Text('Live Updates',
                        style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Text('Secured with AI',
                  style: TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.w500)),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionButtons extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _CircleActionButton(
          icon: PhosphorIcons.plus(),
          onPressed: () {
            showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.transparent,
              builder: (context) => TransactionModal(),
            );
          },
          color: AppColors.primaryColor,
        ),
      ],
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final Color color;
  const _CircleActionButton({required this.icon, required this.onPressed, required this.color});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withOpacity(0.1),
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color.withOpacity(0.2)),
          ),
          child: Icon(icon, color: color, size: 24),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final double amount;
  final String currency;
  final Color color;
  final IconData icon;

  const _StatCard({
    required this.label, required this.amount,
    required this.currency, required this.color, required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border.withOpacity(0.5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.5)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(Formatters.compactCurrency(amount, currencyCode: currency),
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.textMain)),
          ),
        ],
      ),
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
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(goal.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: AppColors.textMain)),
              Text('${(goal.progress * 100).toInt()}%',
                style: const TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.w800, fontSize: 14)),
            ],
          ),
          const SizedBox(height: 8),
          Text('${Formatters.compactCurrency(goal.currentSaved, currencyCode: currency)} / ${Formatters.compactCurrency(goal.targetAmount, currencyCode: currency)}',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w500)),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: goal.progress,
              backgroundColor: AppColors.bgElevated,
              valueColor: const AlwaysStoppedAnimation(AppColors.primaryColor),
              minHeight: 8,
            ),
          ),
        ],
      ),
    );
  }
}
