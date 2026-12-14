# Changelog — Advanced Money Tracker

Every release, newest first. One entry per version, written when the version is
bumped and never edited afterwards.

Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the
app uses `versionName+buildNumber` (e.g. `3.3.0+17`). See
[`RELEASING.md`](RELEASING.md) for the versioning rules.

**Live on Google Play:** `3.2.7` (build 16)
**Next release:** `3.3.3+21`

---

## [3.3.3+21] - 2026-12-14

### Security
- **Server-side Gemini AI proxy**: Moved all Gemini AI calls (AI Coach streaming, daily AI insight, transaction parsing, and receipt scanning) to authenticated Firebase Cloud Functions (`aiGenerate` and `aiGenerateStream`) backed by Secret Manager (`GEMINI_API_KEY`). Removed client-side reads of `system_config/ai_keys` and blocked client access in Firestore rules.
- **Release signing hygiene**: Untracked `upload-keystore.jks` and `key.properties` from git.

### Fixed
- **AI transaction parser & daily insight**: Switched from retired `gemini-1.5-flash` (404) to `gemini-2.5-flash-lite` so AI parsing and daily insights work reliably again; AI Coach remains on `gemini-2.5-flash`.

---

## [Next] 3.3.0+17 — in progress

A minor bump, not a patch, because `main` already carries unreleased features on
top of the live 3.2.7. The reliability fixes at the bottom of this entry are
**not on `main` yet** — they sit on `chore/functions-node24` and must be merged
before this release is cut.

### Added
- **Fresh start & balance reset** in Settings and the AI Coach.
- **Smart auto-categorization** of transactions.
- Goal placeholder and 30-day default; loan empty-state copy.

### Changed
- Settings hidden from the mobile drawer and topbar, since it already exists in
  the mobile bottom nav.
- Reports calendar sizing, tighter rupee spacing, 75% expense-distribution ring.

### Fixed
- **Sign-out could hang forever.** Every peripheral step (FCM token removal,
  RevenueCat logout, Google Sign-In logout) is now isolated in its own
  try/catch with a 3-second timeout, so a stalled network call can no longer
  prevent `FirebaseAuth.signOut()` from running. Firebase Auth's own sign-out is
  rethrown on failure instead of being silently swallowed.
- **FCM token cleanup could block sign-out offline.** The Firestore
  `arrayRemove` write only completes once the server acknowledges it, so it now
  has a 4-second timeout.
- **Null-safety crashes in Settings.** Currency, language and monthly-cycle-start
  dropdowns used `v!`; they now return early on `null` instead of throwing.
- **SMS workspace picker** no longer adds a `null` workspace id.

### Changed (infrastructure)
- **Cloud Functions cost guard.** `setGlobalOptions({ maxInstances: 5 })` caps
  scaling so a traffic spike or abuse cannot run up the bill. Idle cost stays
  zero because `minInstances` remains 0.

### Docs
- `HANDOFF.md` updated with the Firebase Spark/Blaze compatibility breakdown and
  the "keep the bill at zero" rules (secret pruning, Artifact Registry cleanup
  policy, budget alerts).
- Added `FIREBASE-PLAN-COMPATIBILITY-LOG.md`.
- Added `CHANGELOG.md` (this file) and `RELEASING.md`.

---

## 3.2.7+16 — 2026-09-17

### Fixed
- Reports calendar day cell no longer overflows its fixed-height box.
- Cloud Functions moved to **Node 24** with `firebase-admin` 14 and
  `firebase-functions` 7 (the legacy `admin.*` dot-namespace is gone).

### Added
- `HANDOFF.md` — the single source of truth for what is live, what is next, and
  what is deliberately unfinished.

---

## 3.2.6+15 — 2026-09-13

### Added
- SMS auto-detection for transactions.
- Notification detail diff view.
- Battery optimisation exemption prompt.

### Changed
- Cloud Functions cleanup.

---

## 3.1.9+11 — 2026-07-19

### Added
- Biometric app lock.
- Live workspace avatars.

---

## 3.1.8+10 — 2026-07-16

### Changed
- Release build size cut from **155 MB to 81 MB**.
- `versionCode` bumped to 10.

---

## 3.1.8+9 — 2026-07-12

### Changed
- `versionCode` bumped to 9 — build 8 had already been uploaded to Play Console
  and could not be reused.

---

## 3.1.8+8 — 2026-07-12

### Fixed
- RevenueCat migration bugs; release build working again.
- Auth redirect loop.
- Workspace invitation responsiveness.

---

## 3.1.6+7 — 2026-07-06

### Fixed
- Restored adaptive icon safe-zone padding and navy background.

---

## 3.1.6+6 — 2026-07-06

### Added
- Welcome screen.
- Dynamic version display.

### Changed
- Regenerated adaptive icon; splash timing tuned.

---

## 3.1.4+5 — 2026-07-05

### Fixed
- Cropped adaptive app icon repaired; drawer now shows the square logo.

### Security
- Closed free-tier / premium bypass and AI quota tampering holes.

---

## 3.1.4+4 — 2026-07-05

### Security
- Stopped bundling `.env` into the app (it contained Stripe and EmailJS
  secrets).
- Fully removed EmailJS and dotenv; Stripe already removed.

---

## 3.0.3+3 — 2026-07-04

### Fixed
- Workspace and invite fixes.
- Dashboard fix; corrected Firestore rules.

---

## 3.0.2+2 — 2026-07-03

### Fixed
- Comprehensive crash audit.
- Offline sync system and resilience improvements.

---

## 3.0.1+1 — 2026-07-01

### Added
- AI Coach streaming with response caching.
- Shimmer skeleton loaders.
- Dashboard Hive caching.

### Fixed
- SmartInput voice duplicate bug.
- Initialisation order.
- Web login logo.

### Changed
- Splash screen performance.

---

## 3.0.0+1 — 2026-06-21 → 2026-07-01

Major release.

### Added
- Firebase Storage for profile photos.
- Query pagination.
- Instant native splash screen.
- Crashlytics integration.
- ProGuard rules.
- Logo in loading widgets and on the web splash.

### Removed
- Adapty.
- `flutter_native_splash` (double-splash bug).
- Redundant Flutter splash delay.

### Changed
- `print` replaced with `debugPrint` throughout.
- Branding and splash logo sizing.

### Fixed
- Profile save errors; removed the name-change lock.
- Added the `system_config` Firestore read rule.

---

## 2.6.6+1 — 2026-06-06

Play Store hardening preparation.

---

## 2.6.0 — 2026-06-02

### Added
- AI voice coach.
- Advanced Reports overhaul: stacked bar charts, multi-format export, deep-dive
  interaction.

### Fixed
- Workspace isolation.
- Web optimisation, colour wheel, complete category ecosystem sync.

---

## 2.5.27 — 2026-05-28

### Added
- Encrypted local storage.
- Offline-first sync.
- CSV export.
- AI document and bank-statement scanner.

### Changed
- Build size optimisation.
- Web UI optimisation and Vercel deployment fix.

---

## 2.5.26 — 2026-05-26

### Added
- Workspace (Team Hub) v2.
- Premium UI.
- Email notifications.

---

## 1.0.0+1 — 2026-05-24

### Added
- Initial release: PWA and native mobile app with premium UI.
- Workspace RBAC with role editing and real-time sync.
- Firebase Crashlytics and Analytics with global error handling.
- Real-time dashboard sync and performance monitoring.
- Dynamic custom category selection.
