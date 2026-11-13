import '../../../core/services/in_app_review_service.dart';
import '../../../core/widgets/feedback_prompt.dart';
import '../../../core/widgets/guided_spotlight_overlay.dart' show showWalkthroughProvider;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/app_theme.dart';
import 'dart:async';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/cache_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/shimmer_widget.dart';
import '../../transactions/models/transaction.dart';
import '../../transactions/widgets/transaction_modal.dart';
import '../../goals/models/goal.dart';
import '../../goals/widgets/goal_card.dart';
import '../../scheduled/models/recurring_transaction.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:go_router/go_router.dart';
import '../widgets/smart_ai_input.dart';
import '../widgets/dashboard_pie_chart.dart';
import '../widgets/ai_insight_card.dart';
import '../widgets/floating_ai_coach_button.dart';
import '../../../core/providers/tutorial_keys_provider.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../transactions/providers/category_provider.dart';
import '../../../core/utils/l10n_ext.dart';
import '../../../core/utils/category_types.dart';

// Time range state
enum TimeRange { week, month, all, custom }
final timeRangeProvider = StateProvider<TimeRange>((ref) => TimeRange.month);
final customDateRangeProvider = StateProvider<DateTimeRange?>((ref) => null);

// --- Cache helpers for dashboard streams ---

Stream<List<Transaction>> _cachedTransactions(FirestoreService firestore, CacheService cache, String workspaceId) async* {
  final cacheKey = 'dash_tx_$workspaceId';
  try {
    final cached = await cache.getJson<List<dynamic>>(cacheKey);
    if (cached != null && cached.isNotEmpty) {
      final txs = cached.map((j) {
        final map = Map<String, dynamic>.from(j as Map);
        final id = map.remove('id') as String? ?? '';
        return Transaction.fromMap(map, id);
      }).toList();
      txs.sort((a, b) => b.date.compareTo(a.date));
      yield txs;
    }
  } catch (e) {
    debugPrint('Cache read error (tx): $e');
  }

  // Query by workspaceId only (single-field auto index — no composite index needed),
  // so a brand-new workspace shows its transactions even before any cache exists.
  // Date/range filtering happens client-side in dashboardDataStreamProvider.
  try {
    await for (final snap in firestore.transactions
        .where('workspaceId', isEqualTo: workspaceId)
        .snapshots()) {
      final txs = snap.docs
          .map((doc) => Transaction.fromMap((doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{}, doc.id))
          .toList();
      final cacheList = snap.docs.map((doc) => <String, dynamic>{'id': doc.id, ...(doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{}}).toList();
      unawaited(cache.putJson(cacheKey, cacheList));
      yield txs;
    }
  } catch (e) {
    debugPrint('Transactions stream error (handled): $e');
  }
}

Stream<List<Goal>> _cachedGoals(FirestoreService firestore, CacheService cache, String workspaceId) async* {
  final cacheKey = 'dash_goals_$workspaceId';
  try {
    final cached = await cache.getJson<List<dynamic>>(cacheKey);
    if (cached != null && cached.isNotEmpty) {
      final goals = cached.map((j) {
        final map = Map<String, dynamic>.from(j as Map);
        final id = map.remove('id') as String? ?? '';
        return Goal.fromMap(map, id);
      }).toList();
      yield goals;
    }
  } catch (e) {
    debugPrint('Cache read error (goals): $e');
  }

  try {
    await for (final snap in firestore.userGoals(workspaceId).snapshots()) {
      final goals = snap.docs
          .map((doc) => Goal.fromMap((doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{}, doc.id))
          .toList();
      final cacheList = snap.docs.map((doc) => <String, dynamic>{'id': doc.id, ...(doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{}}).toList();
      unawaited(cache.putJson(cacheKey, cacheList));
      yield goals;
    }
  } catch (e) {
    debugPrint('Goals stream error (handled): $e');
  }
}

Stream<Map<String, dynamic>> _cachedProfile(FirestoreService firestore, CacheService cache, String userId) async* {
  final cacheKey = 'dash_profile_$userId';
  try {
    final cached = await cache.getJson<Map<String, dynamic>>(cacheKey);
    if (cached != null) {
      yield cached;
    }
  } catch (e) {
    debugPrint('Cache read error (profile): $e');
  }

  try {
    await for (final doc in firestore.userDoc(userId).snapshots()) {
      final data = (doc.data() as Map<String, dynamic>?) ?? {};
      unawaited(cache.putJson(cacheKey, data));
      yield data;
    }
  } catch (e) {
    debugPrint('Profile stream error (handled): $e');
  }
}

Stream<List<RecurringTransaction>> _cachedRecurring(FirestoreService firestore, CacheService cache, String workspaceId) async* {
  final cacheKey = 'dash_rec_$workspaceId';
  try {
    final cached = await cache.getJson<List<dynamic>>(cacheKey);
    if (cached != null && cached.isNotEmpty) {
      final items = cached.map((j) {
        final map = Map<String, dynamic>.from(j as Map);
        final id = map.remove('id') as String? ?? '';
        return RecurringTransaction.fromMap(map, id);
      }).toList();
      yield items;
    }
  } catch (e) {
    debugPrint('Cache read error (rec): $e');
  }

  final query = firestore.recurring.where('workspaceId', isEqualTo: workspaceId);

  try {
    await for (final snap in query.snapshots()) {
      final items = snap.docs
          .map((doc) => RecurringTransaction.fromMap((doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{}, doc.id))
          .toList();
      final cacheList = snap.docs.map((doc) => <String, dynamic>{'id': doc.id, ...(doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{}}).toList();
      unawaited(cache.putJson(cacheKey, cacheList));
      yield items;
    }
  } catch (e) {
    debugPrint('Recurring stream error (handled): $e');
  }
}

// Streams for each component
final transactionsStreamProvider = StreamProvider.family<List<Transaction>, String>((ref, workspaceId) {
  final firestore = ref.read(firestoreServiceProvider);
  final cache = ref.read(cacheServiceProvider);
  return _cachedTransactions(firestore, cache, workspaceId);
});

final goalsStreamProvider = StreamProvider.family<List<Goal>, String>((ref, workspaceId) {
  final firestore = ref.read(firestoreServiceProvider);
  final cache = ref.read(cacheServiceProvider);
  return _cachedGoals(firestore, cache, workspaceId);
});

final userProfileStreamProvider = StreamProvider.family<Map<String, dynamic>, String>((ref, userId) {
  final firestore = ref.read(firestoreServiceProvider);
  final cache = ref.read(cacheServiceProvider);
  return _cachedProfile(firestore, cache, userId);
});

final netBalanceProvider = Provider.family<double, String>((ref, userId) {
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  final wsAsync = ref.watch(activeWorkspaceStreamProvider(activeWorkspaceId));
  return (wsAsync.valueOrNull?['totalBalance'] as num?)?.toDouble() ?? 0.0;
});

final recurringStreamProvider = StreamProvider.family<List<RecurringTransaction>, String>((ref, workspaceId) {
  final firestore = ref.read(firestoreServiceProvider);
  final cache = ref.read(cacheServiceProvider);
  return _cachedRecurring(firestore, cache, workspaceId);
});

final activeWorkspaceStreamProvider = StreamProvider.family<Map<String, dynamic>, String>((ref, workspaceId) {
  final firestore = ref.read(firestoreServiceProvider);
  return firestore.workspaces.doc(workspaceId).snapshots().map((doc) => (doc.data() as Map<String, dynamic>?) ?? {}).handleError((e) {
    debugPrint('Active workspace stream error (handled): $e');
    return <String, dynamic>{};
  });
});

// Combined Provider for Real-time Dashboard
final dashboardDataStreamProvider = Provider.family<AsyncValue<DashboardData>, String>((ref, userId) {
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  final range = ref.watch(timeRangeProvider);
  
  final txAsync = ref.watch(transactionsStreamProvider(activeWorkspaceId));
  final goalsAsync = ref.watch(goalsStreamProvider(activeWorkspaceId));
  final userAsync = ref.watch(userProfileStreamProvider(userId));
  final wsAsync = ref.watch(activeWorkspaceStreamProvider(activeWorkspaceId));
  final recAsync = ref.watch(recurringStreamProvider(activeWorkspaceId));

  // Always resilient: never show a full-screen error. Fall back to empty/defaults.
  final transactions = txAsync.valueOrNull ?? [];
  final goals = goalsAsync.valueOrNull ?? [];
  final userData = userAsync.valueOrNull ?? {};
  final wsData = wsAsync.valueOrNull ?? {};
  final recurring = recAsync.valueOrNull ?? [];

  // Keep loading state only if ALL streams are still loading with no value yet.
  final allLoadingNoData = txAsync.isLoading && !txAsync.hasValue &&
      goalsAsync.isLoading && !goalsAsync.hasValue &&
      userAsync.isLoading && !userAsync.hasValue &&
      wsAsync.isLoading && !wsAsync.hasValue &&
      recAsync.isLoading && !recAsync.hasValue;
  if (allLoadingNoData) return const AsyncValue.loading();

  // Always the signed-in user's own name — never the active workspace's
  // name, which is shown separately below the greeting.
  final name = userData['displayName'] as String? ?? 'User';
  final currency = userData['currency'] as String? ?? 'INR';
  final totalBalance = (wsData['totalBalance'] as num?)?.toDouble() ?? 0.0;
  final showProjections = userData['showProjections'] as bool? ?? false;
  
  final now = DateTime.now();
  int startTimestamp = 0;
  int endTimestamp = DateTime(now.year, now.month + 1, 0, 23, 59, 59, 999).millisecondsSinceEpoch;
  
  if (range == TimeRange.week) {
    final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
    startTimestamp = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day).millisecondsSinceEpoch;
  } else if (range == TimeRange.month) {
    final userStartDay = userData['monthlyCycleStart'] as int? ?? 1;
    DateTime cycleStart;

    if (now.day >= userStartDay) {
      cycleStart = DateTime(now.year, now.month, userStartDay);
    } else {
      cycleStart = DateTime(now.year, now.month - 1, userStartDay);
    }
    startTimestamp = cycleStart.millisecondsSinceEpoch;
  } else if (range == TimeRange.custom) {
    final customRange = ref.watch(customDateRangeProvider);
    if (customRange != null) {
      startTimestamp = customRange.start.millisecondsSinceEpoch;
      endTimestamp = customRange.end.add(const Duration(hours: 23, minutes: 59, seconds: 59)).millisecondsSinceEpoch;
    }
  }
  
  double totalIncome = 0;
  double totalExpense = 0;
  Map<String, double> categoryBreakdown = {};

  final sortedTx = [...transactions];
  try {
    sortedTx.sort((a, b) => b.date.compareTo(a.date));
  } catch (e) {
    debugPrint('Sort error: $e');
  }

  for (final tx in sortedTx) {
    bool inRange = false;
    if (range == TimeRange.all) {
      inRange = true;
    } else if (range == TimeRange.custom) {
      inRange = tx.date >= startTimestamp && tx.date <= endTimestamp;
    } else {
      inRange = tx.date >= startTimestamp;
    }

    if (inRange) {
      if (tx.type == 'income') {
        totalIncome += tx.amount;
      } else {
        totalExpense += tx.amount;
        if (tx.category.isNotEmpty) {
          categoryBreakdown[tx.category] = (categoryBreakdown[tx.category] ?? 0) + tx.amount;
        }
      }
    }
  }

  // --- REAL-TIME ACCURATE BALANCE CALCULATION ---
  double allTimeBalance = 0;
  for (final tx in sortedTx) {
    if (tx.type == 'income') {
      allTimeBalance += tx.amount;
    } else {
      allTimeBalance -= tx.amount;
    }
  }

  // Consistent Net Balance:
  // - When filtering by period (Monthly / Weekly / Custom), Net Balance shows the period's net: (totalIncome - totalExpense).
  // - When viewing "All Time", Net Balance shows all-time net: allTimeBalance (or totalBalance if sortedTx is empty).
  final effectiveBalance = (range == TimeRange.all)
      ? (sortedTx.isNotEmpty ? allTimeBalance : totalBalance)
      : (totalIncome - totalExpense);

  // --- PROJECTION LOGIC ---
  double projectedBalance = effectiveBalance;
  final projectionEnd = range == TimeRange.custom ? endTimestamp : DateTime(now.year, now.month + 1, 0, 23, 59, 59).millisecondsSinceEpoch;
  
  for (final rec in recurring) {
    if (rec.active && rec.nextDueDate > now.millisecondsSinceEpoch && rec.nextDueDate <= projectionEnd) {
      if (rec.type == 'income') {
        projectedBalance += rec.amount;
      } else {
        projectedBalance -= rec.amount;
      }
    }
  }

  return AsyncValue.data(DashboardData(
    name: name,
    totalIncome: totalIncome,
    totalExpense: totalExpense,
    transactions: sortedTx,
    goals: goals,
    currency: currency,
    balance: effectiveBalance,
    projectedBalance: projectedBalance,
    categoryBreakdown: categoryBreakdown,
    showProjections: showProjections,
  ));
});

class DashboardData {
  final String name;
  final double totalIncome;
  final double totalExpense;
  final List<Transaction> transactions;
  final List<Goal> goals;
  final String currency;
  final double balance;
  final double projectedBalance;
  final Map<String, double> categoryBreakdown;
  final bool showProjections;

  DashboardData({
    required this.name,
    required this.totalIncome,
    required this.totalExpense,
    required this.transactions,
    required this.goals,
    required this.currency,
    required this.balance,
    required this.projectedBalance,
    required this.categoryBreakdown,
    required this.showProjections,
  });
}

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  @override
  void initState() {
    super.initState();
    InAppReviewService.noteAppOpen();
    // A calm moment a few seconds after the dashboard settles: maybe ask for
    // private feedback (never during the product tour, never tied to the
    // Play Store rating prompt — see FeedbackPrompt).
    Future.delayed(const Duration(seconds: 6), () {
      if (!mounted) return;
      if (ref.read(showWalkthroughProvider)) return;
      FeedbackPrompt.maybeShow(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const SizedBox.shrink();

    final tutorialKeys = ref.watch(tutorialKeysProvider);
    final dataAsync = ref.watch(dashboardDataStreamProvider(user.uid));

    return Stack(
      children: [
        dataAsync.when(
          data: (data) => _DashboardView(
            data: data,
            smartInputKey: tutorialKeys.micKey,
          ),
          loading: () => _DashboardSkeleton(),
          error: (_, __) => _DashboardSkeleton(),
        ),
        const Positioned(
          right: 20,
          bottom: 16,
          child: FloatingAiCoachButton(),
        ),
      ],
    );
  }
}

class _DashboardSkeleton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isWeb = MediaQuery.of(context).size.width > 900;

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Greeting skeleton
                ShimmerBox(width: 220, height: 20, borderRadius: 6),
                const SizedBox(height: 20),
                // Balance card skeleton
                ShimmerBox(height: isWeb ? 140 : 200, borderRadius: 24),
                const SizedBox(height: 24),
                if (isWeb) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ShimmerBox(width: 120, height: 16, borderRadius: 6),
                            const SizedBox(height: 12),
                            ShimmerBox(height: 56, borderRadius: 16),
                            const SizedBox(height: 32),
                            ShimmerBox(width: 140, height: 16, borderRadius: 6),
                            const SizedBox(height: 12),
                            ...List.generate(3, (_) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: ShimmerBox(height: 72, borderRadius: 20),
                            )),
                          ],
                        ),
                      ),
                      const SizedBox(width: 32),
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ShimmerBox(width: 160, height: 16, borderRadius: 6),
                            const SizedBox(height: 12),
                            ShimmerBox(height: 240, borderRadius: 20),
                            const SizedBox(height: 32),
                            ShimmerBox(width: 120, height: 16, borderRadius: 6),
                            const SizedBox(height: 12),
                            ShimmerBox(height: 100, borderRadius: 20),
                          ],
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  ShimmerBox(width: 140, height: 16, borderRadius: 6),
                  const SizedBox(height: 12),
                  ShimmerBox(height: 240, borderRadius: 20),
                  const SizedBox(height: 32),
                  ShimmerBox(width: 120, height: 16, borderRadius: 6),
                  const SizedBox(height: 12),
                  ...List.generate(3, (_) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: ShimmerBox(height: 72, borderRadius: 20),
                  )),
                  const SizedBox(height: 32),
                  ShimmerBox(width: 120, height: 16, borderRadius: 6),
                  const SizedBox(height: 12),
                  ShimmerBox(height: 100, borderRadius: 20),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashboardView extends ConsumerWidget {
  final DashboardData data;
  final GlobalKey smartInputKey;
  const _DashboardView({required this.data, required this.smartInputKey});

  String _getGreeting(BuildContext context) {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) return 'Good morning';
    if (hour >= 12 && hour < 17) return 'Good afternoon';
    if (hour >= 17 && hour < 21) return 'Good evening';
    return 'Good night';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isWeb = MediaQuery.of(context).size.width > 900;
    final categoriesAsync = ref.watch(categoryTypesProvider);
    final categories = categoriesAsync.valueOrNull ?? [];
    final perms = ref.watch(workspacePermissionsProvider);
    final workspace = ref.watch(currentWorkspaceProvider);
    final canCreate = workspace == null || RbacHelper.canCreateTransactions(perms);
    final range = ref.watch(timeRangeProvider);
    final customRange = ref.watch(customDateRangeProvider);

    return RefreshIndicator(
      onRefresh: () async {
        final uid = ref.read(currentUserProvider)?.uid;
        if (uid != null) ref.invalidate(dashboardDataStreamProvider(uid));
      },
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: RichText(
                              maxLines: 1,
                              text: TextSpan(
                                style: TextStyle(
                                    fontSize: isWeb ? 32 : 22,
                                    letterSpacing: -0.5),
                                children: [
                                  TextSpan(
                                    text: '${_getGreeting(context)}, ',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.textMuted),
                                  ),
                                  TextSpan(
                                    text: data.name == 'User'
                                        ? 'Welcome'
                                        : data.name.split(' ').first,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        color: AppColors.primaryColor),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (range == TimeRange.custom && customRange != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '${DateFormat('MMM dd').format(customRange.start)} - ${DateFormat('MMM dd, yyyy').format(customRange.end)}',
                                style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (isWeb) _TimeRangeSelector(),
                  ],
                ),
                const SizedBox(height: 20),
                
                _TotalBalanceCard(
                  balance: data.balance,
                  projected: data.projectedBalance,
                  currency: data.currency,
                  income: data.totalIncome,
                  expense: data.totalExpense,
                  showProjections: data.showProjections,
                ),
                const AiInsightCard(),
                const SizedBox(height: 24),

                if (isWeb)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _SectionHeader(title: context.l10n.quickLog, actionLabel: '', onAction: null),
                            const SizedBox(height: 12),
                            if (canCreate)
                              SmartAiInput(currency: data.currency, micKey: smartInputKey)
                            else
                              const _ViewOnlyQuickLogBanner(),
                            const SizedBox(height: 32),
                            _RecentActivitySection(data: data),
                          ],
                        ),
                      ),
                      const SizedBox(width: 32),
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _SectionHeader(title: context.l10n.expenseDistribution, actionLabel: '', onAction: null),
                            const SizedBox(height: 12),
                            DashboardPieChart(data: data.categoryBreakdown, currency: data.currency, totalIncome: data.totalIncome, categoryTypes: categories),
                            const SizedBox(height: 32),
                            _GoalsSection(data: data),
                          ],
                        ),
                      ),
                    ],
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SectionHeader(title: context.l10n.quickLog, actionLabel: '', onAction: null),
                      const SizedBox(height: 12),
                      if (canCreate)
                        SmartAiInput(currency: data.currency, micKey: smartInputKey)
                      else
                        Container(key: smartInputKey, child: const _ViewOnlyQuickLogBanner()),
                      const SizedBox(height: 24),
                      _SectionHeader(title: context.l10n.expenseDistribution, actionLabel: '', onAction: null),
                      const SizedBox(height: 12),
                      DashboardPieChart(data: data.categoryBreakdown, currency: data.currency, totalIncome: data.totalIncome, categoryTypes: categories),
                      const SizedBox(height: 32),
                      _RecentActivitySection(data: data),
                      const SizedBox(height: 32),
                      _GoalsSection(data: data),
                    ],
                  ),
                
                const SizedBox(height: 100),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeRangeSelector extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final range = ref.watch(timeRangeProvider);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withOpacity(0.5)),
      ),
      child: Row(
        children: TimeRange.values.map((r) {
          final isSelected = range == r;
          return GestureDetector(
            onTap: () async {
              if (r == TimeRange.custom) {
                final picked = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                  builder: (context, child) => Theme(
                    data: Theme.of(context).copyWith(
                      colorScheme: ColorScheme.dark(
                        primary: AppColors.primaryColor,
                        onPrimary: Colors.white,
                        surface: AppColors.surface,
                        onSurface: Colors.white,
                      ),
                    ),
                    child: child!,
                  ),
                );
                if (picked != null) {
                  ref.read(customDateRangeProvider.notifier).state = picked;
                  ref.read(timeRangeProvider.notifier).state = TimeRange.custom;
                }
              } else {
                ref.read(timeRangeProvider.notifier).state = r;
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected ? AppColors.primaryColor : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _getRangeLabel(context, r),
                style: TextStyle(
                  color: isSelected ? Colors.white : AppColors.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  String _getRangeLabel(BuildContext context, TimeRange r) {
    switch (r) {
      case TimeRange.week: return context.l10n.weekly;
      case TimeRange.month: return context.l10n.monthly;
      case TimeRange.all: return context.l10n.allTime;
      case TimeRange.custom: return 'Custom';
    }
  }
}

class _RecentActivitySection extends ConsumerWidget {
  final DashboardData data;
  const _RecentActivitySection({required this.data});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(workspacePermissionsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(title: context.l10n.recentActivity, actionLabel: context.l10n.viewAll, onAction: () => context.push('/transactions')),
        const SizedBox(height: 16),
        if (data.transactions.isEmpty)
          _EmptyDashboardState(message: context.l10n.noTransactions, icon: PhosphorIcons.ghost())
        else
          ...data.transactions.take(5).map((tx) => _TransactionItem(
            tx: tx,
            currency: data.currency,
            onTap: RbacHelper.canEditTransactions(perms) ? () => showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.transparent,
              builder: (context) => TransactionModal(transaction: tx),
            ) : null,
          )),
      ],
    );
  }
}

class _GoalsSection extends StatelessWidget {
  final DashboardData data;
  const _GoalsSection({required this.data});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(title: context.l10n.savingsGoals, actionLabel: context.l10n.viewAll, onAction: () => context.push('/goals')),
        const SizedBox(height: 16),
        if (data.goals.isEmpty)
          _EmptyDashboardState(message: context.l10n.setFirstGoal, icon: PhosphorIcons.target())
        else
          ...data.goals.take(3).map((goal) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GoalCard(
              goal: goal,
              currency: data.currency,
              compact: true,
              onTap: () => context.push('/goals'),
            ),
          )),
      ],
    );
  }
}

/// Shown instead of the Quick Log input for view-only members — explains
/// why they can't log a transaction here, rather than the input just
/// silently disappearing.
class _ViewOnlyQuickLogBanner extends StatelessWidget {
  const _ViewOnlyQuickLogBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.warning.withOpacity(0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.warning.withOpacity(0.2)),
      ),
      child: Row(
        children: [
          Icon(PhosphorIcons.lock(), size: 16, color: AppColors.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              "You have view-only access here, so you can't log transactions.",
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted.withOpacity(0.9), fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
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
        Expanded(
          child: Text(title, 
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.textMain, letterSpacing: -0.3),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (onAction != null && actionLabel.isNotEmpty)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(50, 30), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            child: Text(actionLabel, style: const TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.bold, fontSize: 12)),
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
  final double projected;
  final String currency;
  final double income;
  final double expense;
  final bool showProjections;

  const _TotalBalanceCard({
    required this.balance,
    required this.projected,
    required this.currency,
    required this.income,
    required this.expense,
    required this.showProjections,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final range = ref.watch(timeRangeProvider);
    final isWeb = MediaQuery.of(context).size.width > 900;
    final diff = projected - balance;

    final balanceBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(context.l10n.netBalance.toUpperCase(),
                style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
            if (!isWeb)
              _TimeRangeDropdown(
                current: range,
                onChanged: (val) async {
                  if (val == TimeRange.custom) {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                      builder: (context, child) => Theme(
                        data: Theme.of(context).copyWith(
                          colorScheme: ColorScheme.dark(
                            primary: AppColors.primaryColor,
                            onPrimary: Colors.white,
                            surface: AppColors.surface,
                            onSurface: Colors.white,
                          ),
                        ),
                        child: child!,
                      ),
                    );
                    if (picked != null) {
                      ref.read(customDateRangeProvider.notifier).state = picked;
                      ref.read(timeRangeProvider.notifier).state = TimeRange.custom;
                    }
                  } else {
                    ref.read(timeRangeProvider.notifier).state = val;
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(Formatters.compactCurrency(balance, currencyCode: currency),
              style: AppTheme.amountStyle(
                color: Colors.white,
                fontSize: isWeb ? 52 : 36,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.2,
                height: 1.05,
              )),
        ),

        if (showProjections && diff.abs() > 0.01) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.05),
              borderRadius: BorderRadius.circular(10),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(PhosphorIcons.calendarCheck(), color: AppColors.primaryColor, size: 14),
                  const SizedBox(width: 8),
                  Text(
                    '${context.l10n.estEndOfMonth}: ${Formatters.compactCurrency(projected, currencyCode: currency)}',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.6),
                      fontSize: 11,
                      fontWeight: FontWeight.w600
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '(${diff > 0 ? '+' : ''}${Formatters.compactCurrency(diff)})',
                    style: TextStyle(
                      color: diff > 0 ? AppColors.success : AppColors.danger,
                      fontSize: 11,
                      fontWeight: FontWeight.w900
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );

    final incomeStat = _MiniStat(
      label: '${_rangeLabel(context, range).toUpperCase()} ${context.l10n.income.toUpperCase()}',
      amount: income, currency: currency, icon: PhosphorIcons.trendUp(), color: const Color(0xFF22C55E),
      large: isWeb,
    );
    final expenseStat = _MiniStat(
      label: '${_rangeLabel(context, range).toUpperCase()} ${context.l10n.spent.toUpperCase()}',
      amount: expense, currency: currency, icon: PhosphorIcons.trendDown(), color: const Color(0xFFEF4444),
      large: isWeb,
    );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: isWeb ? 40 : 24, vertical: isWeb ? 32 : 24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(isWeb ? 24 : 32),
        border: Border.all(color: Colors.white.withOpacity(0.05)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: isWeb
          ? Row(
              children: [
                Expanded(flex: 5, child: balanceBlock),
                Container(width: 1, height: 84, margin: const EdgeInsets.symmetric(horizontal: 32), color: Colors.white.withOpacity(0.08)),
                Expanded(flex: 2, child: incomeStat),
                Container(width: 1, height: 84, margin: const EdgeInsets.symmetric(horizontal: 32), color: Colors.white.withOpacity(0.08)),
                Expanded(flex: 2, child: expenseStat),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                balanceBlock,
                const SizedBox(height: 32),
                Row(
                  children: [
                    Expanded(child: incomeStat),
                    const SizedBox(width: 16),
                    Container(width: 1, height: 32, color: Colors.white.withOpacity(0.1)),
                    const SizedBox(width: 16),
                    Expanded(child: expenseStat),
                  ],
                ),
              ],
            ),
    );
  }

  String _rangeLabel(BuildContext context, TimeRange range) {
    switch (range) {
      case TimeRange.week: return context.l10n.weekly;
      case TimeRange.month: return context.l10n.monthly;
      case TimeRange.all: return context.l10n.total;
      case TimeRange.custom: return 'Custom';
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
            Text(_getLabel(context, current),
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
            const SizedBox(width: 4),
            Icon(PhosphorIcons.caretDown(), size: 12, color: Colors.white70),
          ],
        ),
      ),
      itemBuilder: (context) => [
        _buildItem(TimeRange.week, context.l10n.weekly),
        _buildItem(TimeRange.month, context.l10n.monthly),
        _buildItem(TimeRange.all, context.l10n.allTime),
        _buildItem(TimeRange.custom, 'Custom'),
      ],
    );
  }

  String _getLabel(BuildContext context, TimeRange range) {
    if (range == TimeRange.week) return context.l10n.weekly;
    if (range == TimeRange.month) return context.l10n.monthly;
    if (range == TimeRange.all) return context.l10n.allTime;
    return 'Custom';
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
  final bool large;

  const _MiniStat({
    required this.label,
    required this.amount,
    required this.currency,
    required this.icon,
    required this.color,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: EdgeInsets.all(large ? 10 : 0),
          decoration: large
              ? BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                )
              : null,
          child: Icon(icon, color: color, size: large ? 20 : 16),
        ),
        SizedBox(width: large ? 14 : 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, style: TextStyle(color: Colors.white60, fontSize: large ? 11 : 10, fontWeight: FontWeight.w900, letterSpacing: 1)),
              ),
              SizedBox(height: large ? 4 : 0),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(Formatters.compactCurrency(amount, currencyCode: currency),
                    style: AppTheme.amountStyle(
                      color: color, 
                      fontSize: large ? 24 : 16, 
                      fontWeight: FontWeight.w900,
                    )),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TransactionItem extends StatelessWidget {
  final Transaction tx;
  final String currency;
  final VoidCallback? onTap;
  const _TransactionItem({required this.tx, required this.currency, this.onTap});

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
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border.withOpacity(0.2)),
            ),
            child: Row(
              children: [
                Container(
                  width: 46, height: 46,
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    _getIcon(tx.icon, isIncome),
                    color: color,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        Formatters.transactionTitle(tx.note, tx.category),
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: AppColors.textMain, letterSpacing: -0.2),
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 5),
                      Builder(
                        builder: (context) {
                          final catColor = CategoryTypes.resolveColor(tx.category, categoryType: tx.categoryType);
                          return Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: catColor.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: catColor.withOpacity(0.3),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 5,
                                      height: 5,
                                      decoration: BoxDecoration(
                                        color: catColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 4.5),
                                    Text(
                                      tx.category,
                                      style: TextStyle(
                                        color: catColor,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(Formatters.dateShort(tx.date),
                                  style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w500)),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('${isIncome ? '+' : '-'}${Formatters.currency(tx.amount, currencyCode: currency)}',
                      style: AppTheme.amountStyle(
                        color: color,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      )),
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
