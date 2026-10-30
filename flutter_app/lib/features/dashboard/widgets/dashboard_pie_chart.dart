import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/formatters.dart';
import '../../transactions/models/category_type.dart';

class DashboardPieChart extends StatefulWidget {
  final Map<String, double> data;
  final String currency;
  final double totalIncome;
  final List<CategoryType> categoryTypes;

  const DashboardPieChart({
    super.key,
    required this.data,
    required this.currency,
    required this.totalIncome,
    required this.categoryTypes,
  });

  @override
  State<DashboardPieChart> createState() => _DashboardPieChartState();
}

class _DashboardPieChartState extends State<DashboardPieChart> {
  int touchedIndex = -1;

  @override
  Widget build(BuildContext context) {
    if (widget.data.isEmpty) {
      return Container(
        height: 180,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.border.withOpacity(0.3)),
        ),
        child: const Center(
          child: Text('No data for this period',
              style: TextStyle(color: AppColors.textMuted)),
        ),
      );
    }

    final totalExpense = widget.data.values.fold(0.0, (sum, val) => sum + val);
    final sortedEntries = widget.data.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border.withOpacity(0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 5,
            child: AspectRatio(
              aspectRatio: 1,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final chartSize = constraints.maxWidth;
                  // Ring outer radius consumes ~76% of width (outer diameter ≈ 76% of chartSize)
                  final outerRadius = (chartSize * 0.38).clamp(52.0, 95.0);
                  // Section thickness: substantial, modern ring
                  final normalSliceRadius = (outerRadius * 0.35).clamp(24.0, 36.0);
                  final centerRadius = (outerRadius - normalSliceRadius).clamp(30.0, 62.0);

                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      PieChart(
                        PieChartData(
                          pieTouchData: PieTouchData(
                            touchCallback: (FlTouchEvent event, pieTouchResponse) {
                              setState(() {
                                if (!event.isInterestedForInteractions ||
                                    pieTouchResponse == null ||
                                    pieTouchResponse.touchedSection == null) {
                                  touchedIndex = -1;
                                  return;
                                }
                                touchedIndex = pieTouchResponse.touchedSection!.touchedSectionIndex;
                              });
                            },
                          ),
                          sectionsSpace: 3,
                          centerSpaceRadius: centerRadius,
                          sections: _buildSections(sortedEntries, normalSliceRadius),
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          constraints: BoxConstraints(maxWidth: centerRadius * 1.85),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'SPENT',
                                style: TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                Formatters.compactCurrency(totalExpense, currencyCode: widget.currency),
                                maxLines: 1,
                                style: AppTheme.amountStyle(
                                  color: AppColors.textMain,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            flex: 6,
            child: _buildLegend(sortedEntries, totalExpense),
          ),
        ],
      ),
    );
  }

  List<PieChartSectionData> _buildSections(List<MapEntry<String, double>> entries, double baseRadius) {
    final topEntries = entries.take(4).toList();
    final otherValue = entries.length > 4 
      ? entries.skip(4).fold(0.0, (sum, e) => sum + e.value) 
      : 0.0;

    List<PieChartSectionData> sections = [];

    for (int i = 0; i < topEntries.length; i++) {
      final isTouched = i == touchedIndex;
      final radius = isTouched ? baseRadius + 4.0 : baseRadius;
      
      final catType = widget.categoryTypes.firstWhere(
        (c) => c.name.toLowerCase() == topEntries[i].key.toLowerCase(),
        orElse: () => CategoryType(id: '', name: '', color: '#3B82F6', transactionType: 'expense')
      );
      
      Color sliceColor;
      try {
        sliceColor = Color(int.parse(catType.color.replaceAll('#', '0xFF')));
      } catch (_) {
        sliceColor = AppColors.primaryColor;
      }
      
      sections.add(PieChartSectionData(
        color: sliceColor,
        value: topEntries[i].value,
        title: '',
        radius: radius,
        showTitle: false,
      ));
    }

    if (otherValue > 0) {
      final isTouched = touchedIndex == topEntries.length;
      sections.add(PieChartSectionData(
        color: AppColors.textMuted.withOpacity(0.2),
        value: otherValue,
        title: '',
        radius: isTouched ? baseRadius + 4.0 : baseRadius,
        showTitle: false,
      ));
    }

    return sections;
  }

  Widget _buildLegend(List<MapEntry<String, double>> entries, double total) {
    final topEntries = entries.take(4).toList();
    final hasOthers = entries.length > 4;
    final otherValue = hasOthers ? entries.skip(4).fold(0.0, (sum, e) => sum + e.value) : 0.0;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...topEntries.asMap().entries.map((e) {
          final i = e.key;
          final entry = e.value;
          final pct = (entry.value / total) * 100;
          
          final catType = widget.categoryTypes.firstWhere(
            (c) => c.name.toLowerCase() == entry.key.toLowerCase(),
            orElse: () => CategoryType(id: '', name: '', color: '#3B82F6', transactionType: 'expense')
          );

          Color itemColor;
          try {
            itemColor = Color(int.parse(catType.color.replaceAll('#', '0xFF')));
          } catch (_) {
            itemColor = AppColors.primaryColor;
          }

          return _LegendItem(
            color: itemColor,
            label: entry.key,
            amount: Formatters.compactCurrency(entry.value, currencyCode: widget.currency),
            percent: '${pct.toStringAsFixed(0)}%',
            isTouched: i == touchedIndex,
          );
        }),
        if (hasOthers)
          _LegendItem(
            color: AppColors.textMuted.withOpacity(0.2),
            label: 'Others',
            amount: Formatters.compactCurrency(otherValue, currencyCode: widget.currency),
            percent: '${((otherValue / total) * 100).toStringAsFixed(0)}%',
            isTouched: touchedIndex == topEntries.length,
          ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;
  final String amount;
  final String percent;
  final bool isTouched;

  const _LegendItem({
    super.key,
    required this.color,
    required this.label,
    required this.amount,
    required this.percent,
    required this.isTouched,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isTouched ? AppColors.textMain : AppColors.textMain.withOpacity(0.92),
                    fontWeight: isTouched ? FontWeight.w900 : FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                if (percent != '0%') ...[
                  const SizedBox(height: 1),
                  Text(
                    percent,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            amount, 
            style: AppTheme.amountStyle(
              color: isTouched ? AppColors.textMain : AppColors.textMuted, 
              fontSize: 13.5,
              fontWeight: isTouched ? FontWeight.w900 : FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
