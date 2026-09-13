# SMS Detection — Scanning Flow Redesign

## Status: Draft (pre-implementation)

## Problem

The current SMS detection system has usability gaps:

- **No lookback control**: Hardcoded 200-message limit with no temporal scoping.
  First-time activation can auto-add years-old SMS as today's transactions.
- **No first-run experience**: User enables detection and gets a snackbar summary.
  No dedicated results page, no sense of what was found, no bulk actions.
- **No month-awareness**: People think in calendar months ("what did I spend this
  month?"), not rolling 30-day windows.
- **No progress indication**: Scan runs silently; user doesn't know how many
  messages are being processed.

## Design Decisions

### Scan controls always visible (bug fix)

**Current bug**: When the "Needs Review" tab has items, the `_PendingTab`
widget hides the "Scan SMS Inbox" and "Rescan low-confidence" buttons.
Only a `RefreshIndicator` (pull-to-refresh) is shown. User cannot manually
trigger a scan when review items exist.

**Fix**: Keep a dedicated scan bar always visible above the tab content,
regardless of which tab or whether items exist. The AppBar refresh icon
(already always visible) remains as a secondary shortcut.

### Onboarding guidance

The welcome sheet must clearly explain what the user needs to do:

**Permissions covered** (3 steps):
1. **SMS Read** — app reads transaction SMS from your inbox
2. **Notification access** — app reads banking app notifications for real-time detection
3. **Battery exemption** — ensures detection works even when phone is idle

**What happens after**:
4. Scan picks messages from your chosen date range and detects transactions
5. High-confidence ones (≥60%) auto-add as Firestore transactions
6. Low-confidence ones (35-59%) land in "Needs Review" for your confirmation
7. Unrecognized ones show a `?` badge — tap to teach the parser

### Lookback model: calendar-month-based

Users track expenses per calendar month. The lookback selector offers:

| Option | Coverage | Use case |
|--------|----------|----------|
| **This month** (default) | 1st of current month → today | Most common — "show me what I spent this month" |
| This month + last month | 1st of last month → today | User wants wider context |
| Last 3 months | 1st of 3 months ago → today | Catch-up after period of inactivity |
| Last 6 months | 1st of 6 months ago → today | Wide catch-up |
| All time | No date filter | Full inbox scan (rare) |

All options use calendar-month anchors (1st of month N), not relative days.
"This month" on the 15th covers 15 days. "This month + last month" covers
~30-60 days. As the month rolls over, only new SMS are picked up by
incremental scans — the lookback dynamically follows the current month.

On the 15th, "This month" covers 15 days. When the month rolls over,
incremental scanning picks up the new month automatically.

### Scanning types

| Scan type | Trigger | What it does |
|-----------|---------|-------------|
| **Initial scan** | First enable + lookback selection | Full inbox scan filtered by date range |
| **Incremental scan** | "Scan Now" button, AlarmManager, WorkManager | `DATE > last_scan_timestamp` — only new messages since last scan |
| **Rescan lookback** | "Rescan lookback" button | Re-evaluates same date range with current patterns (useful after teaching) |

Only the initial scan shows the dedicated results page. Incremental/rescan show
the snackbar summary (current behavior).

## User Flows

### Flow 1: First-time enable

```
User toggles "Enable SMS Detection"
  → All 3 permissions granted (SMS read, notification, battery)
  → Full-screen onboarding appears with 3-step guide:
      Step 1: Grant permissions (SMS Read, Notifications, Battery)
      Step 2: Choose how far back to scan (default: this month)
      Step 3: Review & confirm — auto-added, needs review, or teach
  → User taps "Continue"
  → Lookback picker sheet:
      "Scan messages from when?"
      Options: This month (default) | This month + last month | Last 3 months | Last 6 months | All time
  → User taps "Start Scan"
  → Progress screen with:
      Spinner + "Scanning your messages... 87 of 156"
      Small text: "Finding transactions from this month"
  → Results page (FirstScanResultsSheet) appears:
      ┌─────────────────────────────────────┐
      │  Scan Complete — 12 found           │
      │                                     │
      │  ─── Auto-added (8) ───             │
      │  ₹499  Amazon Pay  Shopping  Sep 12 │
      │  ₹1,200 Zomato    Food     Sep 10   │
      │  ...                                │
      │                                     │
      │  ─── Needs Review (3) ───           │
      │  ₹250  [HDFC]      Uncat.   Sep 14  │
      │  ₹800  Unknown     Uncat.   Sep 8   │
      │  ...                                │
      │  [Confirm All]                      │
      │                                     │
      │  ─── Unrecognized (1) ───           │
      │  "Your a/c XX1234..."  Sep 5        │
      │  [Teach]                            │
      │                                     │
      │  [Got it]                           │
      └─────────────────────────────────────┘
  → User taps "Got it" → main SMS Detection screen
```

**Key detail**: Each auto-added item shows the SMS date (not today's date), so
the user sees "Sep 12" not the date they enabled detection.

### Flow 2: Ongoing usage

```
User opens SMS Detection screen
  → Status: "Active — monitoring new messages"
  → Last scan: "Today at 10:32 AM"
  → Two buttons: "Scan Now" | "Rescan lookback"
  → Three tabs: Added | Needs Review | Removed

User taps "Scan Now"
  → Spinner appears, scans new messages since last scan
  → Snackbar: "Scanned: 3 new — 2 added, 1 needs review"
  → Badge updates on tabs

User taps "Rescan lookback"
  → Re-evaluates whole lookback window (same date range)
  → Existing confirmed items stay confirmed (dedup by claimProcessed)
  → Previously-unrecognized items get re-parsed with current patterns
  → Snackbar: "Rescan complete — 2 newly detected"
```

### Flow 3: Teaching unlocks old SMS

```
User taught a pattern for HDFC on the Unrecognized screen
  → "Rescan lookback" button appears with a dot indicator
  → User taps it → HDFC SMS from 2 weeks ago now matches at 0.9
  → Added to "Needs Review" or auto-added if ≥ 0.6
```

## Bug Fixes

| # | Issue | Fix |
|---|-------|-----|
| 1 | "Needs Review" tab hides scan buttons when items exist (`_PendingTab` only shows list, no scan FAB/button) | Persistent scan bar above tabs — always visible regardless of tab or item count |
| 2 | No feedback if scan is running when user taps refresh | AppBar icon already shows spinner during scan. Persistent bar buttons also show disabled state. |
| 3 | No way to trigger scan from Added or Removed tabs | Persistent scan bar is visible from every tab |
| 4 | First-time enable has no explanation of what to expect | Full-screen onboarding with step-by-step guide |
| 5 | User doesn't know which permissions are needed and why | Onboarding covers all 3 permissions with explanations |

## UI Components

### FirstScanWelcomeSheet
- Full-screen onboarding, not a bottom sheet (more room for explanation)
- Title: "Automatically track expenses from SMS"
- Step-by-step explanation card:
  ```
  ┌─────────────────────────────────────────┐
  │  1. Grant permissions                    │
  │     SMS Read — scan your inbox           │
  │     Notification — read bank alerts      │
  │     Battery — keep detecting when idle   │
  │                                         │
  │  2. Choose how far back to scan          │
  │     Pick a date range (default: this     │
  │     month) — only recent SMS matter      │
  │                                         │
  │  3. Review & confirm                     │
  │     Auto-added → straight to ledger      │
  │     Needs review → you tap to confirm    │
  │     Unrecognized → teach the parser      │
  └─────────────────────────────────────────┘
  ```
- "Continue" button → opens LookbackPickerSheet

### LookbackPickerSheet
- Bottom sheet with radio-list
- "This month" pre-selected in bold
- Show approximate message count per option ("This month (~120 msgs)")
- "Start Scan" button (prominent, full-width)
- Small text: "You can change this later in Settings"

### ScanProgressSheet
- Fixed bottom sheet that stays up during scan (cannot dismiss)
- Animated circular progress indicator
- Text: "Scanning your messages... 87 of 156"
- Subtitle: "Finding transactions from this month"
- Scanned count updates in real-time

### FirstScanResultsSheet
- Full-page bottom sheet (~90% screen height)
- Header: "Scan Complete — 12 found"
- 3 sections grouped by status, each collapsible
- Section headers show count badges: "Auto-added (8)" / "Needs Review (3)" / "Unrecognized (1)"
- Each row shows: amount, merchant/sender, category (if mapped), SMS date
- "Confirm All" button in Needs Review section header
- "Teach" link in Unrecognized items (opens UnmatchedSmsScreen)
- "Got it" dismisses to main screen
- If 0 items found: shows "No transactions found in your messages" with "Try expanding lookback" option

### Persistent scan bar (always visible)
- A horizontal bar above the tab content, always visible regardless of tab/items:
  ```
  ┌─────────────────────────────────────────┐
  │ Last scan: Today 10:32 AM               │
  │ [Scan Now]  [Rescan lookback]           │
  └─────────────────────────────────────────┘
  ```
- "Scan Now" triggers incremental scan (new messages since last scan)
- "Rescan lookback" re-evaluates the chosen date range with current patterns
- Both buttons are disabled during an in-progress scan with a spinner
- The dot indicator appears on "Rescan lookback" after teaching new patterns

### AppBar (always visible)
- Refresh icon — same as current, remains as a secondary shortcut to "Scan Now"
- Badge `?` icon — unrecognized count, navigates to UnmatchedSmsScreen
- Overflow menu: Clear history, Debug

### Tab content updates
- **Needs Review tab** (when empty): Shows helper text + scan buttons (same as current empty state)
- **Needs Review tab** (when items exist): Shows item list only — scan buttons are in the persistent bar above
- **Added tab**: Shows confirmed transactions. No scan controls in tab body.
- **Removed tab**: Shows ignored/removed. No scan controls in tab body.

## Data Model Changes

Add to shared preferences / Hive:

```
last_scan_timestamp: int (epoch millis)
lookback_months: int | null (0 = this month, 1 = this + last, 3 = last 3 months, 6 = last 6 months, null = all time)
```

The `last_scan_timestamp` is used by incremental scans, AlarmManager, and
WorkManager to filter SMS with `DATE > timestamp`.

The `lookback_months` is persisted so the "Rescan lookback" button knows what
range to use. Changing it triggers a fresh scan.

## Backend / Native Changes

### SmsPlugin.kt
- `readInbox` method now accepts optional `startDate` and `endDate` params
  (epoch millis) to filter by date range
- Incremental scan passes `startDate = last_scan_timestamp`

### SmsAlarmReceiver.kt
- Change query from `limit 200` to `DATE > last_scan_timestamp`
- If `last_scan_timestamp` is 0 (never scanned), use a reasonable default
  (30 days from now)

### SmsCatchUpWorker.kt
- Same date-filtered query instead of hardcoded limit

## Edge Cases Handled

| Case | Behavior |
|------|----------|
| First activation with 5000 SMS inbox | Only scans SMS from this month (typically 50-200). Not 5000. |
| Month boundary (Sep 30 → Oct 1) | Incremental scan on Oct 1 picks up Oct 1 SMS only. "This month" lookback still refers to the current month dynamically. |
| User switches from "This month" to "Last 3 months" | Triggers a fresh scan with new range. Already-processed hashes are deduped. |
| User disables detection for 3 months, re-enables | Incremental scan catches up from last_scan_timestamp (paused). No flood. |
| Device reboot / AlarmManager fires | Uses stored last_scan_timestamp. If somehow lost, falls back to 30-day lookback. |
| No new messages found | Results page shows "No new transactions found" with option to extend lookback. |
| Scan interrupted (app killed mid-scan) | `last_scan_timestamp` is updated only after scan completes. Partial results are lost. Safe to re-scan. |

## Non-Goals

- Real-time SMS push via FCM (out of scope)
- Multi-language SMS parsing (English + Hinglish only for now)

