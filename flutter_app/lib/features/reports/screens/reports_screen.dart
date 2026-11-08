import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart' as cf;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/utils/error_handler.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/empty_state.dart';
import '../../transactions/models/transaction.dart' as model;
import '../../premium/open_paywall.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../transactions/providers/category_provider.dart';
import '../../transactions/models/category_type.dart';
import '../../goals/screens/goals_screen.dart';
import '../../loans/screens/loans_screen.dart';
import '../../../core/services/capability_service.dart';
import '../../../core/utils/l10n_ext.dart';

class ReportsFilter {
  final String timeRange;
  final String txType;
  final String category;
  final DateTimeRange? customRange;

  ReportsFilter({
    required this.timeRange,
    required this.txType,
    required this.category,
    this.customRange,
  });

  ReportsFilter copyWith({
    String? timeRange,
    String? txType,
    String? category,
    DateTimeRange? customRange,
  }) {
    return ReportsFilter(
      timeRange: timeRange ?? this.timeRange,
      txType: txType ?? this.txType,
      category: category ?? this.category,
      customRange: customRange ?? this.customRange,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReportsFilter &&
          runtimeType == other.runtimeType &&
          timeRange == other.timeRange &&
          txType == other.txType &&
          category == other.category &&
          customRange == other.customRange;

  @override
  int get hashCode => timeRange.hashCode ^ txType.hashCode ^ category.hashCode ^ customRange.hashCode;
}

final reportsFilterProvider = StateProvider<ReportsFilter>((ref) {
  return ReportsFilter(
    timeRange: 'This Month',
    txType: 'All Transactions',
    category: 'All Categories',
  );
});

Future<ReportsData> _emptyReportsData() async => ReportsData(
      totalIncome: 0, totalExpense: 0, transactions: [],
      monthlyData: {}, monthlyIncome: {}, categoryData: {},
      dailyData: {}, dailyIncome: {}, monthlyCategoryMap: {}, dailyTxns: {},
      categoryLabels: {},
    );

Future<ReportsData> _buildReportsData(Ref ref, String userId,
    {required int startTimeMs, required ReportsFilter filter}) async {
  final firestore = ref.read(firestoreServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  final catTypes = ref.read(categoryTypesProvider).valueOrNull ?? [];
  String _resolveCatKey(model.Transaction tx) {
    if (tx.categoryId != null) return tx.categoryId!;
    final match = catTypes.where((c) => c.name == tx.category).firstOrNull;
    return match?.id ?? tx.category;
  }

  cf.Query query = firestore.transactions.where('userId', isEqualTo: activeWorkspaceId);
  if (startTimeMs > 0) {
    query = query.where('date', isGreaterThanOrEqualTo: startTimeMs);
  }

  cf.QuerySnapshot snapshot;
  try {
    snapshot = await query.get().timeout(const Duration(seconds: 4));
  } catch (_) {
    snapshot = await query.get(const cf.GetOptions(source: cf.Source.cache));
  }

  var transactions = snapshot.docs
      .map((doc) => model.Transaction.fromMap((doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{}, doc.id))
      .toList();

  if (filter.timeRange == 'Custom' && filter.customRange != null) {
    final endMs = filter.customRange!.end.add(const Duration(days: 1)).millisecondsSinceEpoch;
    transactions = transactions.where((t) => t.date < endMs).toList();
  }

  if (filter.txType != 'All Transactions') {
    final type = filter.txType.toLowerCase();
    transactions = transactions.where((t) => t.type == type).toList();
  }

  if (filter.category != 'All Categories') {
    transactions = transactions.where((t) => t.category == filter.category).toList();
  }

  transactions.sort((a, b) => b.date.compareTo(a.date));

  double totalIncome = 0, totalExpense = 0;
  for (final tx in transactions) {
    if (tx.type == 'income') totalIncome += tx.amount;
    else totalExpense += tx.amount;
  }

  final monthlyData = <String, double>{};
  final monthlyIncome = <String, double>{};
  final monthlyCategoryMap = <String, Map<String, double>>{};

  for (final tx in transactions) {
    final date = DateTime.fromMillisecondsSinceEpoch(tx.date);
    final key = '${date.year}-${date.month.toString().padLeft(2, '0')}';
    if (tx.type == 'expense') {
      monthlyData.update(key, (v) => v + tx.amount, ifAbsent: () => tx.amount);
      monthlyCategoryMap.putIfAbsent(key, () => {});
      final catKey = _resolveCatKey(tx);
      monthlyCategoryMap[key]!.update(catKey, (v) => v + tx.amount, ifAbsent: () => tx.amount);
    } else {
      monthlyIncome.update(key, (v) => v + tx.amount, ifAbsent: () => tx.amount);
    }
  }

  final dailyData = <String, double>{};
  final dailyIncome = <String, double>{};
  final dailyTxns = <String, List<model.Transaction>>{};

  for (final tx in transactions) {
    final date = DateTime.fromMillisecondsSinceEpoch(tx.date);
    final key = DateFormat('yyyy-MM-dd').format(date);
    dailyTxns.putIfAbsent(key, () => []).add(tx);
    if (tx.type == 'expense') {
      dailyData.update(key, (v) => v + tx.amount, ifAbsent: () => tx.amount);
    } else {
      dailyIncome.update(key, (v) => v + tx.amount, ifAbsent: () => tx.amount);
    }
  }

  final categoryData = <String, double>{};
  final categoryLabels = <String, String>{};
  for (final tx in transactions.where((t) => t.type == 'expense')) {
    final key = _resolveCatKey(tx);
    categoryData.update(key, (v) => v + tx.amount, ifAbsent: () => tx.amount);
    categoryLabels[key] = tx.category;
  }

  return ReportsData(
    totalIncome: totalIncome,
    totalExpense: totalExpense,
    transactions: transactions,
    monthlyData: monthlyData,
    monthlyIncome: monthlyIncome,
    categoryData: categoryData,
    dailyData: dailyData,
    dailyIncome: dailyIncome,
    monthlyCategoryMap: monthlyCategoryMap,
    dailyTxns: dailyTxns,
    categoryLabels: categoryLabels,
  );
}

final reportsProvider = FutureProvider.family<ReportsData, String>((ref, userId) async {
  // EDGE CASE FIX: Wait for user sync
  final syncStatus = ref.watch(userSyncProvider);
  if (syncStatus.valueOrNull != true) return _emptyReportsData();

  final filter = ref.watch(reportsFilterProvider);
  final currentTime = DateTime.now();
  int startTimeMs = 0;

  // OPTIMIZATION: Only fetch what's needed for the filter
  if (filter.timeRange == 'This Week') {
    final startOfWeek = currentTime.subtract(Duration(days: currentTime.weekday - 1));
    startTimeMs = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day).millisecondsSinceEpoch;
  } else if (filter.timeRange == 'This Month') {
    startTimeMs = DateTime(currentTime.year, currentTime.month, 1).millisecondsSinceEpoch;
  } else if (filter.timeRange == 'This Year') {
    startTimeMs = DateTime(currentTime.year, 1, 1).millisecondsSinceEpoch;
  } else if (filter.timeRange == 'Custom' && filter.customRange != null) {
    startTimeMs = filter.customRange!.start.millisecondsSinceEpoch;
  }

  return _buildReportsData(ref, userId, startTimeMs: startTimeMs, filter: filter);
});

// Bar chart gets its own wider, independent window (6mo/1yr/2yr/all) so
// Calendar/Line don't pay for extra Firestore reads when Bar is never opened.
final barChartRangeProvider = StateProvider<String>((ref) => '6mo');

final barChartReportsProvider = FutureProvider.family<ReportsData, String>((ref, userId) async {
  final syncStatus = ref.watch(userSyncProvider);
  if (syncStatus.valueOrNull != true) return _emptyReportsData();

  final range = ref.watch(barChartRangeProvider);
  final filter = ref.watch(reportsFilterProvider);
  final currentTime = DateTime.now();

  int monthsBack;
  switch (range) {
    case '1yr':
      monthsBack = 11;
      break;
    case '2yr':
      monthsBack = 23;
      break;
    case 'all':
      monthsBack = -1;
      break;
    case '6mo':
    default:
      monthsBack = 5;
  }
  final startTimeMs = monthsBack < 0
      ? 0
      : DateTime(currentTime.year, currentTime.month - monthsBack, 1).millisecondsSinceEpoch;

  // Respect the txType/category filters, but never the timeRange/customRange
  // cutoff — that's what monthsBack above controls instead.
  return _buildReportsData(ref, userId,
      startTimeMs: startTimeMs,
      filter: ReportsFilter(
          timeRange: 'This Year', txType: filter.txType, category: filter.category));
});

class ReportsData {
  final double totalIncome;
  final double totalExpense;
  final List<model.Transaction> transactions;
  final Map<String, double> monthlyData;
  final Map<String, double> monthlyIncome;
  final Map<String, double> categoryData;
  final Map<String, double> dailyData;
  final Map<String, double> dailyIncome;
  final Map<String, Map<String, double>> monthlyCategoryMap;
  final Map<String, List<model.Transaction>> dailyTxns;
  final Map<String, String> categoryLabels;

  ReportsData({
    required this.totalIncome,
    required this.totalExpense,
    required this.transactions,
    required this.monthlyData,
    required this.monthlyIncome,
    required this.categoryData,
    required this.dailyData,
    required this.dailyIncome,
    required this.monthlyCategoryMap,
    required this.dailyTxns,
    required this.categoryLabels,
  });

  double get netSavings => totalIncome - totalExpense;
}

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  int _viewIndex = 1; 
  DateTime _calendarDate = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final reportsAsync = ref.watch(reportsProvider(user.uid));
    final data = reportsAsync.valueOrNull;
    final isLoading = reportsAsync.isLoading && data == null;
    final perms = ref.watch(workspacePermissionsProvider);
    final filter = ref.watch(reportsFilterProvider);
    final categoriesAsync = ref.watch(categoryTypesProvider);

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(context, data ?? _emptyData(), perms),
            _buildFilterRow(filter, categoriesAsync),
            const SizedBox(height: 16),
            _buildViewToggle(),
            Expanded(
              child: data == null && !isLoading
                  ? const Center(child: Text('Failed to load data'))
                  : _viewIndex == 0
                      ? _CalendarReport(data: data ?? _emptyData(), initialDate: _calendarDate, onDateChanged: (d) => setState(() => _calendarDate = d))
                      : _TrendReport(data: data ?? _emptyData(), userId: user.uid),
            ),
          ],
        ),
      ),
    );
  }

  ReportsData _emptyData() => ReportsData(
        totalIncome: 0,
        totalExpense: 0,
        transactions: [],
        monthlyData: {},
        monthlyIncome: {},
        categoryData: {},
        dailyData: {},
        dailyIncome: {},
        monthlyCategoryMap: {},
        dailyTxns: {},
        categoryLabels: {},
      );

  Widget _buildHeader(BuildContext context, ReportsData data, perms) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.l10n.reportsSubtitle,
                  style: const TextStyle(fontSize: 18, color: AppColors.white, fontWeight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Opacity(
            opacity: RbacHelper.canExportData(perms) ? 1.0 : 0.45,
            child: ElevatedButton.icon(
              onPressed: RbacHelper.canExportData(perms)
                  ? () => _showExportModal(context, data)
                  : () => RbacHelper.showNoPermissionSnackbar(context),
              icon: Icon(RbacHelper.canExportData(perms) ? PhosphorIcons.downloadSimple() : PhosphorIcons.lock(), size: 16),
              label: Text(context.l10n.export, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.goldenYellow,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                minimumSize: const Size(0, 36),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showExportModal(BuildContext context, ReportsData data) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ExportOptionsModal(data: data),
    );
  }

  Widget _buildFilterRow(ReportsFilter filter, AsyncValue<List<CategoryType>> categoriesAsync) {
    final List<String> categories = ['All Categories'];
    categoriesAsync.whenData((types) {
      categories.addAll(types.map((t) => t.name));
    });

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border.withOpacity(0.1)),
        ),
        child: Row(
          children: [
            Expanded(
              child: _buildFilterDropdown(
                'Time Range', 
                filter.timeRange == 'Custom' && filter.customRange != null
                    ? '${DateFormat('MM/dd').format(filter.customRange!.start)} - ${DateFormat('MM/dd').format(filter.customRange!.end)}'
                    : filter.timeRange, 
                ['This Week', 'This Month', 'This Year', 'Custom'],
                (v) async {
                  if (v == 'Custom') {
                    final picked = await showDateRangePicker(
                      context: context,
                      initialDateRange: filter.customRange,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                      builder: (context, child) => Theme(
                        data: Theme.of(context).copyWith(
                          colorScheme: const ColorScheme.dark(
                            primary: AppColors.primaryColor,
                            onPrimary: Colors.white,
                            surface: AppColors.surface,
                            onSurface: AppColors.textMain,
                          ),
                        ),
                        child: child!,
                      ),
                    );
                    if (picked != null) {
                      ref.read(reportsFilterProvider.notifier).state = filter.copyWith(timeRange: 'Custom', customRange: picked);
                    }
                  } else {
                    ref.read(reportsFilterProvider.notifier).state = filter.copyWith(timeRange: v);
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildFilterDropdown(
                'Type', 
                filter.txType, 
                ['All Transactions', 'Income', 'Expense'],
                (v) => ref.read(reportsFilterProvider.notifier).state = filter.copyWith(txType: v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildFilterDropdown(
                'Category', 
                filter.category, 
                categories,
                (v) => ref.read(reportsFilterProvider.notifier).state = filter.copyWith(category: v),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterDropdown(String label, String value, List<String> items, Function(String) onSelect) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted, letterSpacing: 0.5)),
        const SizedBox(height: 6),
        InkWell(
          onTap: () {
            if (items.contains('Custom')) {
               _showFilterOptions(context, label, items, value, (v) => onSelect(v));
            } else {
               _showFilterOptions(context, label, items, value, (v) => onSelect(v));
            }
          },
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.bgDeep,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border.withOpacity(0.2)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: Text(value, style: const TextStyle(color: AppColors.textMain, fontSize: 10, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis)),
                Icon(PhosphorIcons.caretDown(), size: 10, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showFilterOptions(BuildContext context, String title, List<String> items, String current, ValueChanged<String> onSelect) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Select $title', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.textMain)),
            const SizedBox(height: 16),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: items.map((item) {
                  final isSelected = item == current;
                  return ListTile(
                    title: Text(item, style: TextStyle(
                      color: isSelected ? AppColors.primaryColor : AppColors.textMain,
                      fontWeight: isSelected ? FontWeight.w900 : FontWeight.bold,
                    )),
                    trailing: isSelected ? Icon(PhosphorIcons.check(PhosphorIconsStyle.bold), color: AppColors.primaryColor, size: 20) : null,
                    onTap: () {
                      Navigator.pop(context);
                      onSelect(item);
                    },
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildViewToggle() {
    return Container(
      width: 180,
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          _ToggleBtn(
            label: context.l10n.calendar,
            isSelected: _viewIndex == 0,
            onTap: () => setState(() => _viewIndex = 0),
          ),
          _ToggleBtn(
            label: context.l10n.trends,
            isSelected: _viewIndex == 1,
            onTap: () => setState(() => _viewIndex = 1),
          ),
        ],
      ),
    );
  }
}

class _ExportOptionsModal extends ConsumerStatefulWidget {
  final ReportsData data;
  const _ExportOptionsModal({required this.data});

  @override
  ConsumerState<_ExportOptionsModal> createState() => _ExportOptionsModalState();
}

class _ExportOptionsModalState extends ConsumerState<_ExportOptionsModal> {
  String _format = 'PDF';
  String _range = 'This Month';
  DateTimeRange? _customExportRange;
  bool _includeProfile = true;
  bool _includeGoals = false;
  bool _includeLoans = false;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final categoryTypes = ref.watch(categoryTypesProvider).valueOrNull;
    final capability = ref.watch(capabilityProvider).valueOrNull;
    final isPro = capability?.canAccess(Feature.dataExport) ?? false;

    final goalsAsync = ref.watch(goalsStreamProvider(user?.uid ?? ''));
    final loansAsync = ref.watch(loansStreamProvider(user?.uid ?? ''));

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Export Report', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textMain)),
              SizedBox(
                width: 48,
                height: 48,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  onPressed: () => Navigator.pop(context), 
                  icon: Icon(PhosphorIcons.x()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _buildOptionLabel('Select Format'),
          _buildChipRow(['PDF', 'Excel', 'CSV'], _format, (v) => setState(() => _format = v)),
          const SizedBox(height: 16),
          _buildOptionLabel('Date Range'),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: AppColors.bgDeep,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border.withOpacity(0.3)),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _range.startsWith('Custom') ? 'Custom Range' : _range,
                isExpanded: true,
                dropdownColor: AppColors.surface,
                icon: Icon(PhosphorIcons.caretDown(), size: 16, color: AppColors.textMuted),
                items: ['This Month', 'Last 30 Days', 'Last 365 Days', 'Custom Range'].map((String value) {
                  return DropdownMenuItem<String>(
                    value: value,
                    child: Text(value == 'Custom Range' && _range.startsWith('Custom') ? _range : value,
                      style: const TextStyle(color: AppColors.textMain, fontSize: 13, fontWeight: FontWeight.w600)),
                  );
                }).toList(),
                onChanged: (String? newValue) async {
                  if (newValue == 'Custom Range') {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                      builder: (context, child) => Theme(
                        data: Theme.of(context).copyWith(
                          colorScheme: const ColorScheme.dark(
                            primary: AppColors.primaryColor,
                            onPrimary: Colors.white,
                            surface: AppColors.surface,
                            onSurface: AppColors.textMain,
                          ),
                        ),
                        child: child!,
                      ),
                    );
                    if (picked != null) {
                      setState(() {
                        _range = 'Custom (${DateFormat('MM/dd').format(picked.start)} - ${DateFormat('MM/dd').format(picked.end)})';
                        _customExportRange = picked;
                      });
                    }
                  } else if (newValue != null) {
                    setState(() => _range = newValue);
                  }
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Include My Details', style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold, fontSize: 13)),
            subtitle: const Text('Name and Email only', style: TextStyle(fontSize: 10)),
            value: _includeProfile,
            onChanged: (v) => setState(() => _includeProfile = v),
            activeColor: AppColors.primaryColor,
          ),
          _buildPremiumExportOption(
            title: 'Include Savings Goals',
            subtitle: 'Add all active goals to report',
            value: _includeGoals,
            isLocked: !isPro,
            onChanged: (v) => setState(() => _includeGoals = v),
          ),
          _buildPremiumExportOption(
            title: 'Include Loans & EMI',
            subtitle: 'Add debt summary to report',
            value: _includeLoans,
            isLocked: !isPro,
            onChanged: (v) => setState(() => _includeLoans = v),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: () async {
              try {
                final currentFilter = ref.read(reportsFilterProvider);
                final List<model.Transaction> exportFiltered = _filterTransactions();
                final profileInfo = _includeProfile ? {
                  'name': user?.displayName ?? 'Anonymous',
                  'email': user?.email ?? 'N/A',
                } : null;

                final exportService = ref.read(exportServiceProvider);
                final reportTitle = currentFilter.timeRange == 'Custom' && currentFilter.customRange != null
                    ? 'Financial Report (${DateFormat('MMM dd').format(currentFilter.customRange!.start)} - ${DateFormat('MMM dd').format(currentFilter.customRange!.end)})'
                    : 'Financial Report ($_range)';

                if (_format == 'PDF') {
                  await exportService.generateTransactionsReport(
                    exportFiltered, 
                    reportTitle,
                    profileInfo: profileInfo,
                    categoryTypes: categoryTypes ?? [],
                    goals: _includeGoals ? (goalsAsync.valueOrNull ?? []) : null,
                    loans: _includeLoans ? (loansAsync.valueOrNull ?? []) : null,
                  );
                } else if (_format == 'Excel') {
                  await exportService.exportToExcel(exportFiltered);
                } else {
                  await exportService.exportToCsv(exportFiltered);
                }
                if (mounted) Navigator.pop(context);
              } catch (e) {
                debugPrint('Export error: $e');
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Export failed. Please try again.'), backgroundColor: AppColors.danger),
                  );
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryColor,
              minimumSize: const Size(double.infinity, 52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: Text('Download $_format', style: const TextStyle(fontWeight: FontWeight.w900)),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildOptionLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.5)),
    );
  }

  Widget _buildChipRow(List<String> items, String current, ValueChanged<String> onSelected) {
    return Wrap(
      spacing: 8,
      children: items.map((item) => ChoiceChip(
        label: Text(item, style: TextStyle(color: current == item ? Colors.white : AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.bold)),
        selected: current == item,
        onSelected: (selected) {
          if (selected) onSelected(item);
        },
        selectedColor: AppColors.primaryColor,
        backgroundColor: AppColors.bgDeep,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: current == item ? AppColors.primaryColor : AppColors.border.withOpacity(0.3)),
      )).toList(),
    );
  }

  Widget _buildPremiumExportOption({
    required String title,
    required String subtitle,
    required bool value,
    required bool isLocked,
    required ValueChanged<bool> onChanged,
  }) {
    return Opacity(
      opacity: isLocked ? 0.6 : 1.0,
      child: SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Row(
          children: [
            Text(title, style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold, fontSize: 13)),
            if (isLocked) ...[
              const SizedBox(width: 8),
              Icon(PhosphorIcons.lock(PhosphorIconsStyle.fill), size: 12, color: Colors.orange),
            ],
          ],
        ),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 10)),
        value: value && !isLocked,
        onChanged: isLocked ? (v) => openPaywall(context) : onChanged,
        activeColor: AppColors.primaryColor,
      ),
    );
  }

  List<model.Transaction> _filterTransactions() {
    final now = DateTime.now();
    DateTime threshold;
    DateTime? endThreshold;

    if (_range.startsWith('Custom') && _customExportRange != null) {
      threshold = _customExportRange!.start;
      endThreshold = _customExportRange!.end.add(const Duration(days: 1));
    } else if (_range == 'This Month') {
      threshold = DateTime(now.year, now.month, 1);
    } else if (_range == 'Last 30 Days') {
      threshold = now.subtract(const Duration(days: 30));
    } else if (_range == 'Last 365 Days') {
      threshold = now.subtract(const Duration(days: 365));
    } else {
      threshold = DateTime(now.year, 1, 1);
    }

    return widget.data.transactions.where((t) {
      final date = DateTime.fromMillisecondsSinceEpoch(t.date);
      bool isAfter = date.isAfter(threshold);
      bool isBefore = endThreshold == null || date.isBefore(endThreshold);
      return isAfter && isBefore;
    }).toList();
  }
}

class _ToggleBtn extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  const _ToggleBtn({required this.label, required this.isSelected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primaryColor : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Center(
            child: Text(label, style: TextStyle(
              color: isSelected ? Colors.white : AppColors.textMuted,
              fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
              fontSize: 12,
            )),
          ),
        ),
      ),
    );
  }
}

class _TrendReport extends ConsumerStatefulWidget {
  final ReportsData data;
  final String userId;
  const _TrendReport({required this.data, required this.userId});

  @override
  ConsumerState<_TrendReport> createState() => _TrendReportState();
}

class _TrendReportState extends ConsumerState<_TrendReport> {
  String _chartType = 'Bar';

  /// Resolve display name for a category key (id or legacy name).
  String _catLabel(String key, List<CategoryType> types) {
    final cat = types.where((t) => t.id == key).firstOrNull;
    if (cat != null) return cat.name;
    final label = widget.data.categoryLabels[key] ?? key;
    // If no category type exists with this id or name, it was deleted
    if (key != label &&
        types.where((t) => t.name == label).isEmpty &&
        types.where((t) => t.name == key).isEmpty) {
      return '$label (Deleted)';
    }
    return label;
  }

  /// Resolve color for a category key (id or legacy name).
  Color _catColor(String key, List<CategoryType> types) {
    final cat = types.where((t) => t.id == key).firstOrNull;
    if (cat != null) {
      try { return Color(int.parse(cat.color.replaceAll('#', '0xFF'))); } catch (_) {}
    }
    final existing = types.where((t) => t.name == key).firstOrNull;
    if (existing != null) {
      try { return Color(int.parse(existing.color.replaceAll('#', '0xFF'))); } catch (_) {}
    }
    return AppColors.primaryColor;
  }

  @override
  Widget build(BuildContext context) {
    final categoryTypes = ref.watch(categoryTypesProvider).valueOrNull ?? [];

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        _buildSummaryRow(),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border.withOpacity(0.1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(PhosphorIcons.chartBar(PhosphorIconsStyle.bold), color: AppColors.primaryColor, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(context.l10n.spendingAnalysis,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.textMain)),
                  ),
                  const SizedBox(width: 8),
                  _buildChartToggle(),
                ],
              ),
              const SizedBox(height: 32),
              _chartType == 'Line' ? _buildLineChart() : _buildBarSection(categoryTypes),
            ],
          ),
        ),
        const SizedBox(height: 40),
      ],
    );
  }

  Widget _buildSummaryRow() {
    return Row(
      children: [
        _SmallSummaryCard(label: context.l10n.income.toUpperCase(), value: widget.data.totalIncome, color: AppColors.income),
        const SizedBox(width: 12),
        _SmallSummaryCard(label: context.l10n.expense.toUpperCase(), value: widget.data.totalExpense, color: AppColors.expense),
        const SizedBox(width: 12),
        _SmallSummaryCard(label: context.l10n.savings.toUpperCase(), value: widget.data.netSavings, color: AppColors.success),
      ],
    );
  }

  Widget _buildChartToggle() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.bgDeep, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          _buildToggleOption('Line'),
          _buildToggleOption('Bar'),
        ],
      ),
    );
  }

  Widget _buildToggleOption(String label) {
    final isSelected = _chartType == label;
    return GestureDetector(
      onTap: () => setState(() => _chartType = label),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: isSelected ? AppColors.surface : Colors.transparent, borderRadius: BorderRadius.circular(8)),
        child: Text(label, style: TextStyle(color: isSelected ? AppColors.textMain : AppColors.textMuted, fontWeight: FontWeight.w900, fontSize: 11)),
      ),
    );
  }

  Widget _buildBarSection(List<CategoryType> catTypes) {
    final barAsync = ref.watch(barChartReportsProvider(widget.userId));
    return barAsync.when(
      data: (data) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildRangeSelector(),
          const SizedBox(height: 16),
          _buildStackedBarChart(data, catTypes),
          const SizedBox(height: 24),
          _buildLegend(data, catTypes),
        ],
      ),
      loading: () => const SizedBox(height: 280, child: Center(child: CircularProgressIndicator())),
      error: (_, __) => const SizedBox(height: 280, child: Center(child: Text('Failed to load'))),
    );
  }

  Widget _buildRangeSelector() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        _buildRangeOption('6mo', '6M'),
        const SizedBox(width: 6),
        _buildRangeOption('1yr', '1Y'),
        const SizedBox(width: 6),
        _buildRangeOption('2yr', '2Y'),
        const SizedBox(width: 6),
        _buildRangeOption('all', 'All'),
      ],
    );
  }

  Widget _buildRangeOption(String value, String label) {
    final range = ref.watch(barChartRangeProvider);
    final isSelected = range == value;
    return GestureDetector(
      onTap: () => ref.read(barChartRangeProvider.notifier).state = value,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryColor.withOpacity(0.15) : AppColors.bgDeep,
          borderRadius: BorderRadius.circular(100),
        ),
        child: Text(label,
            style: TextStyle(
                color: isSelected ? AppColors.primaryColor : AppColors.textMuted,
                fontWeight: FontWeight.w800,
                fontSize: 10)),
      ),
    );
  }

  double _barWidthForCount(int n) {
    if (n <= 6) return 28;
    if (n <= 12) return 18;
    if (n <= 24) return 10;
    return 6;
  }

  Widget _buildLineChart() {
    final sortedKeys = widget.data.dailyData.keys.toList()..sort();
    if (sortedKeys.isEmpty) return const SizedBox(height: 200, child: Center(child: Text('No trends available')));

    final chartData = sortedKeys.map((k) => _ChartPoint(
      y: widget.data.dailyData[k] ?? 0,
      label: DateFormat('d MMM').format(DateTime.parse(k)),
      fullDate: k
    )).toList();

    final maxY = chartData.map((e) => e.y).reduce((a, b) => a > b ? a : b) * 1.2;

    return SizedBox(
      height: 220,
      child: LineChart(
        LineChartData(
          minY: 0,
          gridData: const FlGridData(show: false),
          titlesData: FlTitlesData(
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: maxY > 0 ? maxY / 3 : 100,
                reservedSize: 40,
                getTitlesWidget: (v, m) => Text(Formatters.compactCurrency(v), style: const TextStyle(color: AppColors.textMuted, fontSize: 8, fontWeight: FontWeight.bold)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: (chartData.length / 5).clamp(1, 100).toDouble(),
                getTitlesWidget: (v, m) {
                  int idx = v.toInt();
                  if (idx >= 0 && idx < chartData.length) {
                    return Padding(padding: const EdgeInsets.only(top: 8), child: Text(chartData[idx].label, style: const TextStyle(color: AppColors.textMuted, fontSize: 9)));
                  }
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
          borderData: FlBorderData(show: false),
          lineBarsData: [
            LineChartBarData(
              spots: chartData.asMap().entries.map((e) => FlSpot(e.key.toDouble(), e.value.y)).toList(),
              isCurved: true,
              preventCurveOverShooting: true,
              color: AppColors.primaryColor,
              barWidth: 3,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(show: true, color: AppColors.primaryColor.withOpacity(0.1)),
            ),
          ],
          lineTouchData: LineTouchData(
            touchCallback: (event, response) {
              if (event is FlTapUpEvent && response?.lineBarSpots != null) {
                final date = chartData[response!.lineBarSpots!.first.spotIndex].fullDate;
                _showDayDetails(date);
              }
            },
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => AppColors.surface,
              getTooltipItems: (spots) => spots.map((s) => LineTooltipItem(Formatters.currency(s.y), const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold))).toList(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStackedBarChart(ReportsData data, List<CategoryType> catTypes) {
    final sortedMonths = data.monthlyCategoryMap.keys.toList()..sort();
    if (sortedMonths.isEmpty) return const SizedBox(height: 200, child: Center(child: Text('Add transactions to see analysis')));
    final barWidth = _barWidthForCount(sortedMonths.length);

    return SizedBox(
      height: 250,
      child: BarChart(
        BarChartData(
          alignment: BarChartAlignment.spaceAround,
          maxY: data.monthlyData.values.isEmpty ? 100 : data.monthlyData.values.reduce((a, b) => a > b ? a : b) * 1.2,
          barTouchData: BarTouchData(
            touchCallback: (event, response) {
              if (event is FlTapUpEvent && response?.spot != null) {
                final monthKey = sortedMonths[response!.spot!.touchedBarGroupIndex];
                 _showMonthDetails(monthKey, data);
              }
            },
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => AppColors.surface,
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                final month = sortedMonths[groupIndex];
                final monthName = _getMonthName(month.split('-')[1]);
                final year = month.split('-')[0];
                return BarTooltipItem('$monthName $year\n${Formatters.currency(rod.toY)}', const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold));
              }
            ),
          ),
          titlesData: FlTitlesData(
            show: true,
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (v, m) {
                  int idx = v.toInt();
                  if (idx >= 0 && idx < sortedMonths.length) {
                    final month = sortedMonths[idx].split('-')[1];
                    return Padding(padding: const EdgeInsets.only(top: 8), child: Text(_getMonthName(month), style: const TextStyle(color: AppColors.textMuted, fontSize: 9, fontWeight: FontWeight.bold)));
                  }
                  return const SizedBox.shrink();
                },
              ),
            ),
            leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          borderData: FlBorderData(show: false),
          gridData: const FlGridData(show: false),
          barGroups: sortedMonths.asMap().entries.map((e) {
            final monthKey = e.value;
            final catMap = data.monthlyCategoryMap[monthKey] ?? {};
            
            double currentY = 0;
            final List<BarChartRodStackItem> stacks = [];
            
            catMap.forEach((cat, amt) {
              final color = _catColor(cat, catTypes);
              stacks.add(BarChartRodStackItem(currentY, currentY + amt, color));
              currentY += amt;
            });

            return BarChartGroupData(
              x: e.key,
              barRods: [
                BarChartRodData(
                  toY: currentY,
                  width: barWidth,
                  borderRadius: BorderRadius.circular(4),
                  rodStackItems: stacks,
                )
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildLegend(ReportsData data, List<CategoryType> catTypes) {
    final activeCats = data.categoryData.keys.toList();
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      children: activeCats.map((cat) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: _catColor(cat, catTypes), shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(_catLabel(cat, catTypes), style: const TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w600)),
        ],
      )).toList(),
    );
  }

  String _getMonthName(String m) {
    const names = {'01':'Jan', '02':'Feb', '03':'Mar', '04':'Apr', '05':'May', '06':'Jun', '07':'Jul', '08':'Aug', '09':'Sep', '10':'Oct', '11':'Nov', '12':'Dec'};
    return names[m] ?? m;
  }

  void _showDayDetails(String date) {
    final txns = widget.data.dailyTxns[date] ?? [];
    if (txns.isEmpty) return;
    _showTxModal(DateFormat('MMM dd, yyyy').format(DateTime.parse(date)), txns);
  }

  void _showMonthDetails(String monthKey, ReportsData data) {
    final txns = data.transactions.where((t) {
      final d = DateTime.fromMillisecondsSinceEpoch(t.date);
      return '${d.year}-${d.month.toString().padLeft(2, '0')}' == monthKey;
    }).toList();
    _showTxModal(DateFormat('MMMM yyyy').format(DateTime.parse('$monthKey-01')), txns);
  }

  void _showTxModal(String title, List<model.Transaction> txns) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.textMain)),
                SizedBox(
                  width: 48,
                  height: 48,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.pop(context), 
                    icon: Icon(PhosphorIcons.x()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Flexible(child: ListView.builder(shrinkWrap: true, itemCount: txns.length, itemBuilder: (context, idx) => _TransactionItem(tx: txns[idx]))),
          ],
        ),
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
    final isWeb = MediaQuery.of(context).size.width > 900;
    final firstDay = DateTime(initialDate.year, initialDate.month, 1);
    final lastDay = DateTime(initialDate.year, initialDate.month + 1, 0);
    final prevMonthLastDay = DateTime(initialDate.year, initialDate.month, 0);

    final startingWeekday = firstDay.weekday % 7;
    final List<DateTime> calendarDays = [];
    for (int i = startingWeekday - 1; i >= 0; i--) {
      calendarDays.add(DateTime(prevMonthLastDay.year, prevMonthLastDay.month, prevMonthLastDay.day - i));
    }
    for (int i = 1; i <= lastDay.day; i++) {
      calendarDays.add(DateTime(initialDate.year, initialDate.month, i));
    }
    // Optimize grid rows: use 35 cells (5 weeks) if the month fits, otherwise 42 cells (6 weeks)
    final totalCells = calendarDays.length <= 35 ? 35 : 42;
    final remaining = totalCells - calendarDays.length;
    for (int i = 1; i <= remaining; i++) {
      calendarDays.add(DateTime(initialDate.year, initialDate.month + 1, i));
    }

    final today = DateTime.now();

    return Column(
      children: [
        _buildCalendarHeader(),
        _buildWeekdayHeader(isWeb),
        _buildCalendarSummary(),
        const SizedBox(height: 6),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              childAspectRatio: isWeb ? 1.45 : (totalCells == 35 ? 0.95 : 0.84),
              mainAxisSpacing: 5,
              crossAxisSpacing: 5,
            ),
            itemCount: totalCells,
            itemBuilder: (context, index) {
              final day = calendarDays[index];
              final isCurrentMonth = day.month == initialDate.month;
              final isToday = day.year == today.year && day.month == today.month && day.day == today.day;
              final dayKey = DateFormat('yyyy-MM-dd').format(day);
              final dayTxns = data.dailyTxns[dayKey] ?? [];
              final hasActivity = dayTxns.isNotEmpty;

              double dInc = 0, dExp = 0;
              for (final tx in dayTxns) {
                if (tx.type == 'income') {
                  dInc += tx.amount;
                } else {
                  dExp += tx.amount;
                }
              }

              return InkWell(
                onTap: dayTxns.isEmpty ? null : () => _showDayBreakdown(context, day, dayTxns),
                borderRadius: BorderRadius.circular(10),
                hoverColor: AppColors.primaryColor.withOpacity(0.08),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: isCurrentMonth
                        ? (hasActivity ? AppColors.bgElevated.withOpacity(0.7) : AppColors.surface)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isToday
                          ? AppColors.primaryColor
                          : AppColors.border.withOpacity(isCurrentMonth ? 0.2 : 0.05),
                      width: isToday ? 2.0 : 1.0,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: isWeb ? 26 : 22,
                        height: isWeb ? 26 : 22,
                        alignment: Alignment.center,
                        decoration: isToday
                            ? const BoxDecoration(color: AppColors.primaryColor, shape: BoxShape.circle)
                            : null,
                        child: Text(
                          '${day.day}',
                          style: TextStyle(
                            fontSize: isWeb ? 13 : 12,
                            fontWeight: FontWeight.w800,
                            color: isToday
                                ? Colors.white
                                : (isCurrentMonth ? AppColors.textMain : AppColors.textMuted.withOpacity(0.35)),
                          ),
                        ),
                      ),
                      const Spacer(),
                      // The grid pins every cell to a fixed aspect ratio, so a
                      // cell has a hard height budget. A day with BOTH an
                      // income and an expense tag stacks two of them under the
                      // day number, and on a narrow phone that is already a
                      // few pixels more than the budget — more again at a
                      // large system font scale. Unconstrained, that is a
                      // RenderFlex overflow on a screen people use every day.
                      // Scaling down keeps both tags readable and visible
                      // instead of clipping them.
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.bottomLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 200),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (dInc > 0)
                                  _MiniTag(
                                    label: '+${Formatters.compactCurrency(dInc)}',
                                    color: AppColors.income,
                                    large: isWeb,
                                  ),
                                if (dInc > 0 && dExp > 0)
                                  const SizedBox(height: 2),
                                if (dExp > 0)
                                  _MiniTag(
                                    label: '-${Formatters.compactCurrency(dExp)}',
                                    color: AppColors.expense,
                                    large: isWeb,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: Icon(PhosphorIcons.caretLeft(PhosphorIconsStyle.bold), size: 22, color: AppColors.textMain),
            onPressed: () => onDateChanged(DateTime(initialDate.year, initialDate.month - 1)),
          ),
          Builder(
            builder: (context) => Text(
              DateFormat('MMMM yyyy', Localizations.localeOf(context).toString()).format(initialDate),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: AppColors.textMain, letterSpacing: -0.3),
            ),
          ),
          IconButton(
            icon: Icon(PhosphorIcons.caretRight(PhosphorIconsStyle.bold), size: 22, color: AppColors.textMain),
            onPressed: () => onDateChanged(DateTime(initialDate.year, initialDate.month + 1)),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekdayHeader(bool isWeb) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
            .map(
              (d) => Expanded(
                child: Center(
                  child: Text(
                    d.toUpperCase(),
                    style: TextStyle(
                      fontSize: isWeb ? 13 : 11.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _buildCalendarSummary() {
    // Correctly calculate for the month currently displayed on the calendar
    final monthKey = '${initialDate.year}-${initialDate.month.toString().padLeft(2, '0')}-';
    double incThisMonth = 0, expThisMonth = 0;
    data.dailyData.forEach((key, val) {
      if (key.startsWith(monthKey)) expThisMonth += val;
    });
    data.dailyIncome.forEach((key, val) {
      if (key.startsWith(monthKey)) incThisMonth += val;
    });

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: _MiniSummary(label: 'Income', value: incThisMonth, color: AppColors.income),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _MiniSummary(label: 'Expense', value: expThisMonth, color: AppColors.expense),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _MiniSummary(label: 'Net Savings', value: incThisMonth - expThisMonth, color: (incThisMonth - expThisMonth) >= 0 ? AppColors.success : AppColors.expense),
          ),
        ],
      ),
    );
  }

  void _showDayBreakdown(BuildContext context, DateTime day, List<model.Transaction> txns) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(DateFormat('EEEE, MMM dd').format(day), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.textMain)),
            const SizedBox(height: 16),
            Flexible(child: ListView.builder(shrinkWrap: true, itemCount: txns.length, itemBuilder: (context, idx) => _TransactionItem(tx: txns[idx]))),
          ],
        ),
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  final String label;
  final Color color;
  final bool large;
  const _MiniTag({required this.label, required this.color, this.large = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: large ? 6 : 4, vertical: large ? 2.5 : 1.5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.18),
        borderRadius: BorderRadius.circular(large ? 6 : 4),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: large ? 12 : 10.5,
          color: color,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
      ),
    );
  }
}

class _MiniSummary extends StatelessWidget {
  final String label;
  final double value;
  final Color color;
  const _MiniSummary({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withOpacity(0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textMuted,
                    letterSpacing: 0.5,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Formatters.compactCurrency(value),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SmallSummaryCard extends StatelessWidget {
  final String label;
  final double value;
  final Color color;
  const _SmallSummaryCard({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border.withOpacity(0.1))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: 0.5)),
            const SizedBox(height: 4),
            FittedBox(fit: BoxFit.scaleDown, child: Text(Formatters.compactCurrency(value), style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w900))),
          ],
        ),
      ),
    );
  }
}

class _ChartPoint {
  final double y;
  final String label;
  final String fullDate;
  _ChartPoint({required this.y, required this.label, required this.fullDate});
}

class _TransactionItem extends StatelessWidget {
  final model.Transaction tx;
  const _TransactionItem({required this.tx});

  @override
  Widget build(BuildContext context) {
    final isInc = tx.type == 'income';
    final col = isInc ? AppColors.income : AppColors.expense;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.bgDeep, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: col.withOpacity(0.1), shape: BoxShape.circle),
            child: Icon(isInc ? PhosphorIcons.trendUp() : PhosphorIcons.trendDown(), color: col, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tx.note.isNotEmpty ? tx.note : tx.category, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textMain, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(tx.category, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
          ])),
          const SizedBox(width: 8),
          Text('${isInc ? '+' : '-'}${Formatters.currency(tx.amount)}', style: TextStyle(fontWeight: FontWeight.w900, color: col, fontSize: 13)),
        ],
      ),
    );
  }
}
