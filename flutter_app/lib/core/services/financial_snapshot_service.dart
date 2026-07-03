import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firestore_service.dart';

final financialSnapshotServiceProvider = Provider<FinancialSnapshotService>(
  (ref) => FinancialSnapshotService(ref.read(firestoreServiceProvider)),
);

/// Builds a compact, token-efficient text snapshot of a user's finances.
/// Shared by the AI Coach chat and the daily AI insight so both see the
/// same complete picture: balance, 3-month trend, categories, goals,
/// scheduled payments and loans.
class FinancialSnapshotService {
  final FirestoreService _fs;
  FinancialSnapshotService(this._fs);

  int _parseDate(dynamic date) {
    if (date is Timestamp) return date.millisecondsSinceEpoch;
    if (date is num) return date.toInt();
    return 0;
  }

  Future<String> build(String workspaceId, {int recentCount = 25}) async {
    try {
    final results = await Future.wait([
      _fs.transactions.where('userId', isEqualTo: workspaceId).limit(500).get(),
      _fs.userGoals(workspaceId).limit(10).get(),
      _fs.recurring.where('userId', isEqualTo: workspaceId).limit(20).get(),
      _fs.loans.where('userId', isEqualTo: workspaceId).limit(10).get(),
    ]);
    final txSnap = results[0];
    final goalsSnap = results[1];
    final recurringSnap = results[2];
    final loansSnap = results[3];

    final txs = txSnap.docs.map((d) => d.data() as Map<String, dynamic>).toList();
    txs.sort((a, b) => _parseDate(b['date']).compareTo(_parseDate(a['date'])));

    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
    final prevMonthStart = DateTime(now.year, now.month - 1, 1).millisecondsSinceEpoch;
    final twoMonthsAgoStart = DateTime(now.year, now.month - 2, 1).millisecondsSinceEpoch;

    double balance = 0, monthIncome = 0, monthExpense = 0;
    double prevMonthIncome = 0, prevMonthExpense = 0, twoMonthsAgoExpense = 0;
    final Map<String, double> monthCategories = {};
    final Map<String, double> prevMonthCategories = {};

    for (final tx in txs) {
      final amount = ((tx['amount'] ?? 0) as num).toDouble();
      final isIncome = tx['type'] == 'income';
      final date = ((tx['date'] ?? 0) as num).toInt();

      balance += isIncome ? amount : -amount;

      if (date >= monthStart) {
        if (isIncome) {
          monthIncome += amount;
        } else {
          monthExpense += amount;
          final cat = (tx['category'] ?? 'Other').toString();
          monthCategories[cat] = (monthCategories[cat] ?? 0) + amount;
        }
      } else if (date >= prevMonthStart) {
        if (isIncome) {
          prevMonthIncome += amount;
        } else {
          prevMonthExpense += amount;
          final cat = (tx['category'] ?? 'Other').toString();
          prevMonthCategories[cat] = (prevMonthCategories[cat] ?? 0) + amount;
        }
      } else if (date >= twoMonthsAgoStart && !isIncome) {
        twoMonthsAgoExpense += amount;
      }
    }

    final topCategories = monthCategories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final categoryLines = topCategories.take(8).map((e) {
      final prev = prevMonthCategories[e.key] ?? 0;
      final delta = prev > 0 ? ' (last month ${prev.toStringAsFixed(0)})' : '';
      return '${e.key}: ${e.value.toStringAsFixed(0)}$delta';
    }).join(', ');

    final goalLines = goalsSnap.docs.map((d) {
      final g = d.data() as Map<String, dynamic>;
      final target = ((g['targetAmount'] ?? 0) as num).toDouble();
      final saved = ((g['currentSaved'] ?? 0) as num).toDouble();
      final dateMs = ((g['targetDate'] ?? 0) as num).toInt();
      final dateStr = dateMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(dateMs).toIso8601String().split('T').first
          : 'no date';
      return '${g['name']}: saved ${saved.toStringAsFixed(0)} of ${target.toStringAsFixed(0)} (by $dateStr)';
    }).join('; ');

    final in30Days = now.add(const Duration(days: 30)).millisecondsSinceEpoch;
    final scheduledLines = recurringSnap.docs.map((d) {
      final r = d.data() as Map<String, dynamic>;
      if (r['active'] != true) return null;
      final due = ((r['nextDueDate'] ?? 0) as num).toInt();
      if (due <= 0 || due > in30Days) return null;
      final dueDate = DateTime.fromMillisecondsSinceEpoch(due);
      final sign = r['type'] == 'income' ? '+' : '-';
      return '${r['description'] ?? r['category']} $sign${((r['amount'] ?? 0) as num).toStringAsFixed(0)} (${r['frequency']}, due ${dueDate.month}/${dueDate.day})';
    }).whereType<String>().join('; ');

    final loanLines = loansSnap.docs.map((d) {
      final l = d.data() as Map<String, dynamic>;
      final remaining = ((l['remainingAmount'] ?? 0) as num).toDouble();
      final total = ((l['totalAmount'] ?? 0) as num).toDouble();
      final emi = ((l['emiAmount'] ?? 0) as num).toDouble();
      return '${l['name']}: ${remaining.toStringAsFixed(0)} left of ${total.toStringAsFixed(0)}, EMI ${emi.toStringAsFixed(0)}/month (day ${l['nextPaymentDay'] ?? '?'})';
    }).join('; ');

    final recentLines = txs.take(recentCount).map((tx) {
      final date = DateTime.fromMillisecondsSinceEpoch(((tx['date'] ?? 0) as num).toInt());
      final sign = tx['type'] == 'income' ? '+' : '-';
      final note = (tx['note'] ?? tx['category'] ?? '').toString();
      return '${date.month}/${date.day} $note (${tx['category']}) $sign${((tx['amount'] ?? 0) as num).toStringAsFixed(0)}';
    }).join('\n');

    final dateStr = "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

    return '''
Today's Date: $dateStr
Current balance: ${balance.toStringAsFixed(0)}
This month: income ${monthIncome.toStringAsFixed(0)}, spent ${monthExpense.toStringAsFixed(0)}
Last month: income ${prevMonthIncome.toStringAsFixed(0)}, spent ${prevMonthExpense.toStringAsFixed(0)}
Two months ago spent: ${twoMonthsAgoExpense.toStringAsFixed(0)}
Top spending categories this month vs last: ${categoryLines.isEmpty ? 'none yet' : categoryLines}
Savings goals: ${goalLines.isEmpty ? 'none' : goalLines}
Scheduled payments next 30 days: ${scheduledLines.isEmpty ? 'none' : scheduledLines}
Loans/EMIs: ${loanLines.isEmpty ? 'none' : loanLines}
Total transactions on record: ${txs.length}
Recent transactions:
$recentLines
''';
    } catch (e) {
      debugPrint('Financial snapshot error: $e');
      return 'Financial data temporarily unavailable.';
    }
  }
}
