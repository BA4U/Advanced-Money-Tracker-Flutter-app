# Changelog — Advanced Money Tracker

Live on Google Play: **3.3.3 (versionCode 21)**

---

## [3.3.3+21] - 2026-12-15

### Security
- **Server-side Gemini AI proxy**: Moved all Gemini AI calls (AI Coach streaming, daily AI insight, transaction parsing, and receipt scanning) to authenticated Firebase Cloud Functions (`aiGenerate` and `aiGenerateStream`) backed by Secret Manager (`GEMINI_API_KEY`). Removed client-side reads of `system_config/ai_keys` and blocked client access in Firestore rules.
- **Release signing hygiene**: Untracked `upload-keystore.jks` and `key.properties` from git.

### Fixed
- **AI transaction parser & daily insight**: Switched from retired `gemini-1.5-flash` (404) to `gemini-2.5-flash-lite` so AI parsing and daily insights work reliably again; AI Coach remains on `gemini-2.5-flash`.

---

## [3.3.2+20] - 2026-11-13

### Changed
- **Personal workspace name**: new accounts get "<First name> workspace" (e.g. "Anuj workspace") instead of "Personal Workspace", so an invite no longer says "join their Personal Workspace". The name comes from the profile name, falls back to the email, then to "My workspace" (`workspace_naming.dart`, never throws; tested). Existing accounts still holding the old default are renamed on next load (best-effort; a name the user chose is never touched).
- **Role colours**: your own workspace now has its own colour (violet); shared workspaces keep owner / admin / editor / viewer colours.
- **Invite sheet** now says what happened to the email: "Sending…", "Invitation sent to <email>", or "We couldn't email <email> — send them the link below". It reads the result the server writes after calling Resend and never claims success without it.

### Added
- **Error reporting** (`error_reporter.dart`): Android uses Crashlytics; web (which has none) writes to `error_logs`. Rate-limited, de-duplicated, never throws, sends no financial data. `onErrorLogCreated` now emails an alert via Resend, at most once per kind of error every 6 hours (recipient: `ERROR_ALERT_EMAIL`, default support@advancedmoneytracker.com).

## [3.3.2+19] - 2026-11-13

Release build of everything in the 2026-11-12 security & stability review below (merged in PR 61). Android `.aab` and the web build (`flutter_app/web_release`, which Vercel serves) are both built from this same commit, so the two show the same version. Before this, the live web app still reported 3.1.4.

## 3.3.1 / review changes - 2026-11-12 — security & stability review (changes made by Claude Fable 5.2)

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

### Fixed on a real device, 2026-11-13 (app — needs a new Android build)
- **Networks with broken IPv6** (`Ipv4FallbackProxy.kt`, new): on a Wi-Fi that hands out IPv6 addresses it cannot route, Firebase sign-in timed out (35 s, twice) and Firestore never reached its backend, while IPv4 to the same host connected instantly. Android ignores the old `java.net.preferIPv4Stack` workaround. The app now probes at start and on every network change; only when IPv6 is dead and IPv4 works does it route Firebase/Google/RevenueCat HTTPS through a loopback tunnel that dials IPv4 first (TLS stays end-to-end). Healthy networks are untouched. Verified on the phone: probe detected the dead IPv6 and Firestore got server responses about 1 s after launch (before: never). The earlier experimental gRPC flags were removed — they did not help.
- **Accounts with no profile document could never get one**: when another queued write made the profile "exist" only in the local cache, sync used `update()`, which the server rejected on every launch. It now uses a merge-set, which creates the doc when missing and only adds missing fields otherwise. Verified on the phone: the "Sync Error: permission-denied" is gone.
- **Still to verify:** a full Google sign-in on the broken network with this build, and a long foreground session (the test phone kept locking after a few seconds, which cuts the app's network).

### Product tour and review prompt (2026-11-13, app — needs a new Android build)
- **Product tour after "delete account → sign up again"**: the "tour seen" flag was stored once per phone, so a new account on the same phone never got the tour. It is now stored per account, cleared on account deletion, and a brand-new account always gets the tour. Existing users who already finished it are not shown it again.
- **Rating prompt at the right time** (`in_app_review_service.dart`): Google's rating card is requested directly, only after a happy moment — a goal reaching 100% (once per goal) or the 5th/25th/100th/250th/500th logged transaction — and never in the first 2 days, at most once per 30 days, 3 times ever.
- **Private feedback card** (`feedback_prompt.dart`, new): "How can we make this better for you?" appears on the dashboard at a neutral moment (after a week and 8 opens, at most twice, 90 days apart) and writes to `user_feedback`. It is deliberately NOT chained to the rating prompt: Google Play forbids asking "do you like the app?" before the rating card, so the "ask first, then route happy users to the store" design was rejected on purpose — do not add it.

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
