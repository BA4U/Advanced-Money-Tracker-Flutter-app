# Changelog — Advanced Money Tracker

Live on Google Play: **3.2.7 (versionCode 16)**
Target Release: **3.3.0+17**

---

## [Unreleased] - 2026-11-12 — security & stability review (changes made by Claude Fable 5.2)

Backup of the state before these changes: git tag `backup-before-review-fixes-2026-11-12`.
Branch: `fix/security-review-2026-11-12`. **Deployed 2026-11-13:** Firestore rules, `revenuecatWebhook`, `onInviteCreated`. **Not yet released:** the app changes (Play Store build and web deploy).

### Security (firestore.rules — takes effect only after `firebase deploy --only firestore:rules`)
- **Workspace leave**: a member leaving can change only their own member entry. Previously the same write could change the owner, remove other members or alter the balance.
- **Workspace join**: a joiner can add only their own entry and must take the role the invite grants (was: any self-chosen role, including admin).
- **AI quota**: `aiUsageCount` and `lastAiUsageDate` are now protected fields; a user can no longer reset their own daily AI counter.
- **User profiles**: queries over `users` are denied (single-document reads still work), so other users' emails, plans and push tokens cannot be enumerated.
- **Notifications**: a client can create a notification only for itself, plus the fixed-shape "Invitation Declined" notice. Previously anyone could push arbitrary text to any user.
- New emulator test `firestore-tests/security.test.js` — 34 allow/deny cases, all passing, alongside the existing `rules.test.js`.

### Fixed (app — needs a new Android build and a web deploy)
- **Deleting a shared workspace** no longer wipes the data and then fails. It checks ownership before deleting anything and only cleans up the owner's own profile.
- **Web**: Crashlytics (which has no web implementation) is no longer called on web from the global error handlers, the route observer or profile sync.
- **Invites**: the client no longer looks the invitee up or creates their notification; `onInviteCreated` already does both server-side. A failed "declined" notice no longer shows an error.

- **Shared workspaces no longer vanish on a slow start** (found on a real device 2026-11-13): a transient Firestore "unavailable"/timeout while loading a workspace is now retried with backoff instead of being treated like "access removed".

### UNVERIFIED — test before release (2026-11-13)
- `MainApplication.kt` sets gRPC "Happy Eyeballs" environment flags so Firestore races IPv4 against IPv6. Reason: on the test phone IPv6 to Google is dead (IPv4 connects instantly), Firestore reported "Could not reach Cloud Firestore backend" on every start, and Android ignores the older `java.net.preferIPv4Stack` workaround. **Not yet proven to help** — the phone was signed out before a logged-in start could be observed. Remove it if it does not.
- **Known, not fixed:** on that same network Google sign-in fails — `signInWithCredential` timed out at 35 s twice (Firebase Auth has no IPv4 preference setting).

### Fixed (functions — needs `firebase deploy --only functions:revenuecatWebhook`)
- **RevenueCat webhook** verifies the signature against the raw request body with a constant-time compare (the old re-serialised form is still accepted).

### Deliberately NOT changed
- Gemini API keys are still readable by signed-in users (`system_config/ai_keys`) because the app calls Gemini directly. Closing this means moving AI calls into Cloud Functions and re-testing the AI features on a real account.
- The router is still rebuilt on every auth/sync change (touches the verified login flow).
- The webhook still skips verification when `REVENUECAT_SIGNING_SECRET` is unset — failing closed could stop purchase syncing if the secret is not set in production. Confirm it is set, then make it fail closed.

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
