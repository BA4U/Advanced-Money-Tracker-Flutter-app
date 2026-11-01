import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firestore_service.dart';
import 'financial_snapshot_service.dart';

final smartTipServiceProvider = Provider<SmartTipService>((ref) {
  return SmartTipService(
    ref.read(firestoreServiceProvider),
    ref.read(financialSnapshotServiceProvider),
  );
});

class SmartTip {
  final String id;
  final String title;
  final String message;
  final String type; // warning, saving, goal, positive
  final String? actionLabel;
  final String? actionRoute;
  final Map<String, dynamic>? actionExtra;

  SmartTip({
    required this.id,
    required this.title,
    required this.message,
    required this.type,
    this.actionLabel,
    this.actionRoute,
    this.actionExtra,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'message': message,
    'type': type,
    if (actionExtra != null) 'actionExtra': actionExtra,
  };
}

class SmartTipService {
  final FirestoreService _fs;
  final FinancialSnapshotService _snapshotService;

  SmartTipService(this._fs, this._snapshotService);

  /// Evaluates local logic to return the most relevant tip.
  /// Returns null if no tip is applicable or if the top tip was already dismissed.
  Future<SmartTip?> getActiveTip(String userId, String workspaceId) async {
    try {
      final userDoc = await _fs.userDoc(userId).get();
      final userData = userDoc.data() ?? {};
      final dismissedTips = List<String>.from(userData['notifiedMilestones'] ?? []);
      
      // 1. Fetch data for evaluation
      // We'll use a simplified version of the logic to keep it fast
      final txSnap = await _fs.transactions.where('userId', isEqualTo: workspaceId).limit(100).get();
      final goalsSnap = await _fs.userGoals(workspaceId).get();
      final recurringSnap = await _fs.recurring.where('userId', isEqualTo: workspaceId).get();

      final now = DateTime.now();
      final monthStart = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
      final weekOfYear = now.difference(DateTime(now.year, 1, 1)).inDays ~/ 7;

      double monthExpense = 0;
      double monthIncome = 0;
      final Map<String, double> categorySpend = {};

      for (var doc in txSnap.docs) {
        final data = doc.data() as Map<String, dynamic>;
        final amount = (data['amount'] as num?)?.toDouble() ?? 0.0;
        final date = (data['date'] as int?) ?? 0;
        final type = (data['type'] as String?) ?? 'expense';
        final cat = ((data['category'] as String?) ?? 'General').trim();

        if (date >= monthStart) {
          if (type == 'income') {
            monthIncome += amount;
          } else {
            monthExpense += amount;
            categorySpend[cat] = (categorySpend[cat] ?? 0.0) + amount;
          }
        }
      }

      // Sort expense categories by highest spend
      final sortedCategories = categorySpend.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      // 2. Evaluation Rules (The "Free Layer" — Evaluated on-device, ₹0 Token Cost)

      // Rule A: Upcoming EMI/Bill within 2 days (Protect from late fees)
      final in2Days = now.add(const Duration(days: 2)).millisecondsSinceEpoch;
      for (var doc in recurringSnap.docs) {
        final data = doc.data() as Map<String, dynamic>;
        final nextDue = data['nextDueDate'] as int? ?? 0;
        if (data['active'] == true && nextDue > 0 && nextDue <= in2Days) {
          final id = 'bill_due_${data['id']}_$nextDue';
          if (!dismissedTips.contains(id)) {
            return SmartTip(
              id: id,
              title: 'Upcoming Bill',
              message: 'Your ${data['description'] ?? 'bill'} is due soon. Make sure your balance is ready!',
              type: 'warning',
              actionLabel: 'View Schedule',
              actionRoute: '/transactions',
            );
          }
        }
      }

      // Rule B: Budget Warning (if user has set a monthly savings goal or budget)
      final monthlyGoal = (userData['monthlySavingsGoal'] as num?)?.toDouble() ?? 0;
      if (monthlyGoal > 0 && monthExpense > (monthlyGoal * 0.8)) {
        final id = 'budget_warning_${now.month}_${now.year}';
        if (!dismissedTips.contains(id)) {
          return SmartTip(
            id: id,
            title: 'Budget Alert',
            message: "You've used over 80% of your target budget for this month.",
            type: 'warning',
          );
        }
      }

      // Rule C: Goal-Expense Synergy (Connecting user's active goals to their biggest discretionary spend)
      if (goalsSnap.docs.isNotEmpty && sortedCategories.isNotEmpty) {
        for (var goalDoc in goalsSnap.docs) {
          final gData = goalDoc.data() as Map<String, dynamic>;
          final gName = gData['name'] as String? ?? 'Your Goal';
          final targetAmount = (gData['targetAmount'] as num?)?.toDouble() ?? 0.0;
          final currentSaved = (gData['currentSaved'] as num?)?.toDouble() ?? 0.0;

          if (targetAmount > 0 && currentSaved < targetAmount) {
            // Find top discretionary category (excluding Rent/EMI)
            final discretionaryEntry = sortedCategories.firstWhere(
              (e) => !e.key.toLowerCase().contains('rent') &&
                     !e.key.toLowerCase().contains('emi') &&
                     !e.key.toLowerCase().contains('loan'),
              orElse: () => sortedCategories.first,
            );

            if (discretionaryEntry.value >= 1500) {
              final id = 'goal_synergy_${goalDoc.id}_${discretionaryEntry.key}_w$weekOfYear';
              if (!dismissedTips.contains(id)) {
                final trimAmount = (discretionaryEntry.value * 0.15).round();
                return SmartTip(
                  id: id,
                  title: 'Fast-Track: $gName',
                  message: 'Saving for "$gName"? You spent ₹${discretionaryEntry.value.toInt()} on ${discretionaryEntry.key} this month. Trimming just 15% (~₹$trimAmount/mo) will accelerate your goal timeline. Want AI to suggest practical ways to trim without feeling restricted?',
                  type: 'saving',
                  actionLabel: 'Get Action Plan',
                  actionRoute: '/ai-coach',
                  actionExtra: {
                    'question': 'I am saving for my goal "$gName" (target ₹${targetAmount.toInt()}, saved ₹${currentSaved.toInt()}). My highest spending category this month is ${discretionaryEntry.key} (₹${discretionaryEntry.value.toInt()}). Can you analyze my budget and show me how to trim 15-20% from ${discretionaryEntry.key} and redirect it to achieve my goal faster?',
                  },
                );
              }
            }
          }
        }
      }

      // Rule D: Recurring Subscriptions & Memberships Audit
      double recurringTotal = 0;
      final List<String> recurringNames = [];
      for (var doc in recurringSnap.docs) {
        final data = doc.data() as Map<String, dynamic>;
        if (data['active'] == true) {
          recurringTotal += (data['amount'] as num?)?.toDouble() ?? 0.0;
          final desc = data['description'] as String? ?? 'Service';
          recurringNames.add(desc);
        }
      }
      if (recurringNames.length >= 2 || recurringTotal >= 2000) {
        final id = 'sub_audit_${now.year}_w$weekOfYear';
        if (!dismissedTips.contains(id)) {
          return SmartTip(
            id: id,
            title: 'Subscription Audit',
            message: 'You have ${recurringNames.length} active recurring expenses totaling ~₹${recurringTotal.toInt()}/mo. Want AI to review your subscriptions for family plan bundling, annual savings, or redundant costs?',
            type: 'saving',
            actionLabel: 'Audit Subscriptions',
            actionRoute: '/ai-coach',
            actionExtra: {
              'question': 'Can you audit my recurring subscriptions (${recurringNames.take(5).join(', ')}) totaling ₹${recurringTotal.toInt()}/month, and suggest ways to save using family bundles, annual billing discounts, or better alternatives?',
            },
          );
        }
      }

      // Rule E: Category Concentration Optimization (Dining, Commute, Shopping)
      if (sortedCategories.isNotEmpty && monthExpense > 3000) {
        final topCat = sortedCategories.first;
        final catPct = ((topCat.value / monthExpense) * 100).toInt();

        if (catPct >= 30) {
          final catLower = topCat.key.toLowerCase();
          final id = 'cat_opt_${topCat.key}_w$weekOfYear';
          if (!dismissedTips.contains(id)) {
            String customMessage;
            String customQuery;

            if (catLower.contains('food') || catLower.contains('dining') || catLower.contains('restaurant')) {
              customMessage = '${topCat.key} makes up $catPct% (₹${topCat.value.toInt()}) of your expenses this month. Want AI to review food delivery patterns, dining discounts, and meal planning hacks to save?';
              customQuery = 'Food and dining makes up $catPct% (₹${topCat.value.toInt()}) of my monthly expenses. Can you suggest actionable food delivery hacks, grocery meal-prep strategies, and dining cashback card tips to reduce this by 20%?';
            } else if (catLower.contains('transport') || catLower.contains('cab') || catLower.contains('fuel') || catLower.contains('travel')) {
              customMessage = '${topCat.key} accounts for ₹${topCat.value.toInt()} this month ($catPct% of total). Want AI to review monthly transit passes, fuel card rewards, or commute alternatives?';
              customQuery = 'Transport and commute is my highest expense this month (₹${topCat.value.toInt()}). Can you recommend fuel rewards cards, monthly transit passes, or commute cost-reduction strategies?';
            } else if (catLower.contains('shopping')) {
              customMessage = '${topCat.key} represents $catPct% (₹${topCat.value.toInt()}) of your spending. Want AI to check seasonal sale timing, bank credit card discounts, and smart alternatives?';
              customQuery = 'Shopping is my largest expense this month (₹${topCat.value.toInt()}). Can you suggest best credit card cashback strategies, festival sale timings, and price-tracking habits to save on purchases?';
            } else {
              customMessage = '${topCat.key} represents $catPct% (₹${topCat.value.toInt()}) of your monthly spend. Want AI to analyze alternatives and budgeting limits to help you keep more cash?';
              customQuery = 'My highest expense category this month is ${topCat.key} (₹${topCat.value.toInt()}, $catPct% of total expenses). Can you suggest actionable ways to optimize spending in this category?';
            }

            return SmartTip(
              id: id,
              title: 'Optimize ${topCat.key}',
              message: customMessage,
              type: 'saving',
              actionLabel: 'Analyze Spending',
              actionRoute: '/ai-coach',
              actionExtra: {'question': customQuery},
            );
          }
        }
      }

      // Rule F: Cross-Perk & Smart Bundles (Gym, Insurance, OTT)
      bool hasGym = false;
      bool hasInsurance = false;
      for (var doc in txSnap.docs) {
        final data = doc.data() as Map<String, dynamic>;
        final note = ((data['note'] ?? '') as String).toLowerCase();
        final cat = ((data['category'] ?? '') as String).toLowerCase();
        if (note.contains('gym') || note.contains('fitness') || note.contains('cult') || cat.contains('fitness') || cat.contains('health')) {
          hasGym = true;
        }
        if (note.contains('insurance') || note.contains('policy') || note.contains('mediclaim') || cat.contains('insurance')) {
          hasInsurance = true;
        }
      }
      if (hasGym) {
        final id = 'perk_fitpass_gym_${now.year}_w$weekOfYear';
        if (!dismissedTips.contains(id)) {
          return SmartTip(
            id: id,
            title: 'Savings Opportunity',
            message: hasInsurance
                ? 'We noticed gym & health expenses. Many health policies (like Care/ManipalCigna on PolicyBazaar) bundle free Fitpass gym access. Want AI to review your perks?'
                : 'Paying regular gym fees? Platforms like Fitpass offer access to 7,500+ fitness centers for up to 50% less. Want AI to check alternatives?',
            type: 'saving',
            actionLabel: 'Analyze with AI',
            actionRoute: '/ai-coach',
            actionExtra: {
              'question': 'I have active gym and fitness expenses. Can you analyze if I can save money using Fitpass passes, health insurance wellness perks (such as PolicyBazaar/health insurers), or corporate memberships?',
            },
          );
        }
      }

      // Rule G: Universal Goal Pacing for ANY User Goal
      if (goalsSnap.docs.isNotEmpty) {
        for (var doc in goalsSnap.docs) {
          final data = doc.data() as Map<String, dynamic>;
          final name = data['name'] as String? ?? 'Your Goal';
          final targetAmount = (data['targetAmount'] as num?)?.toDouble() ?? 0.0;
          final currentSaved = (data['currentSaved'] as num?)?.toDouble() ?? 0.0;
          final targetDate = (data['targetDate'] as int?) ?? 0;
          final daysRemaining = targetDate > 0
              ? DateTime.fromMillisecondsSinceEpoch(targetDate).difference(now).inDays
              : 0;

          if (targetAmount > 0 && (currentSaved / targetAmount) < 1.0) {
            final id = 'goal_ai_plan_${doc.id}_w$weekOfYear';
            if (!dismissedTips.contains(id)) {
              final remaining = (targetAmount - currentSaved).clamp(0.0, targetAmount);
              final progressPct = ((currentSaved / targetAmount) * 100).toInt();

              String message;
              if (daysRemaining > 0) {
                final dailyNeeded = (remaining / (daysRemaining <= 0 ? 1 : daysRemaining)).ceil();
                message = 'Saving for "$name"? You need ~₹$dailyNeeded/day over the next $daysRemaining days ($progressPct% saved). Want AI to suggest alternative ways, smart savings hacks, or deals to hit this faster?';
              } else {
                message = 'Working on your "$name" goal ($progressPct% saved). Want AI to analyze your spending habits and suggest where you can free up funds to hit this milestone?';
              }

              return SmartTip(
                id: id,
                title: 'Smart Goal Strategy',
                message: message,
                type: 'saving',
                actionLabel: 'Get AI Strategy',
                actionRoute: '/ai-coach',
                actionExtra: {
                  'question': 'I have a goal "$name" with a target amount of ₹${targetAmount.toInt()} (saved: ₹${currentSaved.toInt()}, remaining days: $daysRemaining). Can you analyze my financial habits and suggest realistic budget adjustments, alternative savings hacks, or deals to help me achieve this goal faster?',
                },
              );
            }
          }
        }
      }

      // Rule H: Cash Idle & Surplus Savings Acceleration
      if (monthIncome > monthExpense && (monthIncome - monthExpense) >= 5000) {
        final surplus = (monthIncome - monthExpense).toInt();
        final id = 'surplus_opt_${now.month}_${now.year}';
        if (!dismissedTips.contains(id)) {
          return SmartTip(
            id: id,
            title: 'Grow Your Surplus',
            message: 'You have an estimated monthly surplus of ~₹$surplus. Want AI to suggest high-yield parking strategies (auto-sweep FDs or liquid funds) to grow your money effortlessly?',
            type: 'positive',
            actionLabel: 'Grow Surplus',
            actionRoute: '/ai-coach',
            actionExtra: {
              'question': 'I have a monthly surplus of around ₹$surplus. What are the best low-risk, high-yield options (like auto-sweep FDs, liquid funds, or short-term arbitrage funds) to park this money so it earns interest while remaining accessible?',
            },
          );
        }
      }

      // Rule I: Goal Near Completion (90%+)
      for (var doc in goalsSnap.docs) {
        final data = doc.data() as Map<String, dynamic>;
        final target = (data['targetAmount'] as num?)?.toDouble() ?? 0.0;
        final saved = (data['currentSaved'] as num?)?.toDouble() ?? 0.0;
        if (target > 0 && (saved / target) >= 0.9 && (saved / target) < 1.0) {
          final id = 'goal_near_${doc.id}';
          if (!dismissedTips.contains(id)) {
            return SmartTip(
              id: id,
              title: 'Almost There!',
              message: "You're at 90% for your '${data['name']}' goal. One more push!",
              type: 'positive',
              actionLabel: 'Add Savings',
              actionRoute: '/goals',
            );
          }
        }
      }

      // Rule J: Weekly Habit (Inactivity > 3 days)
      final lastTxDate = txSnap.docs.isNotEmpty
          ? (txSnap.docs.first.data() as Map<String, dynamic>)['date'] as int? ?? 0
          : 0;
      if (lastTxDate > 0 && now.difference(DateTime.fromMillisecondsSinceEpoch(lastTxDate)).inDays >= 3) {
        final id = 'inactivity_3d_${now.day}_${now.month}';
        if (!dismissedTips.contains(id)) {
          return SmartTip(
            id: id,
            title: 'Quick Catch-up',
            message: "It's been 3 days since your last entry. Don't let those small expenses slip away!",
            type: 'saving',
          );
        }
      }

      // No local rule matched. The caller (AiInsightCard) falls back to the
      // AI advisor for paid tiers on its own — that path is already
      // throttled to once per workspace per day via the `aiInsight` cache
      // in GeminiService.getDailyInsight, so no additional gating belongs
      // here.
      return null;
    } catch (e) {
      return null;
    }
  }

  Future<void> dismissTip(String userId, String tipId) async {
    await _fs.userDoc(userId).update({
      'notifiedMilestones': FieldValue.arrayUnion([tipId])
    });
  }
}
