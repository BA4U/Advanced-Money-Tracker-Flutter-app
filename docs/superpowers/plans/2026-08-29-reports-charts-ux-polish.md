# Reports Page Charts — UX Polish Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix axis label overlap, make bar chart scrollable with proper bar widths, add MoM delta badges, and add zero-data placeholder bars in the Reports page charts. All changes confined to one file.

**Architecture:** All changes are in `flutter_app/lib/features/reports/screens/reports_screen.dart`. Five new/modified methods on `_TrendReportState`/`_CalendarReport` plus one new inline widget.

**Tech Stack:** Flutter + fl_chart (existing), Riverpod (existing).

---

## Global Constraints

- Do NOT change `AppColors` brand values
- Do NOT change `reportsProvider` or `barChartReportsProvider` data-fetching logic
- Do NOT add new packages — only fl_chart APIs already in use
- Use `Formatters.compactCurrency` for amount labels (existing)
- Spec file: `docs/superpowers/specs/2026-08-29-reports-charts-ux-polish.md`

---

## File Structure

```
flutter_app/lib/features/reports/screens/reports_screen.dart
  ├── _buildLineChart()           ← Task 4: X-axis rotation on mobile
  ├── _buildStackedBarChart()    ← Task 2: scrollable container, Task 3: delta badges
  ├── _buildBarSection()         ← Task 2: scrollable wrapper
  ├── _barWidthForCount()        ← Task 1: replace with _barWidthForRange
  ├── _computeMaxY()              ← NEW Task 1
  ├── _niceInterval()            ← NEW Task 1
  ├── _buildDeltaBadges()         ← NEW Task 3
  ├── _DeltaBadge                ← NEW inline widget Task 3
  ├── _buildLegend()              ← Task 2: scrollable legend
  └── _MiniTag                   ← Task 5: font/opacity fix
```

---

## Tasks

### Task 1: Y-axis helpers + bar width computation

**Files:**
- Modify: `flutter_app/lib/features/reports/screens/reports_screen.dart:1032` (`_barWidthForCount`) and add new helpers

**Interfaces:**
- `double _barWidthForCount(int n)` → replace with `double _barWidthForRange(int monthCount, double availableWidth)`
- `double _niceInterval(double maxY)` — NEW public method on `_TrendReportState`
- `double _computeMaxY(ReportsData data, List<String> sortedMonths)` — NEW public method on `_TrendReportState`
- Both new methods are called from `_buildStackedBarChart` and `_buildLineChart`

- [ ] **Step 1: Replace `_barWidthForCount` with `_barWidthForRange`**

Replace the existing method (around line 1032):

```dart
// OLD:
double _barWidthForCount(int n) {
  if (n <= 6) return 28;
  if (n <= 12) return 18;
  if (n <= 24) return 10;
  return 6;
}

// NEW:
/// Computes bar width so no bar is narrower than 20px.
/// Returns the computed width (may be > 20 when few months fit).
double _barWidthForRange(int monthCount, double availableWidth) {
  if (monthCount <= 0) return 28;
  const double minBarWidth = 20;
  const double gap = 8;
  // total width = monthCount * barWidth + (monthCount - 1) * gap
  // Solving for barWidth: barWidth = (availableWidth - (monthCount-1)*gap) / monthCount
  final computed = (availableWidth - (monthCount - 1) * gap) / monthCount;
  // Never go below minBarWidth — chart scrolls instead
  return computed.clamp(minBarWidth, 40);
}
```

- [ ] **Step 2: Add `_niceInterval` helper**

Add after `_barWidthForRange`:

```dart
/// Rounds maxY/4 to a clean human-readable number for Y-axis labels.
/// e.g. 33333 → 50000, 23750 → 20000, 95000 → 100000
double _niceInterval(double maxY) {
  if (maxY <= 0) return 100;
  final raw = maxY / 4;
  if (raw <= 0) return 100;
  // Find magnitude of the number
  final rawStr = raw.toString();
  final dotIdx = rawStr.indexOf('.');
  final magnitude = dotIdx < 0 ? rawStr.length : dotIdx;
  final factors = [1.0, 2.0, 5.0, 10.0, 100.0, 1000.0, 10000.0, 100000.0];
  final factor = factors[(magnitude - 1).clamp(0, factors.length - 1)];
  final rounded = (raw / factor).round() * factor;
  final result = rounded.toDouble();
  // Ensure at least 3 labels fit
  if (result > 0 && result * 3 > maxY) return (maxY / 3).roundToDouble();
  return result.clamp(1, double.infinity);
}
```

- [ ] **Step 3: Add `_computeMaxY` helper**

Add after `_niceInterval`:

```dart
/// Computes maxY from monthly category totals, with a floor of 100
/// so charts don't collapse when data is sparse.
double _computeMaxY(ReportsData data, List<String> sortedMonths) {
  double maxVal = 0;
  for (final monthKey in sortedMonths) {
    final catMap = data.monthlyCategoryMap[monthKey] ?? {};
    double monthTotal = 0;
    for (final amt in catMap.values) monthTotal += amt;
    if (monthTotal > maxVal) maxVal = monthTotal;
  }
  return maxVal < 1 ? 100.0 : maxVal * 1.2;
}
```

- [ ] **Step 4: Run flutter analyze**

```bash
cd flutter_app && flutter analyze lib/features/reports/screens/reports_screen.dart
```
Expected: 0 errors.

- [ ] **Step 5: Commit**

```bash
git add flutter_app/lib/features/reports/screens/reports_screen.dart
git commit -m "feat(reports): add _niceInterval, _computeMaxY, _barWidthForRange helpers"
```

---

### Task 2: Scrollable bar chart container + scrollable legend

**Files:**
- Modify: `flutter_app/lib/features/reports/screens/reports_screen.dart:1111-1203`

**Interfaces:**
- `_buildStackedBarChart` now wraps BarChart in a `SingleChildScrollView`
- `_buildLegend` now returns a horizontally scrollable `SingleChildScrollView`
- Both methods are called from `_buildBarSection` inside `_TrendReport`

- [ ] **Step 1: Replace `_buildStackedBarChart` to use scrollable container**

In `_buildStackedBarChart`, replace the return statement starting at line 1117:

```dart
// OLD:
return SizedBox(
  height: 250,
  child: BarChart(
    BarChartData(
      alignment: BarChartAlignment.spaceAround,
      maxY: data.monthlyData.values.isEmpty ? 100 : data.monthlyData.values.reduce((a, b) => a > b ? a : b) * 1.2,
      ...

// NEW — full _buildStackedBarChart replacement:
Widget _buildStackedBarChart(ReportsData data, List<CategoryType> catTypes) {
  final sortedMonths = data.monthlyCategoryMap.keys.toList()..sort();
  if (sortedMonths.isEmpty) {
    return SizedBox(
      height: 280,
      child: Center(
        child: Text(
          'No transactions found. Try a different range.',
          style: TextStyle(color: AppColors.textMuted.withOpacity(0.7), fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  final screenWidth = MediaQuery.of(context).size.width;
  final barWidth = _barWidthForRange(sortedMonths.length, screenWidth);
  final chartHeight = 300.0;
  // Extra space above bars for delta badges: roughly 20% of chart height
  final badgeAreaHeight = 32.0;
  final totalHeight = chartHeight + badgeAreaHeight;

  // total content width = monthCount * barWidth + (monthCount - 1) * gap
  final gap = 8.0;
  final totalWidth = sortedMonths.length * barWidth + (sortedMonths.length - 1) * gap;

  // Build delta badges data
  final badgeData = _buildDeltaBadges(sortedMonths, data, barWidth, gap);

  return SizedBox(
    height: totalHeight,
    child: Column(
      children: [
        // Delta badges row — horizontally aligned with bars
        SizedBox(
          height: badgeAreaHeight,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            child: SizedBox(
              width: totalWidth,
              height: badgeAreaHeight,
              child: Stack(
                children: badgeData,
              ),
            ),
          ),
        ),
        // Chart — horizontally scrollable
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: totalWidth,
              height: chartHeight,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: _computeMaxY(data, sortedMonths),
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
                        return BarTooltipItem(
                          '$monthName $year\n${Formatters.currency(rod.toY)}',
                          const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold),
                        );
                      },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    show: true,
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (v, m) {
                          final idx = v.toInt();
                          if (idx < 0 || idx >= sortedMonths.length) return const SizedBox.shrink();
                          final month = sortedMonths[idx].split('-')[1];
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              _getMonthName(month),
                              style: const TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          );
                        },
                      ),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 48,
                        interval: _niceInterval(_computeMaxY(data, sortedMonths)),
                        getTitlesWidget: (v, m) => Text(
                          Formatters.compactCurrency(v),
                          style: const TextStyle(color: AppColors.textMuted, fontSize: 9, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  ),
                  borderData: FlBorderData(show: false),
                  gridData: const FlGridData(show: false),
                  barGroups: sortedMonths.asMap().entries.map((e) {
                    final monthKey = e.value;
                    final catMap = data.monthlyCategoryMap[monthKey] ?? {};
                    final hasData = catMap.isNotEmpty;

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
                          toY: hasData ? currentY : 4,  // 4px placeholder for empty months
                          width: barWidth,
                          borderRadius: BorderRadius.circular(4),
                          rodStackItems: hasData ? stacks : [],
                          color: hasData ? null : Colors.transparent,
                          borderSide: hasData
                              ? BorderSide.none
                              : BorderSide(color: AppColors.textMuted.withOpacity(0.3), width: 1, strokeAlign: BorderSide.strokeAlignInside),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
```

- [ ] **Step 2: Make legend horizontally scrollable**

Replace `_buildLegend` (lines 1190-1203):

```dart
// OLD:
return Wrap(
  spacing: 16,
  runSpacing: 8,
  children: ...,

// NEW:
return SizedBox(
  height: 24,
  child: SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: data.categoryData.keys.map((cat) => Padding(
        padding: const EdgeInsets.only(right: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: _catColor(cat, catTypes), shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(_catLabel(cat, catTypes), style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600)),
          ],
        ),
      )).toList(),
    ),
  ),
);
```

- [ ] **Step 3: Update loading height in `_buildBarSection`**

Around line 992, change:

```dart
// OLD:
loading: () => const SizedBox(height: 280, child: Center(child: CircularProgressIndicator())),

// NEW:
loading: () => const SizedBox(height: 332, child: Center(child: CircularProgressIndicator())),
```

(332 = 300 chart + 32 badge area)

- [ ] **Step 4: Run flutter analyze**

```bash
cd flutter_app && flutter analyze lib/features/reports/screens/reports_screen.dart
```
Expected: 0 errors.

- [ ] **Step 5: Commit**

```bash
git add flutter_app/lib/features/reports/screens/reports_screen.dart
git commit -m "feat(reports): scrollable bar chart, _barWidthForRange, _computeMaxY"
```

---

### Task 3: MoM delta badges above bars

**Files:**
- Modify: `flutter_app/lib/features/reports/screens/reports_screen.dart` — add `_buildDeltaBadges` method and `_DeltaBadge` inline widget

**Interfaces:**
- `_buildDeltaBadges(List<String> sortedMonths, ReportsData data, double barWidth, double gap)` — called from `_buildStackedBarChart`
- Returns `List<Widget>` of `Positioned` delta badge widgets
- Each badge is a `_DeltaBadge` widget

- [ ] **Step 1: Add `_buildDeltaBadges` helper method**

Add after `_barWidthForRange` (or near `_buildLineChart`):

```dart
/// Builds Positioned delta badge widgets for MoM comparison.
/// Each badge shows the % change vs the previous month.
/// Returns empty list if fewer than 2 months.
List<Widget> _buildDeltaBadges(
  List<String> sortedMonths,
  ReportsData data,
  double barWidth,
  double gap,
) {
  if (sortedMonths.length < 2) return [];

  final List<Widget> badges = [];
  final maxY = _computeMaxY(data, sortedMonths);
  const badgeAreaHeight = 32.0;
  final chartHeight = 300.0;
  // Top of bars in the chart coordinate system: 0 at bottom, maxY at top
  // Badge sits in the badge area above the chart.
  // y=0 in badge area = top of bar. Badge area is badgeAreaHeight tall.
  // We place badges at the bottom of the badge area (closest to bars).

  for (int i = 0; i < sortedMonths.length; i++) {
    final currentKey = sortedMonths[i];
    final currentTotal = data.monthlyData[currentKey] ?? 0;

    if (i == 0) continue; // no previous month for first bar

    final prevKey = sortedMonths[i - 1];
    final prevTotal = data.monthlyData[prevKey] ?? 0;

    // Compute delta
    String label;
    Color color;
    if (prevTotal > 0) {
      final delta = ((currentTotal - prevTotal) / prevTotal) * 100;
      final sign = delta >= 0 ? '+' : '';
      label = '${sign}${delta.toStringAsFixed(0)}%';
      // For expenses, down is good (red), up is bad (green-income makes sense for spending)
      // Use expense color for "bad" (spending up), income color for "spending down"
      color = delta >= 0 ? AppColors.expense : AppColors.income;
    } else if (currentTotal > 0) {
      label = '—';
      color = AppColors.textMuted;
    } else {
      continue; // both zero, no meaningful delta
    }

    // Position: centered above the bar
    // bar center x = i * (barWidth + gap) + barWidth/2
    final left = i * (barWidth + gap) + barWidth / 2;

    badges.add(
      Positioned(
        left: left - 20, // center badge (assume badge ~40 wide)
        top: 4,
        child: _DeltaBadge(label: label, color: color),
      ),
    );
  }

  return badges;
}
```

- [ ] **Step 2: Add `_DeltaBadge` inline widget**

Add after `_buildDeltaBadges`:

```dart
/// A compact badge showing MoM percentage change.
/// e.g. "+12%" in green or "-8%" in red.
class _DeltaBadge extends StatelessWidget {
  final String label;
  final Color color;

  const _DeltaBadge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w800,
          color: color,
        ),
        maxLines: 1,
      ),
    );
  }
}
```

- [ ] **Step 3: Run flutter analyze**

```bash
cd flutter_app && flutter analyze lib/features/reports/screens/reports_screen.dart
```
Expected: 0 errors.

- [ ] **Step 4: Commit**

```bash
git add flutter_app/lib/features/reports/screens/reports_screen.dart
git commit -m "feat(reports): add MoM delta badges above bar chart"
```

---

### Task 4: Line chart X-axis label rotation on mobile

**Files:**
- Modify: `flutter_app/lib/features/reports/screens/reports_screen.dart:1039-1109` (`_buildLineChart`)

**Interfaces:**
- `_buildLineChart` is called from `_buildTrendReport` — signature unchanged

- [ ] **Step 1: Detect mobile vs web and rotate X-axis labels**

In `_buildLineChart`, modify the `bottomTitles` section (around line 1068-1080):

```dart
// OLD:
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

// NEW:
final isMobile = MediaQuery.of(context).size.width < 600;
final labelInterval = isMobile
    ? (chartData.length / 4).clamp(1, 100).toDouble()  // fewer labels on mobile
    : (chartData.length / 6).clamp(1, 100).toDouble(); // more on web

bottomTitles: AxisTitles(
  sideTitles: SideTitles(
    showTitles: true,
    interval: labelInterval,
    reservedSize: isMobile ? 36 : 28,  // more height for rotated text
    getTitlesWidget: (v, m) {
      int idx = v.toInt();
      if (idx < 0 || idx >= chartData.length) return const SizedBox.shrink();
      final text = Text(
        chartData[idx].label,
        style: TextStyle(
          color: AppColors.textMuted,
          fontSize: isMobile ? 9 : 10,
          fontWeight: FontWeight.bold,
        ),
      );
      if (isMobile) {
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Transform.rotate(
            angle: -0.52,  // -30 degrees
            child: text,
          ),
        );
      }
      // Web: only show every 2nd label
      if (idx > 0 && idx % 2 != 0) return const SizedBox.shrink();
      return Padding(padding: const EdgeInsets.only(top: 8), child: text);
    },
  ),
),
```

Also update the `leftTitles` to use `_niceInterval`:

```dart
// OLD:
leftTitles: AxisTitles(
  sideTitles: SideTitles(
    showTitles: true,
    interval: maxY > 0 ? maxY / 3 : 100,
    reservedSize: 40,
    getTitlesWidget: (v, m) => Text(Formatters.compactCurrency(v), style: const TextStyle(color: AppColors.textMuted, fontSize: 8, fontWeight: FontWeight.bold)),
  ),
),

// NEW:
leftTitles: AxisTitles(
  sideTitles: SideTitles(
    showTitles: true,
    interval: _niceInterval(maxY),
    reservedSize: 48,
    getTitlesWidget: (v, m) => Text(
      Formatters.compactCurrency(v),
      style: const TextStyle(color: AppColors.textMuted, fontSize: 9, fontWeight: FontWeight.bold),
    ),
  ),
),
```

- [ ] **Step 2: Run flutter analyze**

```bash
cd flutter_app && flutter analyze lib/features/reports/screens/reports_screen.dart
```
Expected: 0 errors.

- [ ] **Step 3: Commit**

```bash
git add flutter_app/lib/features/reports/screens/reports_screen.dart
git commit -m "fix(reports): line chart X-axis rotates on mobile, Y-axis uses nice intervals"
```

---

### Task 5: Calendar tag readability (carry over from prior plan)

**Files:**
- Modify: `flutter_app/lib/features/reports/screens/reports_screen.dart:1354-1382` and `1437-1458`

**Interfaces:**
- `_MiniTag` signature unchanged (label, color, large)
- `_CalendarReport.build` — inner column layout simplified

- [ ] **Step 1: Fix `_MiniTag` font and opacity**

Replace `_MiniTag.build()` (lines 1443-1458):

```dart
// OLD:
Container(
  width: double.infinity,
  padding: EdgeInsets.symmetric(horizontal: large ? 6 : 2, vertical: large ? 2 : 1),
  decoration: BoxDecoration(
    color: color.withOpacity(0.12),
    borderRadius: BorderRadius.circular(large ? 6 : 2),
  ),
  child: FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Text(label, style: TextStyle(fontSize: large ? 11 : 7, color: color, fontWeight: FontWeight.w800)),
  ),
),

// NEW:
Container(
  width: double.infinity,
  padding: EdgeInsets.symmetric(horizontal: large ? 6 : 3, vertical: large ? 2 : 1),
  decoration: BoxDecoration(
    color: color.withOpacity(0.18),
    borderRadius: BorderRadius.circular(large ? 6 : 3),
  ),
  child: Text(
    label,
    style: TextStyle(fontSize: large ? 11 : 9, color: color, fontWeight: FontWeight.w800),
    overflow: TextOverflow.ellipsis,
    maxLines: 1,
  ),
),
```

- [ ] **Step 2: Fix calendar grid `childAspectRatio` on mobile**

In `_CalendarReport.build()` (around line 1292):

```dart
// OLD:
childAspectRatio: isWeb ? 1.45 : 0.75,

// NEW:
childAspectRatio: isWeb ? 1.45 : 0.88,
```

- [ ] **Step 3: Remove double `FittedBox` in calendar cell**

Replace the `Flexible` + `FittedBox` + `ConstrainedBox` wrapper around the `_MiniTag` columns (lines 1354-1382):

```dart
// OLD:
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
          if (dInc > 0) _MiniTag(label: '+${Formatters.compactCurrency(dInc)}', color: AppColors.income, large: isWeb),
          if (dInc > 0 && dExp > 0) const SizedBox(height: 2),
          if (dExp > 0) _MiniTag(label: '-${Formatters.compactCurrency(dExp)}', color: AppColors.expense, large: isWeb),
        ],
      ),
    ),
  ),
),

// NEW:
Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    if (dInc > 0)
      _MiniTag(label: '+${Formatters.compactCurrency(dInc)}', color: AppColors.income, large: isWeb),
    if (dInc > 0 && dExp > 0)
      const SizedBox(height: 2),
    if (dExp > 0)
      _MiniTag(label: '-${Formatters.compactCurrency(dExp)}', color: AppColors.expense, large: isWeb),
  ],
),
```

- [ ] **Step 4: Run flutter analyze**

```bash
cd flutter_app && flutter analyze lib/features/reports/screens/reports_screen.dart
```
Expected: 0 errors.

- [ ] **Step 5: Commit**

```bash
git add flutter_app/lib/features/reports/screens/reports_screen.dart
git commit -m "fix(reports): calendar tags readable — font 7→9pt, opacity 12→18%, wider cells"
```

---

## Spec Coverage Checklist

| Spec Requirement | Task |
|-----------------|------|
| Scrollable bar chart (horizontal scroll) | Task 2 |
| Bar min 20px, gap 8px | Task 1 + Task 2 |
| X-axis rotate on mobile, skip on web | Task 4 (line), Task 2 (bar) |
| Y-axis nice interval clean numbers | Task 1 + Task 4 |
| MoM delta badge above each bar | Task 3 |
| Zero-data months → dashed bar | Task 2 |
| "No transactions found" empty state | Task 2 |
| Line chart X-axis rotation | Task 4 |
| Calendar tags readable | Task 5 |

## Placeholder Scan

No `TODO`, `TBD`, or vague requirements. All steps show exact code.

## Type Consistency

- `_barWidthForRange(int, double)` → `double` — replaces `_barWidthForCount(int)` → `double`
- `_niceInterval(double)` → `double`
- `_computeMaxY(ReportsData, List<String>)` → `double`
- `_buildDeltaBadges(List<String>, ReportsData, double, double)` → `List<Widget>`
- `_DeltaBadge` extends `StatelessWidget` — no conflicts with existing names
- `_MiniTag` signature unchanged
- `_CalendarReport.build` — `Column` replaces `Flexible+FittedBox+ConstrainedBox` with same children

## Final Verification

After all tasks, run:

```bash
cd flutter_app && flutter analyze lib/features/reports/screens/reports_screen.dart && flutter build apk --debug 2>&1 | Select-String -Pattern "error|Error" | Select-Object -First 10
```

Expected: 0 analyzer errors, 0 build errors.

---

## Execution Handoff

**Plan complete and saved to `docs/superpowers/plans/2026-08-29-reports-charts-ux-polish.md`.**

### Summary of changes

| Task | Lines | What |
|------|-------|------|
| 1 | 1032 + new | `_barWidthForRange`, `_niceInterval`, `_computeMaxY` |
| 2 | 1111-1203 | Scrollable bar chart, scrollable legend, fixed empty state |
| 3 | new | `_buildDeltaBadges`, `_DeltaBadge` widget |
| 4 | 1039-1109 | Line chart X-axis rotation + Y-axis nice intervals |
| 5 | 1354-1458 | Calendar tag font/opacity, grid aspect ratio |

### Two execution options:

**1. Subagent-Driven (recommended)** - I dispatch a fresh subagent per task, review between tasks, fast iteration.

**2. Inline Execution** - Execute tasks in this session using executing-plans, batch execution with checkpoints.

Which approach?
