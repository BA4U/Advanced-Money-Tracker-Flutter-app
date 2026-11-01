# Changelog — Advanced Money Tracker

Live on Google Play: **3.2.7 (versionCode 16)**
Target Release: **3.3.0+17**

---

## [3.3.0+17] - 2026-11-01

### Added
- **Fresh Start & Total Balance Reset**: Clear past transactions from a selected timeframe (last month, past 14/30 days, or custom date range) and reset your wallet balance to zero or a custom opening amount.
- **Data Protection & CSV Backup**: Loans, debts, and savings goals are strictly preserved during fresh starts. You can export a CSV backup with one tap before any deletion.
- **AI Coach Action Cards**: Ask the AI Coach naturally to start fresh, delete last month's transactions, or reset balance, and review/confirm via interactive in-chat action cards.
- **Goal Defaults**: Goal target amount now suggests 1,000 as a quick placeholder, and target dates default to next month (~30 days).
- **Smart Auto-Categorization**: Automatic categorization into Needs, Wants, Investments, and Savings based on note keywords and user custom categories.

### Changed
- **Loans Empty State**: Upgraded empty screen copy to "Track money you lend or borrow in one clean place."
- **Reports Calendar Sizing**: Refined calendar grid proportions, dynamic 35 vs 42 cell count, and scaled typography.
- **Expense Distribution Chart**: Ring enlarged to consume 75% of chart space with responsive `LayoutBuilder`.
- **Rupee Glyph Spacing**: Upgraded currency formatting with subtle hair-space (`\u200A`) and Outfit typography.
- **Settings Navigation**: Streamlined Settings in mobile bottom bar, removing duplicate entry from mobile drawer and topbar.

### Fixed
- **Instant Save & No More Freezing**: Added 1s server-ack timeout with optimistic local cache commits across Transaction, Goal, Loan, and Scheduled modals so saving never hangs on slow networks.
- **Background Activity Logging**: Activity logs (`recordLog`) are now non-blocking and do not hold modal dismissal.
- **Calendar Day Cell Overflow**: Prevented tags from clipping or overflowing day cells when both income and expenses occur on the same day.
- **Settings Dropdown Stability**: Hardened regional, language, and billing cycle dropdown selections against unexpected or missing values.
- **Sign-Out Reliability**: Added timeout protections on external services during logout so network delays never block account sign-out.

### Security & Infra
- **Cloud Functions Node 24**: Upgraded server runtime to Node 24 with modern modular SDKs, max instance limits, and hardened authentication checks.

---

## [3.2.7+16] - 2026-09-22

### Added
- **SMS Auto-Tracking Enhancements**: Added merchant counterparty extraction and beta indicators.
- **FCM Notification Icon**: Added white silhouette notification icon for background pushes.

### Fixed
- **New User Onboarding**: Fixed issue where new signups were missing user document creation.
- **Amount Formatting**: Cleaned up unnecessary decimal zeroes across balance and list displays.
- **Plan Downgrade Execution**: Moved expired plan downgrades to reliable server-side schedules.
