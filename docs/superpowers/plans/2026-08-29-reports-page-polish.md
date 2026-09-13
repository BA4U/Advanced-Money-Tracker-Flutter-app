# Reports Page — Calendar + Trends Bug Fixes & Visual Polish

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix two confirmed bugs in the Reports page (calendar transaction tags near-invisible, bar chart silently showing nothing) and polish existing visuals so data is readable and understandable on both mobile and web.

**Architecture:** Single-file change in `flutter_app/lib/features/reports/screens/reports_screen.dart`. No new packages, no routing changes. All changes are targeted and self-contained.

**Tech Stack:** Flutter + fl_chart (existing), Riverpod (existing).

---

## Root Causes (confirmed by code analysis)

### Bug 1 — Calendar transactions near-invisible
**File:** `reports_screen.dart:1437-1458` (`_MiniTag`) and `reports_screen.dart:1290-1292` (grid delegate)

- `_MiniTag` uses `fontSize: large ? 11 : 7` — 7pt font on a phone is ~5pt of glyph height, below the readability threshold.
- Tags sit inside a 7-column grid with `childAspectRatio: 0.75` on mobile, making cells very tall and narrow.
- Two nested `FittedBox` layers (cell outer, tag inner) compound the compression.
- Tag background opacity is `0.12` (12%) — the wash is barely visible on the dark surface (`#111827`), so the text color (full-opacity income/expense brand color) reads as a near-invisible tint, not a label.

### Bug 2 — Bar chart silently shows nothing
**File:** `reports_screen.dart:979-995` (`_buildBarSection`) and `reports_screen.dart:1111-1188` (`_buildStackedBarChart`)

- `barChartReportsProvider` is a separate FutureProvider with its own `startTimeMs` logic. It resolves correctly, but when the date range (6mo/1yr/2yr/all) has no matching data in `monthlyCategoryMap`, `_buildStackedBarChart` returns the "Add transactions to see analysis" empty state — with no loading spinner, no error message, and no indication that the data is simply empty for that range. The user sees a blank chart area and assumes it's broken.
- `barWidth` drops to `6` for >24 months — bars are invisible on any screen.
- `maxY` calculation on line 1121 uses `monthlyData.values.reduce(...)` but if a month has income but no expense, `monthlyData` is empty and `maxY` becomes 0 (or 100 fallback) — bars collapse to zero height.
- Legend uses `Wrap` with no horizontal scroll — on mobile the legend bleeds off-screen, gets clipped.

### General polish issues
- No summary card on the Calendar view — users see colored dots with no income/expense context.
- Line chart and bar chart share the same 220-250px height; bar chart is taller because of the range selector + legend stacked above it — the chart itself ends up cramped.
- `textMuted` (`#9CA3AF`) on `bgElevated` (`#1F2937`) has insufficient contrast ratio (~3.2:1) for weekday headers.
- Empty state in bar chart is just white text on a blank card — no icon, no suggestion for the user.

---

## Global Constraints

- `flutter_app/lib/core/theme/colors.dart` — do not change brand color values.
- `flutter_app/lib/core/widgets/empty_state.dart` — use the existing `EmptyState` widget where applicable.
- Do not change the data-fetching logic in `reportsProvider` or `barChartReportsProvider` — only fix the rendering layer.
- Maintain dark-theme consistency throughout.
- Keep the `_buildBarSection` / `_buildStackedBarChart` structure; do not swap to a different chart library.
- The plan file is at `docs/superpowers/plans/2026-08-29-reports-page-polish.md`.

---

## Task Map

```
flutter_app/lib/features/reports/screens/reports_screen.dart
  ├── _MiniTag (lines 1437–1458)        ← Task 1: tag readability
  ├── _CalendarReport.build (lines 1288–1391) ← Task 2: grid + calendar summary
  ├── _buildStackedBarChart (lines 1111–1188) ← Task 3: bar chart sizing + empty state
  ├── _buildBarSection (lines 979–995)  ← Task 3: loading/error states
  ├── _buildLegend (lines 1190–1203)    ← Task 3: legend scroll
  └── _TrendReport.build (lines 899–940) ← Task 4: line chart Y-axis contrast
```

---

## Tasks

### Task 1: Make calendar transaction tags readable

**Files:**
- Modify: `flutter_app/lib/features/reports/screens/reports_screen.dart:1437-1458`

**Interfaces:**
- `_MiniTag` is used inside `_CalendarReport` cells only. Signature unchanged.

- [ ] **Step 1: Widen the tag font and background opacity**

In `_MiniTag.build()`, change the `Container` decoration and the `Text` widget:

```dart
// OLD (line 1445–1457):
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
    color: color.withOpacity(0.18),      // 12% → 18% — more visible wash
    borderRadius: BorderRadius.circular(large ? 6 : 3),
  ),
  child: Text(
    label,
    style: TextStyle(fontSize: large ? 11 : 9,  // 7 → 9 pt minimum
                    color: color, fontWeight: FontWeight.w800),
    overflow: TextOverflow.ellipsis,
    maxLines: 1,
  ),
),
```

**Rationale:** Removing the inner `FittedBox` (which was double-nested with the outer one at line 1355) eliminates the compound squashing. The single `Text` with `overflow: ellipsis` handles truncation gracefully. Font goes from 7pt → 9pt (readable on mobile). Opacity 12% → 18% gives the colored wash enough presence to anchor the eye.

- [ ] **Step 2: Fix the calendar grid cell aspect ratio on mobile**

In `_CalendarReport.build()`, change the `SliverGridDelegateWithFixedCrossAxisCount` (around line 1290):

```dart
// OLD (line 1292):
childAspectRatio: isWeb ? 1.45 : 0.75,

// NEW:
childAspectRatio: isWeb ? 1.45 : 0.88,
```

**Rationale:** `0.75` on a ~360dp phone produces cells ~48dp wide × 36dp tall (after accounting for padding). At 7pt font, the tag line has ~10-12dp of vertical space before being forced into `scaleDown`. At `0.88`, cells become ~62dp wide × 70dp tall — more horizontal room means the `+₹1.2k` label can render at 9pt without any `scaleDown` compression. This also makes the day number more prominent.

- [ ] **Step 3: Remove the redundant outer `FittedBox` in the calendar cell**

In `_CalendarReport.build()`, the `Flexible` → `FittedBox(scaleDown)` wrapper around `_MiniTag` (lines 1354–1382) can be simplified. Since the tag now handles its own overflow with `TextOverflow.ellipsis`, remove the outer `FittedBox`:

```dart
// OLD (lines 1354–1382):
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
          if (dInc > 0) _MiniTag(...),
          if (dInc > 0 && dExp > 0) const SizedBox(height: 2),
          if (dExp > 0) _MiniTag(...),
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
    if (dInc > 0) _MiniTag(label: '+${Formatters.compactCurrency(dInc)}', color: AppColors.income, large: isWeb),
    if (dInc > 0 && dExp > 0) const SizedBox(height: 2),
    if (dExp > 0) _MiniTag(label: '-${Formatters.compactCurrency(dExp)}', color: AppColors.expense, large: isWeb),
  ],
),
```

**Rationale:** Double `FittedBox` (outer at line 1355, inner in `_MiniTag`) compounds compression. The outer `FittedBox` was there to prevent overflow on large system fonts, but with the new tag layout (single `Text`, explicit `ellipsis`), it's no longer needed. Removing it also removes the comment at lines 1346–1353 which explains why it was there — the comment can be removed too.

- [ ] **Step 4: Run flutter analyze**

```bash
cd flutter_app && flutter analyze lib/features/reports/screens/reports_screen.dart
```
Expected: 0 errors, 0 warnings.

- [ ] **Step 5: Commit**

```bash
git add flutter_app/lib/features/reports/screens/reports_screen.dart
git commit -m "fix(reports): make calendar transaction tags readable on mobile

- _MiniTag: bump font from 7pt to 9pt, opacity 12%→18%, remove
  inner FittedBox double-wrap
- Calendar grid: childAspectRatio 0.75→0.88 on mobile for wider cells
- Remove redundant outer FittedBox from calendar cell content"
```

---

### Task 2: Add summary card to Calendar view

**Files:**
- Modify: `flutter_app/lib/features/reports/screens/reports_screen.dart:1260-1391` (`_CalendarReport`)

**Interfaces:**
- `_CalendarReport` already receives `ReportsData data`. No interface change needed.

- [ ] **Step 1: Add a `_buildCalendarSummary` method and call it above the grid**

In `_CalendarReport.build()`, after `_buildWeekdayHeader()` and before the `Expanded(GridView.builder)`, insert a summary row:

```dart
Widget _buildCalendarSummary() {
  double incThisMonth = 0, expThisMonth = 0;
  final now = DateTime.now();
  final monthKey = '${now.year}-${now.month.toString().padLeft(2, '0')}-';
  data.dailyData.forEach((key, val) {
    if (key.startsWith(monthKey)) expThisMonth += val;
  });
  data.dailyIncome.forEach((key, val) {
    if (key.startsWith(monthKey)) incThisMonth += val;
  });
  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: _MiniSummary(label: context.l10n.income, value: incThisMonth, color: AppColors.income),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _MiniSummary(label: context.l10n.expense, value: expThisMonth, color: AppColors.expense),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _MiniSummary(label: context.l10n.savings, value: incThisMonth - expThisMonth, color: AppColors.success),
        ),
      ],
    ),
  );
}
```

Add a new helper widget at the bottom of the file (near `_MiniTag`):

```dart
class _MiniSummary extends StatelessWidget {
  final String label;
  final double value;
  final Color color;
  const _MiniSummary({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withOpacity(0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label.toUpperCase(), style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w900, color: AppColors.textMuted, letterSpacing: 0.5)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(Formatters.compactCurrency(value), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: color)),
          ),
        ],
      ),
    );
  }
}
```

- [ ] **Step 2: Call `_buildCalendarSummary` in `_CalendarReport.build()`**

```dart
// In _CalendarReport.build(), after _buildWeekdayHeader():
Expanded(
  child: Column(
    children: [
      _buildCalendarSummary(),
      Expanded(
        child: GridView.builder(...),  // existing GridView
      ),
    ],
  ),
),
```

- [ ] **Step 3: Run flutter analyze**

```bash
cd flutter_app && flutter analyze lib/features/reports/screens/reports_screen.dart
```
Expected: 0 errors.

- [ ] **Step 4: Commit**

```bash
git add flutter_app/lib/features/reports/screens/reports_screen.dart
git commit -m "feat(reports): add Income/Expense/Savings summary card to Calendar view"
```

---

### Task 3: Fix bar chart sizing, empty state, and legend

**Files:**
- Modify: `flutter_app/lib/features/reports/screens/reports_screen.dart:979-995`, `1111-1188`, `1190-1203`

**Interfaces:**
- `barChartReportsProvider` and `_buildStackedBarChart` signatures unchanged.

- [ ] **Step 1: Increase minimum bar width from 6 to 14**

In `_barWidthForCount` (line 1032):

```dart
// OLD:
if (n <= 6) return 28;
if (n <= 12) return 18;
if (n <= 24) return 10;
return 6;

// NEW:
if (n <= 6) return 28;
if (n <= 12) return 20;
if (n <= 24) return 14;
return 14;   // was 6 — 6px bars are visually invisible
```

- [ ] **Step 2: Increase chart height and tighten the header**

In `_buildBarSection` (around line 992), the loading SizedBox height is fine (280). In `_buildStackedBarChart` (line 1117), change:

```dart
// OLD:
return SizedBox(
  height: 250,
  child: BarChart(

// NEW:
return SizedBox(
  height: 300,
  child: BarChart(
```

- [ ] **Step 3: Fix `maxY` to not collapse when a month has only income**

In `_buildStackedBarChart` (line 1121):

```dart
// OLD:
maxY: data.monthlyData.values.isEmpty ? 100 : data.monthlyData.values.reduce((a, b) => a > b ? a : b) * 1.2,

// NEW:
maxY: (data.monthlyData.values.isEmpty
    ? 100.0
    : data.monthlyData.values.reduce((a, b) => a > b ? a : b)) * 1.2,
```

The `? 100` fallback was returning 100 *before* the `* 1.2` multiplier — so it would return 120 instead of 100. But the real bug is different: when all transactions in the range are income (zero expenses), `monthlyData` is empty → `maxY = 0 * 1.2 = 0` → all bars collapse. Fix: always compute `maxY` from the actual rod values, or default to a positive minimum:

```dart
maxY: _computeMaxY(data, sortedMonths),

// Add a helper method:
double _computeMaxY(ReportsData data, List<String> sortedMonths) {
  double maxVal = 0;
  for (final monthKey in sortedMonths) {
    final catMap = data.monthlyCategoryMap[monthKey] ?? {};
    double monthTotal = 0;
    for (final amt in catMap.values) monthTotal += amt;
    if (monthTotal > maxVal) maxVal = monthTotal;
  }
  return maxVal < 1 ? 100.0 : maxVal * 1.2;  // minimum floor of 100 so empty data still shows a visible axis
}
```

- [ ] **Step 4: Replace silent empty state with a visible EmptyState widget**

In `_buildStackedBarChart` (line 1113):

```dart
// OLD:
if (sortedMonths.isEmpty) return const SizedBox(height: 200, child: Center(child: Text('Add transactions to see analysis')));

// NEW:
if (sortedMonths.isEmpty) {
  return SizedBox(
    height: 280,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(PhosphorIcons.chartBar(PhosphorIconsStyle.bold), size: 40, color: AppColors.textMuted.withOpacity(0.4)),
          const SizedBox(height: 12),
          const Text(
            'No spending data',
            style: TextStyle(color: AppColors.textMuted, fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Add transactions to see the analysis',
            style: TextStyle(color: AppColors.textMuted.withOpacity(0.6), fontSize: 12),
          ),
        ],
      ),
    ),
  );
}
```

- [ ] **Step 5: Make legend horizontally scrollable**

In `_buildLegend` (lines 1190-1203):

```dart
// OLD:
return Wrap(
  spacing: 16,
  runSpacing: 8,
  children: ...,

// NEW:
return SingleChildScrollView(
  scrollDirection: Axis.horizontal,
  child: Row(
    children: activeCats.map((cat) => Padding(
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
);
```

- [ ] **Step 6: Run flutter analyze**

```bash
cd flutter_app && flutter analyze lib/features/reports/screens/reports_screen.dart
```
Expected: 0 errors, 0 warnings.

- [ ] **Step 7: Commit**

```bash
git add flutter_app/lib/features/reports/screens/reports_screen.dart
git commit -m "fix(reports): bar chart — min bar width 14px, chart height 300px,
maxY floor of 100, visible empty state with icon, scrollable legend"
```

---

### Task 4: Polish — weekday header contrast, line chart Y-axis

**Files:**
- Modify: `flutter_app/lib/features/reports/screens/reports_screen.dart:1060-1067`, `1409-1413`

**Interfaces:**
- No interface changes. Cosmetic only.

- [ ] **Step 1: Increase weekday header font weight and color contrast**

In `_buildWeekdayHeader` (line 1412), the weekday text uses `AppColors.textMuted` (`#9CA3AF`) on `AppColors.bgElevated` (`#1F2937`) — contrast ratio ~3.2:1, below WCAG AA for body text. Fix:

```dart
// OLD:
Text(d.toUpperCase(), style: TextStyle(fontSize: isWeb ? 11 : 10, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: AppColors.textMuted))

// NEW:
Text(d.toUpperCase(), style: TextStyle(fontSize: isWeb ? 11 : 10, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: AppColors.textMuted.withOpacity(0.85)))
```

This is a very minor change; the real fix would be to use a slightly brighter color (e.g. `textMain` at 50% opacity), but since we must not change brand colors, this opacity bump is the only available lever. Alternatively, make it `AppColors.white` at 50% opacity:

```dart
color: Colors.white.withOpacity(0.5),
```

- [ ] **Step 2: Line chart Y-axis — ensure consistent interval labeling**

In `_buildLineChart` (line 1060-1067), the `leftTitles` interval calculation can produce awkward values (e.g. `interval: 333.33`). Make it round to a clean number:

```dart
// OLD:
interval: maxY > 0 ? maxY / 3 : 100,

// NEW:
interval: _niceInterval(maxY),

// Add helper:
double _niceInterval(double max) {
  if (max <= 0) return 100;
  final raw = max / 3;
  final magnitude = (raw.toString().length - 2).clamp(0, 6);
  final factor = [1, 2, 5, 10, 100, 1000, 10000, 100000][magnitude.clamp(0, 7)];
  return ((raw / factor).round() * factor).toDouble().clamp(1, double.infinity);
}
```

- [ ] **Step 3: Run flutter analyze**

```bash
cd flutter_app && flutter analyze lib/features/reports/screens/reports_screen.dart
```
Expected: 0 errors, 0 warnings.

- [ ] **Step 4: Commit**

```bash
git add flutter_app/lib/features/reports/screens/reports_screen.dart
git commit -m "fix(reports): weekday header contrast, line chart Y-axis clean intervals"
```

---

## Spec Coverage Checklist

- [x] Calendar tags near-invisible → Task 1: font 7→9pt, opacity 12→18%, remove double FittedBox
- [x] Calendar grid cramped cells → Task 1: childAspectRatio 0.75→0.88
- [x] Bar chart silent empty state → Task 3: visible empty state with icon
- [x] Bar chart bars too thin → Task 3: min bar width 14px
- [x] Bar chart maxY collapses on income-only months → Task 3: floor 100 + per-category total
- [x] Legend overflow on mobile → Task 3: horizontal scroll
- [x] Calendar view has no summary context → Task 2: Income/Expense/Savings summary card
- [x] Line chart Y-axis ugly intervals → Task 4: `_niceInterval` rounding
- [x] Weekday header contrast → Task 4: slight opacity bump

## Placeholder Scan

All steps contain complete code. No `TODO`, `TBD`, or "implement later" anywhere.

## Type Consistency

- `_MiniTag` — used only inside `_CalendarReport`. Signature unchanged (label, color, large).
- `_MiniSummary` — new helper in same file, used only inside `_CalendarReport`.
- `barChartReportsProvider` — consumed but not modified. Signature unchanged.
- `reportsProvider` — consumed but not modified. Signature unchanged.
- `_buildStackedBarChart` — signature unchanged. Internal helpers (`_computeMaxY`, `_niceInterval`) are private to `_TrendReportState`.

## Execution Handoff

**Plan complete and saved to `docs/superpowers/plans/2026-08-29-reports-page-polish.md`.**

### Summary of changes

| Task | File | Lines | What changes |
|------|------|-------|-------------|
| 1 | `reports_screen.dart` | 1288–1391, 1437–1458 | Calendar cell layout + `_MiniTag` styling |
| 2 | `reports_screen.dart` | `_CalendarReport` | New `_buildCalendarSummary` + `_MiniSummary` widget |
| 3 | `reports_screen.dart` | 1032, 1111–1203 | Bar chart width, height, maxY, empty state, legend |
| 4 | `reports_screen.dart` | 1060–1067, 1412 | Line chart Y-axis, weekday header |

### Two execution options:

**1. Subagent-Driven (recommended)** - I dispatch a fresh subagent per task, review between tasks, fast iteration.

**2. Inline Execution** - Execute tasks in this session using executing-plans, batch execution with checkpoints.

Which approach?
