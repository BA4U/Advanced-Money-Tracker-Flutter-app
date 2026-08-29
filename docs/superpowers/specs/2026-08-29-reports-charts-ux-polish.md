# Reports Page — Charts UX Polish Spec

> **Status:** Draft → Pending user review

**Spec for:** `flutter_app/lib/features/reports/screens/reports_screen.dart`
**Date:** 2026-08-29
**Goal:** Fix axis label overlap, proper bar sizing with scrolling, and month-to-month comparison UX in the Reports page charts.

---

## 1. Problem Statement

The Reports page has two chart views:

1. **Line chart** (`_buildLineChart`) — daily spend over time
2. **Stacked bar chart** (`_buildStackedBarChart`) — monthly spend grouped by category

Both have rendering issues:

- **X-axis labels** overlap on mobile (7 labels, too wide for available width)
- **Y-axis intervals** are not rounded to clean numbers (e.g. `₹33,333` instead of `₹30K`)
- **Bar chart bars** shrink to 6px wide for 24+ months — invisible and untappable
- **No comparison aid** — users cannot tell at a glance if this month is better or worse than last month
- **Empty states** are ambiguous — users can't tell if data is loading, missing, or just zero

---

## 2. Design Decisions

### 2a. Bar Chart Layout — Fixed Width + Horizontal Scroll

**Problem:** `BarChart` in fl_chart fits all bars inside the available width by shrinking bar width. With 24 months at 6px each, bars are invisible.

**Solution:** Wrap the `BarChart` widget in a horizontally scrollable container (`SingleChildScrollView` with `scrollDirection: Axis.horizontal`). Each bar gets a **minimum width of 20px**. The scrollable container's width equals the screen width, so the chart naturally scrolls when it exceeds it.

```dart
// Conceptual structure
SingleChildScrollView(
  scrollDirection: Axis.horizontal,
  child: SizedBox(
    width: max(screenWidth, monthCount * (barWidth + gap)),
    height: 300,
    child: BarChart(BarChartData(...)),
  ),
)
```

**Gap between bars:** 8px fixed.
**Bar width:** `max(20, (availableWidth - (monthCount - 1) * 8) / monthCount)` — grows larger when fewer months.

**User benefit:** Every bar is always tappable and readable. User can swipe to explore long ranges without losing fidelity.

---

### 2b. X-Axis Labels — Rotation (mobile) + Smart Skip (web)

**Mobile** (width < 600dp): Rotate month labels 30° counter-clockwise. This triples the horizontal space available per label without reducing the number of labels shown.

```dart
bottomTitles: AxisTitles(
  sideTitles: SideTitles(
    rotateAngle: -30,  // degrees
    showTitles: true,
    reservedSize: 32,  // enough height for rotated text
    getTitlesWidget: (v, m) => Transform.rotate(
      angle: -0.52,  // -30 degrees in radians
      child: Text('Mar', style: ...),
    ),
  ),
),
```

**Web** (width >= 600dp): Show every 2nd month label to avoid crowding. The first month always shows.

```dart
getTitlesWidget: (v, m) {
  int idx = v.toInt();
  if (idx >= sortedMonths.length) return const SizedBox.shrink();
  // Web: skip every other
  if (!isWeb && idx % 2 != 0 && idx != 0) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(_getMonthName(sortedMonths[idx].split('-')[1]),
      style: const TextStyle(color: AppColors.textMuted, fontSize: 10)),
  );
}
```

**Always use 3-letter abbreviation** (`Jan`, `Feb`, `Mar`) — never the full month name.

**User benefit:** Labels never overlap on any screen size. Rotation on mobile is a standard pattern (used by Google Calendar, Apple Calendar).

---

### 2c. Y-Axis — Smart Interval + Clean Numbers

**Problem:** `maxY / 3` produces awkward intervals like `33333.33`.

**Solution:** Compute a clean interval that rounds to a human-readable number:

```dart
double _niceInterval(double maxY) {
  if (maxY <= 0) return 100;
  final rawInterval = maxY / 4;  // 4 steps instead of 3 → more breathing room
  final magnitude = rawInterval == 0 ? 0 : (rawInterval.toString().length - 2).clamp(0, 6);
  final factors = [1, 2, 5, 10, 100, 1000, 10000, 100000];
  final factor = factors[magnitude.clamp(0, factors.length - 1)];
  final rounded = (rawInterval / factor).round() * factor;
  return rounded.toDouble().clamp(1, double.infinity);
}
```

**Example outputs:**

| maxY | rawInterval | niceInterval |
|------|-------------|--------------|
| 12500 | 3125 | 5000 |
| 33333 | 8333 | 10000 |
| 95000 | 23750 | 20000 |
| 1200000 | 300000 | 200000 |

**Always show at least 3 labels** — if the nice interval is too coarse, halve it until 3+ labels fit.

**User benefit:** Labels like `₹10K` / `₹20K` / `₹30K` are instantly scannable. Users don't need to parse `₹12,500`.

---

### 2d. Month-to-Month Delta Badge

**Problem:** Users see a bar chart but can't tell if they're improving or regressing without mentally calculating last month vs this month.

**Solution:** Show a delta badge above each bar showing the percentage change vs the previous month with a colored arrow.

**Badge design:**
- Position: directly above the bar, vertically centered in the space between bar top and chart top edge
- Format: `↑ 12%` (green) or `↓ 8%` (red) using `▲` / `▼` Unicode characters or `PhosphorIcons`
- Font: 9pt, bold, `AppColors.income` (green) or `AppColors.expense` (red)
- First month: no badge (no previous month to compare)
- Zero-previous-month: if the previous month had 0 spending and current month has >0, show `—` (dash) in textMuted
- Month with no data: draw a dashed-outline bar at 0 height, no badge

**Implementation note:** The delta is computed from the sorted `monthlyData` map. For the i-th month in `sortedMonths`, compare `monthlyData[sortedMonths[i]]` vs `monthlyData[sortedMonths[i-1]]`.

```dart
// Inside bar group building loop:
double delta = 0;
bool hasDelta = false;
if (i > 0) {
  final prevKey = sortedMonths[i - 1];
  final prevVal = data.monthlyData[prevKey] ?? 0;
  final currVal = currentY;  // top of stack
  if (prevVal > 0) {
    delta = ((currVal - prevVal) / prevVal) * 100;
    hasDelta = true;
  }
}
```

The badge is rendered as a separate `ExtraLines` or as an annotation widget positioned above the bar group.

**fl_chart approach:** Use `BarChartRawChartData.extraLinesData` or overlay the badge as a custom widget via `BarTouchTooltipData`. The cleanest approach is to build a separate list of delta badges positioned absolutely above the chart using a `Stack` wrapper:

```dart
Stack(
  children: [
    SizedBox(width: chartWidth, height: 300, child: BarChart(...)),
    ..._buildDeltaBadges(sortedMonths, data),  // positioned widgets
  ],
)
```

Each badge is a `Positioned` widget with `left` computed from `(barGroupIndex * (barWidth + gap) + barWidth/2 - badgeWidth/2)`.

**User benefit:** At a glance, green-up means you're spending more (bad for savings, good for investment). Red-down on expenses means you're managing better. This is the single highest-impact UX improvement.

---

### 2e. Zero-Data Month Handling

**Problem:** If a month has zero transactions, `monthlyCategoryMap` has no entry for it, and the bar is skipped entirely — creating gaps in the timeline that confuse users.

**Solution:** When building `barGroups`, if a month has no data:
- Draw a dashed-outline bar at 0 height (or minimal height of 4px)
- No delta badge
- Label still shown on X-axis

```dart
final hasData = (data.monthlyCategoryMap[monthKey] ?? {}).isNotEmpty;
final barHeight = hasData ? currentY : 4.0;
final isDashed = !hasData;
```

fl_chart supports `borderRadius: BorderRadius.only(topLeft: ..., topRight: ...)` but not dashed borders natively. Use a custom `BorderSide` with `strokeAlign: BorderSide.strokeAlignInside` and `style: PaintingStyle.stroke` for the outline.

**User benefit:** Timeline continuity — users see all months on the X-axis, even empty ones, and can track the passage of time visually.

---

### 2f. Line Chart — X-Axis Rotation

Apply the same mobile rotation logic to the line chart X-axis. On mobile, rotate labels -30°. On web, show every 2nd or 3rd label based on data density.

---

## 3. Components to Add/Modify

### New Methods in `_TrendReportState`

| Method | Purpose |
|--------|---------|
| `_niceInterval(double maxY)` | Round Y-axis interval to clean human-readable number |
| `_computeMaxY(ReportsData data)` | Compute maxY with floor of 100 |
| `_buildDeltaBadges(List<String> sortedMonths, ReportsData data)` | Returns `Positioned` widgets for MoM deltas |
| `_barWidthForRange(int monthCount, double availableWidth)` | Compute bar width, never below 20px |

### New Widget in `_MiniTag` region

| Widget | Purpose |
|--------|---------|
| `_DeltaBadge` | Shows `↑ 12%` / `↓ 8%` with color |

### Modifications to Existing Methods

| Method | Change |
|--------|--------|
| `_buildStackedBarChart` | Wrap in `SingleChildScrollView`, add delta badge stack |
| `_buildLineChart` | Add rotation for mobile X-axis labels |
| `_buildBarSection` | Pass `isWeb` flag down, use scrollable container |
| `_buildBarSection.loading` | Height 300 (was 280) |

---

## 4. Layout Structure

### Bar Chart Section (proposed)

```
┌─────────────────────────────────────────┐
│  [6M] [1Y] [2Y] [All]     ← range selector (existing)
│                                         │
│  ┌─ chart container (scrollable) ─────┐│
│  │                                    ││
│  │  Δ+12%  Δ-8%  Δ+3%   Δ+25%       ││  ← delta badges (new)
│  │   ████   ████   ████   ████       ││  ← bars
│  │   Jan    Feb    Mar    Apr        ││  ← rotated labels (mobile)
│  └────────────────────────────────────┘│
│                                         │
│  ● Food  ● Transport  ● Shopping  ...  │  ← legend (horizontal scroll)
└─────────────────────────────────────────┘
```

### Line Chart X-Axis (proposed)

```
Mobile:  [Jan] [Feb] [Mar]  → labels rotated -30°
Web:     Jan   Mar   May   Jul  → every 2nd label
```

---

## 5. Acceptance Criteria

- [ ] Bar chart wraps in `SingleChildScrollView` — user can scroll horizontally on all range settings (6mo/1yr/2yr/all)
- [ ] No bar is narrower than 20px at any range setting
- [ ] X-axis labels never overlap on a 360dp phone or a 1440dp desktop
- [ ] Y-axis labels show clean numbers (e.g. ₹10K not ₹12,500)
- [ ] Delta badge appears above each bar (except the first month)
- [ ] Green `↑` for increase vs previous month, red `↓` for decrease
- [ ] Months with no transactions show a dashed-outline placeholder bar
- [ ] Empty state shows: "No transactions found. Try a different range."
- [ ] Line chart X-axis labels rotate -30° on mobile, skip every other on web
- [ ] All changes confined to `reports_screen.dart` — no new packages
- [ ] `flutter analyze` passes with 0 errors

---

## 6. File Map

```
flutter_app/lib/features/reports/screens/reports_screen.dart
  ├── _buildLineChart()      ← rotate X-axis labels on mobile
  ├── _buildStackedBarChart() ← scrollable container + delta badges
  ├── _buildBarSection()      ← scrollable container wrapper
  ├── _buildBarSection.loading() ← height 300
  ├── _buildBarSection.error()   ← updated empty message
  ├── _buildLegend()          ← horizontal scroll (already planned)
  ├── _niceInterval()         ← NEW helper
  ├── _computeMaxY()           ← NEW helper (also fixes maxY collapse bug)
  ├── _barWidthForRange()     ← NEW helper
  ├── _buildDeltaBadges()      ← NEW method
  ├── _DeltaBadge widget       ← NEW inline widget
  └── _MiniTag                ← Task 1: 7pt→9pt, opacity 12→18%
```

---

## 7. Constraints

- Do NOT change `AppColors` values
- Do NOT change data-fetching logic in `reportsProvider` or `barChartReportsProvider`
- Do NOT add new packages — use existing fl_chart APIs
- Keep `_buildStackedBarChart` as the primary chart widget
- The `reports_screen.dart` file is the only file touched
