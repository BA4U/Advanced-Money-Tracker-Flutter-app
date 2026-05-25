# Dashboard and Logs Refinement

## Goal
Enhance dashboard analysis with time-filtering, improve pie chart visuals, refine category logic, and add detail views to activity logs.

## Tasks
- [ ] Task 1: Update `dashboardDataProvider` and `DashboardScreen` to handle `timeRange` (Week, Month, All Time) → Verify: State updates based on toggle.
- [ ] Task 2: Refactor `DashboardPieChart` visuals → Verify: Arrow labels do not overlap and are properly spaced on the emulator.
- [ ] Task 3: Implement category priority logic → Verify: Dashboard and modals only use custom workspace categories if available.
- [ ] Task 4: Enhance `ActivityLogsScreen` with detail view → Verify: Clicking a log opens a modal with full JSON/structured details.
- [ ] Task 5: Audit and test Invitation functionality → Verify: Invitations can be sent, viewed, and accepted in the UI.

## Done When
- [ ] Dashboard balance and analysis filter by Week/Month/All Time.
- [ ] Spending Analysis chart is visually balanced without overlaps.
- [ ] Activity logs are interactive and informative.
- [ ] Category system feels logical and scoped to the workspace.
- [ ] Invitations flow is verified.
