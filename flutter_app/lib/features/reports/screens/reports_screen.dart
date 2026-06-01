import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';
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
import '../../transactions/providers/category_provider.dart';
import '../../transactions/models/category_type.dart';

class ReportsFilter {
  final String timeRange;
  final String txType;
  final String category;

  ReportsFilter({
    required this.timeRange,
    required this.txType,
    required this.category,
  });

  ReportsFilter copyWith({
    String? timeRange,
    String? txType,
    String? category,
  }) {
    return ReportsFilter(
      timeRange: timeRange ?? this.timeRange,
      txType: txType ?? this.txType,
      category: category ?? this.category,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReportsFilter &&
          runtimeType == other.runtimeType &&
          timeRange == other.timeRange &&
          txType == other.txType &&
          category == other.category;

  @override
  int get hashCode => timeRange.hashCode ^ txType.hashCode ^ category.hashCode;
}

final reportsFilterProvider = StateProvider<ReportsFilter>((ref) {
  return ReportsFilter(
    timeRange: 'This Month',
    txType: 'All Transactions',
    category: 'All Categories',
  );
});

final reportsProvider = FutureProvider.family<ReportsData, String>((ref, userId) async {
  final firestore = ref.read(firestoreServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  final filter = ref.watch(reportsFilterProvider);
  
  final snapshot = await firestore.transactions
      .where('userId', isEqualTo: activeWorkspaceId)
      .get();

  var transactions = snapshot.docs
      .map((doc) => Transaction.fromMap(doc.data() as Map<String, dynamic>, doc.id))
      .toList();
  
  final now = DateTime.now();

  // Apply Time Range Filter
  DateTime? startDate;
  if (filter.timeRange == 'This Week') {
    startDate = now.subtract(Duration(days: now.weekday % 7));
  } else if (filter.timeRange == 'This Month') {
    startDate = DateTime(now.year, now.month, 1);
  } else if (filter.timeRange == 'This Year') {
    startDate = DateTime(now.year, 1, 1);
  }

  if (startDate != null) {
    final startMs = startDate.millisecondsSinceEpoch;
    transactions = transactions.where((t) => t.date >= startMs).toList();
  }

  // Apply Type Filter
  if (filter.txType != 'All Transactions') {
    final type = filter.txType.toLowerCase();
    transactions = transactions.where((t) => t.type == type).toList();
  }

  // Apply Category Filter
  if (filter.category != 'All Categories') {
    transactions = transactions.where((t) => t.category == filter.category).toList();
  }

  transactions.sort((a, b) => b.date.compareTo(a.date));

  double totalIncome = 0, totalExpense = 0;
  for (final tx in transactions) {
    if (tx.type == 'income') totalIncome += tx.amount;
    else totalExpense += tx.amount;
  }

  // Monthly breakdown (always for the current year or filtered range)
  final monthlyData = <String, double>{};
  final monthlyIncome = <String, double>{};
  for (final tx in transactions) {
    final date = DateTime.fromMillisecondsSinceEpoch(tx.date);
    final key = '${date.year}-${date.month.toString().padLeft(2, '0')}';
    if (tx.type == 'expense') {
      monthlyData.update(key, (v) => v + tx.amount, ifAbsent: () => tx.amount);
    } else {
      monthlyIncome.update(key, (v) => v + tx.amount, ifAbsent: () => tx.amount);
    }
  }

  // Daily breakdown for trend (last 30 days of data within the filtered set)
  final dailyData = <String, double>{};
  final dailyIncome = <String, double>{};
  for (final tx in transactions) {
    final date = DateTime.fromMillisecondsSinceEpoch(tx.date);
    final key = DateFormat('yyyy-MM-dd').format(date);
    if (tx.type == 'expense') {
      dailyData.update(key, (v) => v + tx.amount, ifAbsent: () => tx.amount);
    } else {
      dailyIncome.update(key, (v) => v + tx.amount, ifAbsent: () => tx.amount);
    }
  }

  final categoryData = <String, double>{};
  for (final tx in transactions.where((t) => t.type == 'expense')) {
    categoryData.update(tx.category, (v) => v + tx.amount, ifAbsent: () => tx.amount);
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
  );
});

class ReportsData {
  final double totalIncome;
  final double totalExpense;
  final List<Transaction> transactions;
  final Map<String, double> monthlyData;
  final Map<String, double> monthlyIncome;
  final Map<String, double> categoryData;
  final Map<String, double> dailyData;
  final Map<String, double> dailyIncome;

  ReportsData({
    required this.totalIncome,
    required this.totalExpense,
    required this.transactions,
    required this.monthlyData,
    required this.monthlyIncome,
    required this.categoryData,
    required this.dailyData,
    required this.dailyIncome,
  });

  double get netSavings => totalIncome - totalExpense;
}

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  int _viewIndex = 1; // 0: Calendar, 1: Trend
  DateTime _calendarDate = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const LoadingWidget();

    final reportsAsync = ref.watch(reportsProvider(user.uid));
    final perms = ref.watch(workspacePermissionsProvider);
    final filter = ref.watch(reportsFilterProvider);
    final categoriesAsync = ref.watch(categoryTypesProvider);

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: SafeArea(
        child: reportsAsync.when(
          loading: () => const LoadingWidget(message: 'Analyzing your trends...'),
          error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: AppColors.danger))),
          data: (data) => Column(
            children: [
              _buildHeader(context, data, perms),
              _buildFilterRow(filter, categoriesAsync),
              const SizedBox(height: 16),
              _buildViewToggle(),
              Expanded(
                child: _viewIndex == 0 
                    ? _CalendarReport(data: data, initialDate: _calendarDate, onDateChanged: (d) => setState(() => _calendarDate = d))
                    : _TrendReport(data: data),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, ReportsData data, perms) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Reports', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.textMain)),
                Text('Your financial insights at a glance', 
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted.withOpacity(0.7)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (RbacHelper.canExportData(perms))
            ElevatedButton.icon(
              onPressed: () => _showExportModal(context, data),
              icon: Icon(PhosphorIcons.downloadSimple(), size: 16),
              label: const Text('Export', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFD60A),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
                filter.timeRange, 
                ['This Week', 'This Month', 'This Year'],
                (v) => ref.read(reportsFilterProvider.notifier).state = filter.copyWith(timeRange: v),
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

  Widget _buildFilterDropdown(String label, String value, List<String> items, ValueChanged<String> onSelect) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted, letterSpacing: 0.5)),
        const SizedBox(height: 6),
        InkWell(
          onTap: () => _showFilterOptions(context, label, items, value, onSelect),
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
                Flexible(child: Text(value, style: const TextStyle(color: AppColors.textMain, fontSize: 11, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis)),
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
                      onSelect(item);
                      Navigator.pop(context);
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
            label: 'Calendar', 
            isSelected: _viewIndex == 0, 
            onTap: () => setState(() => _viewIndex = 0),
          ),
          _ToggleBtn(
            label: 'Trend', 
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
  String _range = 'Last 30 Days';
  String _type = 'All';
  bool _includeProfile = true;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final activeWs = ref.watch(activeWorkspaceProvider);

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
              const Text('Export Options', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textMain)),
              IconButton(onPressed: () => Navigator.pop(context), icon: Icon(PhosphorIcons.x())),
            ],
          ),
          const SizedBox(height: 24),
          _buildOptionLabel('Date Range'),
          _buildChipRow(['Last 7 Days', 'Last 30 Days', 'This Year'], _range, (v) => setState(() => _range = v)),
          const SizedBox(height: 20),
          _buildOptionLabel('Transaction Type'),
          _buildChipRow(['All', 'Income', 'Expense'], _type, (v) => setState(() => _type = v)),
          const SizedBox(height: 20),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Include Profile Details', style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold, fontSize: 14)),
            subtitle: const Text('Name, Email, and Workspace Name', style: TextStyle(fontSize: 11)),
            value: _includeProfile,
            onChanged: (v) => setState(() => _includeProfile = v),
            activeColor: AppColors.primaryColor,
          ),
          const SizedBox(height: 32),
          ElevatedButton(
            onPressed: () {
              final List<Transaction> filtered = _filterTransactions();
              final profileInfo = _includeProfile ? {
                'name': user?.displayName ?? 'Anonymous',
                'email': user?.email ?? 'N/A',
                'workspace': activeWs ?? 'Personal',
              } : null;

              ref.read(pdfServiceProvider).generateTransactionsReport(
                filtered, 
                '$_range Financial Report',
                profileInfo: profileInfo,
              );
              Navigator.pop(context);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryColor,
              minimumSize: const Size(double.infinity, 56),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: const Text('Download PDF', style: TextStyle(fontWeight: FontWeight.w900)),
          ),
          const SizedBox(height: 16),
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

  List<Transaction> _filterTransactions() {
    final now = DateTime.now();
    DateTime threshold;
    if (_range == 'Last 7 Days') threshold = now.subtract(const Duration(days: 7));
    else if (_range == 'Last 30 Days') threshold = now.subtract(const Duration(days: 30));
    else threshold = DateTime(now.year, 1, 1);

    return widget.data.transactions.where((t) {
      final date = DateTime.fromMillisecondsSinceEpoch(t.date);
      final rangeMatch = date.isAfter(threshold);
      final typeMatch = _type == 'All' || t.type.toLowerCase() == _type.toLowerCase();
      return rangeMatch && typeMatch;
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
            color: isSelected ? const Color(0xFF00A3FF) : Colors.transparent,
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

class _TrendReport extends StatefulWidget {
  final ReportsData data;
  const _TrendReport({required this.data});

  @override
  State<_TrendReport> createState() => _TrendReportState();
}

class _TrendReportState extends State<_TrendReport> {
  String _range = 'Week';
  String _filterType = 'All';

  @override
  Widget build(BuildContext context) {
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
                  Icon(PhosphorIcons.chartLineUp(PhosphorIconsStyle.bold), color: const Color(0xFF00A3FF), size: 20),
                  const SizedBox(width: 12),
                  const Text('Financial Trend', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.textMain)),
                  const Spacer(),
                  _buildRangeSwitch(),
                ],
              ),
              const SizedBox(height: 24),
              _buildTypeFilterChips(),
              const SizedBox(height: 32),
              _buildChart(),
            ],
          ),
        ),
        const SizedBox(height: 24),
        _buildCategoryBreakdown(),
      ],
    );
  }

  Widget _buildSummaryRow() {
    return Row(
      children: [
        _SmallSummaryCard(label: 'INCOME', value: widget.data.totalIncome, color: AppColors.income),
        const SizedBox(width: 12),
        _SmallSummaryCard(label: 'EXPENSE', value: widget.data.totalExpense, color: AppColors.expense),
        const SizedBox(width: 12),
        _SmallSummaryCard(label: 'SAVINGS', value: widget.data.netSavings, color: AppColors.success),
      ],
    );
  }

  Widget _buildRangeSwitch() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.bgDeep, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          _buildRangeOption('Week'),
          _buildRangeOption('Month'),
        ],
      ),
    );
  }

  Widget _buildRangeOption(String label) {
    final isSelected = _range == label;
    return GestureDetector(
      onTap: () => setState(() => _range = label),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: isSelected ? AppColors.surface : Colors.transparent, borderRadius: BorderRadius.circular(8)),
        child: Text(label, style: TextStyle(color: isSelected ? AppColors.textMain : AppColors.textMuted, fontWeight: FontWeight.w900, fontSize: 11)),
      ),
    );
  }

  Widget _buildTypeFilterChips() {
    final types = ['All', 'Income', 'Expense', 'Investment', 'Need'];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: types.map((t) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: GestureDetector(
            onTap: () => setState(() => _filterType = t),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: _filterType == t ? const Color(0xFF00A3FF) : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(t, style: TextStyle(color: _filterType == t ? Colors.white : AppColors.textMuted, fontWeight: FontWeight.w800, fontSize: 12)),
            ),
          ),
        )).toList(),
      ),
    );
  }

  Widget _buildChart() {
    final chartData = _prepareChartData();
    if (chartData.isEmpty) return const SizedBox(height: 200, child: Center(child: Text('No data recorded')));

    final maxY = chartData.map((e) => e.y).reduce((a, b) => a > b ? a : b) * 1.2;

    return SizedBox(
      height: 220,
      child: LineChart(
        LineChartData(
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: maxY > 0 ? maxY / 3 : 100,
            getDrawingHorizontalLine: (value) => FlLine(color: AppColors.border.withOpacity(0.05), strokeWidth: 1),
          ),
          titlesData: FlTitlesData(
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: maxY > 0 ? maxY / 3 : 100,
                reservedSize: 40,
                getTitlesWidget: (value, meta) => Text(Formatters.compactCurrency(value).replaceAll('₹', ''), style: const TextStyle(color: AppColors.textMuted, fontSize: 9, fontWeight: FontWeight.bold)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 30,
                interval: 1,
                getTitlesWidget: (value, meta) {
                  final index = value.toInt();
                  if (index >= 0 && index < chartData.length) {
                    if (_range == 'Month' && index % 5 != 0) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: Text(chartData[index].label, style: const TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w900)),
                    );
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
              color: const Color(0xFF00A3FF),
              barWidth: 4,
              dotData: FlDotData(
                show: true,
                getDotPainter: (spot, percent, barData, index) => FlDotCirclePainter(radius: 4, color: Colors.white, strokeWidth: 3, strokeColor: const Color(0xFF00A3FF)),
              ),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [const Color(0xFF00A3FF).withOpacity(0.2), const Color(0xFF00A3FF).withOpacity(0)],
                ),
              ),
            ),
          ],
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (spot) => AppColors.surface,
              getTooltipItems: (touchedSpots) => touchedSpots.map((spot) {
                final data = chartData[spot.spotIndex];
                return LineTooltipItem('${data.fullDate}\n', const TextStyle(color: AppColors.textMuted, fontSize: 10), children: [
                  TextSpan(text: Formatters.currency(spot.y), style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w900, fontSize: 14)),
                ]);
              }).toList(),
            ),
            handleBuiltInTouches: true,
            touchCallback: (event, response) {
              if (event is FlTapUpEvent && response?.lineBarSpots != null) {
                final spot = response!.lineBarSpots!.first;
                final data = chartData[spot.spotIndex];
                _showDayDetails(data.fullDate);
              }
            },
          ),
        ),
      ),
    );
  }

  List<_ChartPoint> _prepareChartData() {
    final List<_ChartPoint> points = [];
    final now = DateTime.now();
    final count = _range == 'Week' ? 7 : 30;

    for (int i = count - 1; i >= 0; i--) {
      final date = now.subtract(Duration(days: i));
      final dateKey = DateFormat('yyyy-MM-dd').format(date);
      double val = 0;
      if (_filterType == 'All' || _filterType == 'Expense') val += widget.data.dailyData[dateKey] ?? 0;
      if (_filterType == 'All' || _filterType == 'Income') val += widget.data.dailyIncome[dateKey] ?? 0;
      
      points.add(_ChartPoint(y: val, label: _range == 'Week' ? DateFormat('E').format(date) : DateFormat('dd').format(date), fullDate: DateFormat('MMM dd, yyyy').format(date)));
    }
    return points;
  }

  Widget _buildCategoryBreakdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Category Breakdown', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.textMain)),
        const SizedBox(height: 16),
        ...widget.data.categoryData.entries.map((e) {
          final txWithCat = widget.data.transactions.firstWhere((t) => t.category == e.key && t.type == 'expense', orElse: () => widget.data.transactions.first);
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border.withOpacity(0.1))),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: AppColors.primaryColor.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                  child: Icon(_getIcon(txWithCat.icon, false), color: AppColors.primaryColor, size: 20),
                ),
                const SizedBox(width: 16),
                Expanded(child: Text(e.key, style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w700, fontSize: 15))),
                Text(Formatters.compactCurrency(e.value), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.textMain)),
              ],
            ),
          );
        }),
      ],
    );
  }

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
      default: return isIncome ? PhosphorIcons.trendUp() : PhosphorIcons.trendDown();
    }
  }

  void _showDayDetails(String dateStr) {
    final dayTxns = widget.data.transactions.where((t) => DateFormat('MMM dd, yyyy').format(DateTime.fromMillisecondsSinceEpoch(t.date)) == dateStr).toList();
    if (dayTxns.isEmpty) return;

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
                Text(dateStr, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.textMain)),
                IconButton(onPressed: () => Navigator.pop(context), icon: Icon(PhosphorIcons.x())),
              ],
            ),
            const SizedBox(height: 16),
            Flexible(child: ListView.builder(shrinkWrap: true, itemCount: dayTxns.length, itemBuilder: (context, index) => _TransactionItem(tx: dayTxns[index]))),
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
    final firstDay = DateTime(initialDate.year, initialDate.month, 1);
    final lastDay = DateTime(initialDate.year, initialDate.month + 1, 0);
    final prevMonthLastDay = DateTime(initialDate.year, initialDate.month, 0);
    
    final daysInMonth = lastDay.day;
    final startingWeekday = firstDay.weekday % 7; 
    
    final List<DateTime> calendarDays = [];
    for (int i = startingWeekday - 1; i >= 0; i--) calendarDays.add(DateTime(prevMonthLastDay.year, prevMonthLastDay.month, prevMonthLastDay.day - i));
    for (int i = 1; i <= daysInMonth; i++) calendarDays.add(DateTime(initialDate.year, initialDate.month, i));
    final remaining = 42 - calendarDays.length;
    for (int i = 1; i <= remaining; i++) calendarDays.add(DateTime(initialDate.year, initialDate.month + 1, i));

    return Column(
      children: [
        _buildCalendarHeader(),
        _buildWeekdayHeader(),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, childAspectRatio: 0.7, mainAxisSpacing: 4, crossAxisSpacing: 4),
            itemCount: 42,
            itemBuilder: (context, index) {
              final day = calendarDays[index];
              final isCurrentMonth = day.month == initialDate.month;
              final dayTxns = data.transactions.where((t) {
                final d = DateTime.fromMillisecondsSinceEpoch(t.date);
                return d.year == day.year && d.month == day.month && d.day == day.day;
              }).toList();

              double dInc = 0, dExp = 0;
              for (final tx in dayTxns) { if (tx.type == 'income') dInc += tx.amount; else dExp += tx.amount; }

              return InkWell(
                onTap: dayTxns.isEmpty ? null : () => _showDayBreakdown(context, day, dayTxns),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  decoration: BoxDecoration(color: isCurrentMonth ? AppColors.surface : AppColors.bgDeep.withOpacity(0.5), borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border.withOpacity(0.2))),
                  child: Column(
                    children: [
                      const SizedBox(height: 4),
                      Text('${day.day}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: isCurrentMonth ? AppColors.textMain : AppColors.textMuted)),
                      const Spacer(),
                      if (dInc > 0) _MiniTag(label: '+${Formatters.compactCurrency(dInc)}', color: AppColors.income),
                      if (dExp > 0) _MiniTag(label: '-${Formatters.compactCurrency(dExp)}', color: AppColors.expense),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(icon: Icon(PhosphorIcons.caretLeft(), color: AppColors.textMain), onPressed: () => onDateChanged(DateTime(initialDate.year, initialDate.month - 1))),
          Text(DateFormat('MMMM yyyy').format(initialDate), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textMain)),
          IconButton(icon: Icon(PhosphorIcons.caretRight(), color: AppColors.textMain), onPressed: () => onDateChanged(DateTime(initialDate.year, initialDate.month + 1))),
        ],
      ),
    );
  }

  Widget _buildWeekdayHeader() {
    return Row(children: ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'].map((d) => Expanded(child: Center(child: Text(d, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textMuted))))).toList());
  }

  void _showDayBreakdown(BuildContext context, DateTime day, List<Transaction> txns) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(DateFormat('EEEE, MMM dd, yyyy').format(day), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
            const SizedBox(height: 16),
            Flexible(child: ListView.builder(shrinkWrap: true, itemCount: txns.length, itemBuilder: (context, index) => _TransactionItem(tx: txns[index]))),
          ],
        ),
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  final String label;
  final Color color;
  const _MiniTag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      padding: const EdgeInsets.symmetric(vertical: 1),
      decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(2)),
      child: Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 8, color: color, fontWeight: FontWeight.bold)),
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
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border.withOpacity(0.2))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1)),
            const SizedBox(height: 8),
            Text(Formatters.compactCurrency(value), style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w900)),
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
  final Transaction tx;
  const _TransactionItem({required this.tx});

  @override
  Widget build(BuildContext context) {
    final isIncome = tx.type == 'income';
    final color = isIncome ? AppColors.income : AppColors.expense;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.bgDeep, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withOpacity(0.1), shape: BoxShape.circle),
            child: Icon(isIncome ? PhosphorIcons.trendUp() : PhosphorIcons.trendDown(), color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tx.note.isNotEmpty ? tx.note : tx.category, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textMain)),
            Text(tx.category, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
          ])),
          Text('${isIncome ? '+' : '-'}${Formatters.compactCurrency(tx.amount)}', style: TextStyle(fontWeight: FontWeight.w900, color: color)),
        ],
      ),
    );
  }
}
