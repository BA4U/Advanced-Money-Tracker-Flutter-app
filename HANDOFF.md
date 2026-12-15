# Handoff — Advanced Money Tracker

**One-page state of the project.** Read this first, then `CLAUDE.md` (which lists
the "do not touch without asking" areas). Update this file whenever you ship a
release or finish a significant piece of work — it is the only place that says
what is live, what is next, and what is deliberately unfinished.

> **Last updated:** 2026-12-15 · app version **3.3.3+21** (published to Google Play Production)

---

## 0. Pending work from 2026-11-12 (security & stability review, Claude Fable 5.2)

Full list in `CHANGELOG.md` under **[Unreleased] - 2026-11-12**. On branch
`fix/security-review-2026-11-12`; pre-change backup is the git tag
`backup-before-review-fixes-2026-11-12`. `pubspec.yaml` is at **3.3.3+21**
(merged with `chore/functions-node24` on 2026-12-15).

**Update 2026-12-15:** `3.3.3+21` (server-side Gemini AI proxy `aiGenerate`/`aiGenerateStream`, `system_config/ai_keys` lockdown, `gemini-2.5-flash-lite` model update, and `Ipv4FallbackProxy`) is published on Google Play Production and merged into `main`. Deploy functions with `firebase-tools@latest` — 13.x rejects Node 24.
Web is served from the committed `flutter_app/web_release` (Vercel project
`advanced-money-tracker-flutter-app`); builds from `main` show as *Preview*, so production
must be promoted in Vercel — the live domain still reported 3.1.4 at last check.

**Not yet done — in this order:**
1. ~~Deploy Firestore rules~~ — **done 2026-11-13 & 2026-12-14** (`system_config/ai_keys` locked down).
2. ~~Deploy `revenuecatWebhook` + `onInviteCreated`~~ — **done 2026-11-13**; `aiGenerate` / `aiGenerateStream` deployed **2026-12-14**.
3. ~~New Android build (`3.3.3+21`)~~ — **published to Google Play Production 2026-12-15**.
4. Still open: router rebuild on auth change, webhook fail-open when its secret is unset.

The emulator needs Java 21+ with current firebase-tools; on this Mac (JDK 17)
the tests were run with `firebase-tools@13.35.1`.

---

## 1. Where the project stands

| | |
|---|---|
| **Live on Play Store** | **3.2.7 (versionCode 16)** |
| **Next release (this build)** | **3.3.0 (versionCode 17)** — built and signed, ready to upload |
| **Platforms** | Android (Play Store) · Web · iOS not shipped |
| **Repo root** | `Advanced-Money-Tracker-Flutter-app` |
| **App code** | `flutter_app/` · Branch `main` |
| **Package ID** | `com.advancedmoneytracker.advanced_money_tracker` |

---

## 2. What's in 3.3.0 (versionCode 17)

Major feature and platform maintenance release merging Cloud Functions Node 24 runtime, sign-out hardening, fresh start capabilities, and report calendar stability.

**Features**
- **Fresh Start & Total Balance Reset**:
  - Settings UI under "Data & Workspace Reset" to clear past transactions by timeframe (last month, past 14/30 days, custom date range) with a total balance reset to 0 or target amount.
  - Strict preservation: Loans, debts, and savings goals are completely protected.
  - One-tap CSV backup export before permanent deletion.
  - AI Coach interactive Action Proposal card for conversational reset requests with confirmation.
- **Goal Modal Polish**:
  - Replaced `0.00` placeholder with `1000`.
  - Default target date set to ~30 days in the future (next month).
- **Loan Empty State Polish**:
  - Meaningful, short copy: "Track money you lend or borrow in one clean place."
- **Smart Auto-Categorization**:
  - Local heuristic categorization for fast matching and suggestions.

**Crash & Stability Fixes**
- **Reports calendar cell overflow**: Tag column in day cell wrapped with `Flexible` + `FittedBox(scaleDown)` + `ConstrainedBox` so days with both income and expense tags never overflow fixed aspect-ratio grid cells on compact screens.
- **Sign-out hardening**: Added 3s timeouts on FCM token removal, RevenueCat logout, and Google Sign-In with rethrow on Firebase Auth signOut failure to prevent hangs on device network issues.
- **Settings dropdown null-safety**: Graceful fallback in `_buildDropdown` and bounds verification for currency, language, and monthly cycle start day.

**Cloud Functions (functions/)**
- Upgraded runtime to **Node 24** (`firebase-functions` 7.4.0, `firebase-admin` 14.5.0).
- Modular imports: `firebase-admin/app`, `firebase-admin/firestore`, `firebase-admin/messaging`.
- Google GenAI SDK migration to `@google/genai` (2.24.0) with unified `geminiModel` compatibility shim.
- Global option `setGlobalOptions({ maxInstances: 5 })` applied to protect free tier and prevent runaway instances.
- Daily AI usage quota reset preservation on date change.

---

## 3. What was in 3.2.7 (versionCode 16)

Crashlytics triage on top of the SMS auto-tracking feature that shipped in
3.2.6, plus an app-wide amount-formatting change.

**Crash / stability**
- **Riverpod self-dependency (real crash, fixed).** `_autoAddTransaction` in
  `sms_detection_providers.dart` read its own provider
  (`smsDetectionServiceProvider`) from inside that provider's own callback,
  tripping riverpod's `'A provider cannot depend on itself'` assert. Asserts are
  stripped in release, so this only crashed debug/profile builds — but it
  crashed them every time a high-confidence SMS auto-added. Now goes straight to
  `smsDetectionRepositoryProvider.markConfirmed(...)`.
- **RenderFlex overflows are no longer reported as fatal.** `main.dart`'s global
  `FlutterError.onError` routes anything containing `overflowed` to
  `recordFlutterError(details, fatal: false)`. A 6px layout clip was counting 54
  "crashes" against crash-free-users in Play Console and burying real crashes.
- **Route breadcrumbs added.** `_CrashlyticsRouteObserver` in `app_router.dart`
  sets the `current_route` custom key and logs a breadcrumb on every push/pop/
  replace. Overflows are caught globally, so the only stack frame Crashlytics
  ever saw was `main.dart` — now the report names the screen.
- **Reports calendar cell** (`reports_screen.dart`): day tags wrapped in
  `Flexible` / `FittedBox(scaleDown)` so a day carrying both an income and an
  expense tag shrinks instead of overflowing the fixed `childAspectRatio: 0.75`
  cell. **This is the leading candidate for the 6.3px overflow, not a confirmed
  fix** — see §5.
- **FCM notification icon.** Added `default_notification_icon` →
  `@drawable/ic_stat_notify` to `AndroidManifest.xml`. Background/terminated
  pushes were falling back to the full-colour launcher icon, which Android
  silhouettes into a white blob. (The separate `invalid_icon @mipmap/ic_launcher`
  Crashlytics issue was **already fixed** before 3.2.6 — the only remaining
  reference is in the unused `AndroidManifest_backup.xml`.)

**Display**
- **Amounts drop a meaningless `.00` everywhere.** `₹50` instead of `₹50.00`,
  while `₹50.25` keeps its paise. The rule lives in
  `Formatters.number` / `Formatters.amountInput` (`lib/core/utils/formatters.dart`)
  and every display path routes through it — transaction lists, dashboard,
  reports, compact `1K`/`1.5L` labels, the PDF export, local notifications, and
  the prefilled amount text fields. Covered by `test/formatters_amount_test.dart`.
  **Use `Formatters.number` for anything shown on screen and
  `Formatters.amountInput` for anything that goes into a `TextField`** — the
  latter omits grouping commas, which `double.parse` cannot read back.

**Account creation / billing**
- **New signups produced an Auth account and nothing else.** `firestore.rules`
  has required `aiUsageCount == 0` on `users/{uid}` create since 2026-07-05,
  and no shipped client ever wrote that field, so the create was denied — and
  since `ensurePersonalWorkspace` runs straight after, no workspace was created
  either. Affected **every build from versionCode 5 to 15**. The client fix
  (`f1d2ae8`) was committed 2026-09-13 but first ships here.
- `syncUserProfile` now reports failures to Crashlytics instead of returning a
  silent `false`. The silence is why this was found by noticing an empty
  collection rather than by an alert.
- `ensurePersonalWorkspace` no longer writes its workspace pointer as a bare
  two-field merge-set: on a missing user doc that is a CREATE, which the rules
  reject, leaving an account with a workspace but no user doc. It seeds the
  full template when the doc is missing and writes the pointer only when it
  exists. **Do not "simplify" that branch** — resending `tier`/`aiUsageCount`/
  `aiDailyLimit` on every login reads as *changing* protected fields and would
  fail login for every paid user.
- **Expired plans now downgrade on the server.** All three client downgrade
  paths wrote protected fields, so all three were denied and all three
  swallowed it; no plan had ever been downgraded. Replaced by
  `downgradeExpiredPlans` (daily sweep) and `downgradeMyExpiredPlan`
  (callable, own account, re-checks expiry server-side) in `functions/index.js`.

**Cloud Functions runtime upgrade (deployed 2026-09-26)**
- Runtime moved **Node 20 → Node 24**. Node 20 is decommissioned on
  **2026-10-30**; after that date functions on it stop being deployable and
  then stop running. Node 24 is Google's recommended runtime (deprecates
  2028-04-30, decommissions 2028-10-31). Node 22 was the other option but buys
  only one extra year. Node 26 exists but is Preview — do not use it.
- `firebase-functions` 6.6.0 → **7.4.0**, `firebase-admin` 12.7.0 → **14.5.0**.
  firebase-admin 14 requires Node 22+, so the runtime bump was not optional.
- **firebase-admin 14 removed the legacy dot-namespace.** `admin.firestore()`,
  `admin.messaging()` and `admin.firestore.FieldValue` are all `undefined` now
  — this fails at runtime, not at deploy, so nothing warns you. `index.js` now
  imports `firebase-admin/app`, `firebase-admin/firestore` and
  `firebase-admin/messaging` directly. Any new code must do the same.
- firebase-functions 7 also removed `functions.config()`; this project already
  used `defineSecret`, so nothing changed there.
- Verified: all 23 functions load on Node 24 locally, deployed clean, and
  `firebase functions:list` reports `nodejs24` for every one.

**Gemini SDK migration (in the repo, NOT yet deployed)**
- `@google/generative-ai` is deprecated — Google ended all support on
  2025-11-30. Replaced with the unified `@google/genai` 2.24.0.
- The swap is behind a `geminiModel(apiKey, modelName)` shim in `index.js` that
  keeps the old `model.generateContent(prompt)` → `result.response.text()`
  surface, so `getFinancialAdvice`, `parseTransaction` and `scanReceipt` are
  byte-for-byte unchanged and the model names are untouched (see CLAUDE.md on
  why those model choices must not drift).
- **Not deployed.** It touches the AI paths CLAUDE.md marks verified-working,
  and it has not been exercised against the live Gemini API. Deploy with
  `firebase deploy --only functions` and then check one AI Coach reply, one
  voice-parse and one receipt scan on a real account before calling it done.
- Worth checking at the same time: `gemini-1.5-flash` is itself a retired model
  family for new projects. It still answers for this project, but a move to a
  2.5-family model is a separate, tested change — not a drive-by.

**SMS auto-tracking improvements (shipped in 3.2.6, context for anyone reading)**
- Future-dated SIP/EMI notices ("₹5,000 will be debited on the 5th") are
  classified `future_notice` and no longer create a transaction.
- Notifications say "Money received" / "Spend detected" with the amount, instead
  of "Transaction added".
- Counterparty extraction (`counterparty_extractor.dart`) names the merchant or
  person instead of the bank where possible.
- "BETA" chip next to the Settings toggle and in the detection screen app bar.
- Ignored items can be restored to Review (`restoreToPending`).
- Detections at ≥85% confidence display as **100%**.

---

## 3. How to cut a release

```bash
cd "E:\Advanced Money Tracker app Android and IOS\flutter_app"
flutter analyze lib          # must report 0 errors (warnings are pre-existing debt)
flutter build appbundle --release --no-tree-shake-icons
```

- Output: `flutter_app/build/app/outputs/bundle/release/app-release.aab`
- **Play Store takes the `.aab`, not an APK.** Build an APK
  (`flutter build apk --release`) only for sideload testing.
- **Bump `version:` in `flutter_app/pubspec.yaml` first** — Play rejects a
  duplicate versionCode. Format `<name>+<code>`; the code must always increase.
- Signing is automatic via `android/key.properties` + `android/app/upload-keystore.jks`.
  Credentials are in `RELEASE_DETAILS.md`. **Losing that keystore means never
  being able to update the app again** — keep it backed up off this machine.

### Environment gotchas (these have each cost a build)
- **Flutter SDK is not on PATH.** It lives at `C:\tools\flutter\bin`. Prepend it.
- **JDK comes from Android Studio's JBR, currently 25.0.3.** There is no
  standalone JDK on this machine — `C:\Program Files\Java` holds only a JRE 8,
  and an earlier note in this file claiming a Temurin 21 at
  `C:\Program Files\Eclipse Adoptium\...` was wrong: that path does not exist.
  Builds work because the project is on **Gradle 9.0**, which reads JDK 25
  version strings fine. (Gradle 8.14 could not — that was the old
  `IllegalArgumentException: 25.0.2` failure.) Anything else needing Java, such
  as the Firestore emulator, wants Java 21+, so point it at the JBR:
  `$env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"`.
- **`--no-tree-shake-icons` is mandatory.** The vendored
  `packages/phosphor_flutter_local` builds `IconData` non-constantly, and
  Flutter refuses to tree-shake icon fonts when it sees that
  (`Target aot_android_asset_bundle failed`). Cost is ~3MB of Phosphor font
  files shipped whole. Making `phosphor_icon_data.dart` const would remove the
  need for the flag.
- **`flutter analyze` with no path reports ~9,500 issues** from the vendored
  `packages/phosphor_flutter_local/example/` — not app code. Always analyze
  `lib` specifically.
- Gradle occasionally fails on a file lock. Retrying usually works.

### Testing firestore.rules before deploying

`firestore-tests/` runs the rules against the Firestore emulator. A denied
write is invisible to the app — it is swallowed and the user just ends up with
missing data — so rule changes get proved, not eyeballed.

```bash
cd "E:/Advanced Money Tracker app Android and IOS/firestore-tests"
$env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"
npx firebase emulators:exec --only firestore --project demo-amt "node rules.test.js"
```

It runs the same cases against both the committed rules and the working copy,
and fails if the working copy stops rejecting a tier escalation or a quota
grant. Port 8089, so it does not collide with anything on 8080.

---

## 4. Version ledger

| Version | Code | What it was |
|---|---|---|
| 3.2.7 | 16 | New-signup fix (no user doc/workspace), server-side plan expiry, Crashlytics triage, amounts drop trailing `.00` |
| 3.2.6 | 15 | SMS auto-detection, notification detail diff, battery exemption |
| 3.1.9 | 11 | Biometric app lock, live workspace avatars |
| 3.1.8 | 10 | Release size 155MB → 81MB |
| 3.1.8 | 8–9 | Workspace invitation UX |
| 3.1.6 | 6–7 | Welcome screen, adaptive icon, splash timing |
| 3.1.4 | 4–5 | Premium bypass / AI quota security fixes; `.env` unbundled |
| 3.0.x | 1–3 | Crash audit, offline sync, AI Coach streaming |

---

## 5. Open work — read before picking something up

**Unverified in this release**
- **The 6.3px overflow fix is a candidate, not a confirmation.** The test device
  dropped off wireless ADB before it could be reproduced. The route breadcrumb
  was added precisely so the *next* Crashlytics occurrence names the screen. If
  it still appears in 3.2.7, read `current_route` on the new report first.
- Nothing in 3.2.7 has been verified on a physical device.

**Blocking — must happen alongside this release**
1. **Apply and deploy the rules patch.** `firestore-rules-user-create.patch` in
   the repo root relaxes the `users/{uid}` create rule to accept an *absent*
   `aiUsageCount`/`aiDailyLimit` (a wrong value is still rejected, so nobody can
   mint quota). Without it, anyone still on an old build keeps failing signup —
   the client fix only helps people who update.
   `git apply firestore-rules-user-create.patch` then
   `firebase deploy --only firestore:rules`.
2. **Deploy the functions:** `firebase deploy --only functions:downgradeExpiredPlans,functions:downgradeMyExpiredPlan`.
   Until then the client's downgrade call fails harmlessly and expired plans
   stay un-downgraded, exactly as before.
3. **Back-fill the accounts already broken.** Users with an Auth record and no
   `users/{uid}` doc self-heal the next time they open a build carrying this
   fix, because the local `profile_synced_<uid>` flag is only set on success.
   Anyone who does not update stays broken until the rules patch is deployed.

**Highest-leverage next SMS work (not yet authorised)**
- **`debited by Rs 9400.00` word-order gap.** Roughly 57 messages sit in the
  Review tab at 40–59% confidence because this word order matches no bank
  pattern and falls through to the generic heuristic, which is hard-capped at
  0.59. Adding the reversed-order patterns would move most of them above the
  0.6 auto-add threshold. This is the single biggest accuracy win available.

**Deliberately deferred**
- **AGP 9.0 upgrade** (currently AGP 8.11.1 / Gradle 8.14). This is the
  remaining half of Play Console's R8 recommendation; the two `gradle.properties`
  flags (`enableR8.fullMode`, `preciseShrinking`) are already in. Held back
  while the app is in Play review — a toolchain change now risks a build
  regression on a pending submission.
- **First-login onboarding** for notification + SMS permissions.
- **Worldwide SMS strategy** — parsing is India-centric (₹, UPI, NEFT, Indian
  bank sender codes). Awaiting a product decision.

**Landmines in the repo**
- **`frontend/firestore.rules` is an orphan.** 75 lines, stale, and it grants
  `allow read, write: if isOwner(userId)` on `/users` — none of the protected
  field logic. Nothing deploys it: `frontend/firebase.json` points firestore at
  `../firestore.rules`. But anyone who edits it believing it is live will be
  editing nothing, and anyone who wires it up will silently remove every
  protection in the real file. Delete it or make it a symlink.
- **Three web properties, only one of which is this repo's app.**

  | URL | Serves | Host |
  | --- | --- | --- |
  | `advancedmoneytracker.com` | Next.js marketing site — **source is not in this repo** | — |
  | `app.advancedmoneytracker.com` | **the Flutter web build** — this is the live web app | **Vercel** |
  | `advanced-money-tracker.web.app` | the old Vite/React build from 2026-07-03 | Firebase Hosting |

  Verified by asset fingerprints (`flutter_bootstrap.js` vs `_next/` vs
  `assets/index-*.js`) and the `server: Vercel` response header.

- **`frontend/` (Vite + React) is legacy.** It is not what users reach. Do not
  spend effort on it, and do not assume a fix there affects production. Its
  `vercel.json` is a leftover; no Vercel project in the account on this machine
  corresponds to it.

- **The live web app shares the Flutter codebase**, so a Dart fix reaches web
  as well as mobile — but only after a separate web build and deploy:

  ```bash
  flutter build web --release --no-tree-shake-icons   # from flutter_app/
  # then deploy flutter_app/build/web to the Vercel project behind
  # app.advancedmoneytracker.com — a DIFFERENT Vercel account from the one
  # the CLI on this machine is logged into.
  ```

- **Never deploy hosting from the repo root.** Root `firebase.json` points
  hosting at `flutter_app/build/web` while `advanced-money-tracker.web.app`
  currently serves the React build — a root deploy would swap one app for the
  other on that domain.

**Known risk, not a bug**
- `RELEASE_DETAILS.md` holds the keystore passwords in plain text inside the
  repo. Fine while the repo is private; must be dealt with before it is ever
  made public or shared.

---

## 6. Map of the SMS feature (the newest, least-documented area)

```
flutter_app/lib/features/sms_detection/
├── services/
│   ├── sms_transaction_parser.dart    parse() → type: income|expense|otp|
│   │                                  balance_inquiry|future_notice
│   ├── sms_detection_service.dart     capture routes, dedup, _isTransactional()
│   └── sms_detection_repository.dart  Hive; keys pending_/confirmed_/ignored_/
│                                      unmatched_; restoreToPending()
├── utils/counterparty_extractor.dart  who money went to / came from
├── providers/sms_detection_providers.dart   auto-add + notification wording
├── screens/sms_detection_screen.dart  Review / Added / Removed tabs
└── widgets/detected_transaction_tile.dart
```

**Confidence thresholds** — `_autoAddThreshold = 0.6` (auto-adds),
`_reviewThreshold = 0.35` (shows in Review), heuristic fallback hard-capped at
**0.59** so it can never auto-add, display shows **100%** at ≥`_certainAt = 0.85`.

Full feature reference with every keyword list and worked examples:
`D:\ANUJ (Personal)\Obsidian Vault\02-Projects\AMT Company\App Documentation\12 - SMS Auto-Tracking.md`

---

## 7. Conventions worth knowing

- Commit a verified checkpoint after each fix. `CLAUDE.md` explains why: a
  15-file uncommitted migration is how "an AI broke something and nobody could
  tell what changed" kept happening here.
- Notification `type` strings (`sms_transaction_added`,
  `sms_transaction_detected`) are **load-bearing** —
  `notification_panel.dart` keys its SMS-specific UI off those exact strings.
  Renaming them silently breaks the Remove action.
- Analyzer warnings in `lib` (~485, mostly `withOpacity` deprecations and unused
  imports) are pre-existing debt, not a regression. Errors must stay at zero.

## 8. Keeping the Firebase bill at (near) zero

The project is on the Blaze plan to run Cloud Functions, but is meant to stay
inside the free tiers. In Oct 2026 a ~Rs 5.7 charge appeared from Secret
Manager ("Secret version replica storage"): the free tier is 6 active secret
versions per month, and old versions stay active until destroyed.

Rules to keep it free:
- **Secrets**: only 3 exist (`RESEND_API_KEY`, `REVENUECAT_SECRET`,
  `REVENUECAT_SIGNING_SECRET`). Keep one active version each. After any
  deploy that changes a secret, run
  `firebase functions:secrets:prune --project advanced-money-tracker`.
- **Container images**: each functions deploy stores an image in Artifact
  Registry (free up to 0.5 GB). Set a cleanup policy once with
  `firebase functions:artifacts:setpolicy --project advanced-money-tracker`
  (keep ~1 day of images).
- **Scaling cap**: `setGlobalOptions({ maxInstances: 5 })` at the top of
  `functions/index.js`. Never set `minInstances` above 0 (it bills while idle).
- **Budget alert**: keep a Rs 10-50 budget in Cloud Billing so any charge
  emails the owner. Alerts warn only; Google has no hard spending cap.
- **Gemini**: keep the API key on the free tier; paid keys bill per call.
- **Deploy sparingly**: every deploy creates new secret versions and images.
- **Plan**: if billing is ever closed, the project drops to Spark and ALL
  Cloud Functions stop (payments sync, invites, AI, push, plan expiry).
