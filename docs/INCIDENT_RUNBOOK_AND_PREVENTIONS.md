# Advanced Money Tracker — Incident Runbook & Architectural Guardrails

> **Purpose:** This document records all past critical issues, root causes, permanent fixes, potential failure modes, diagnostic runbooks, and architectural guardrails to prevent regressions in future updates.

---

## 1. Incident History & Permanent Solutions

### Incident 1: Account Deletion Infinite Spinner / Failure
- **Symptom:** Tapping "Delete Account" and typing the confirmation name caused an infinite progress spinner; the account remained active in Firestore and Firebase Auth.
- **Root Cause:**
  1. Client-side code attempted to delete Firestore collections (`transactions`, `categories`, `workspaces`, etc.) and the Firebase Auth account directly from the client.
  2. Because Firebase Authentication requires a *recent login credential* for `user.delete()`, calling it on an established session resulted in `requires-recent-login`.
  3. Firestore security rules prevented the client from deleting shared workspaces or subcollections if the Auth user was deleted first, creating an unresolvable catch-22.
- **Permanent Solution:**
  - Delegated account deletion entirely to a secure server-side Cloud Function (`deleteUserAccount` in `functions/src/index.ts`).
  - The function runs with Firebase Admin SDK privileges, securely wiping:
    - User's personal workspace and all associated documents (`transactions`, `categoryTypes`, `budgets`, `goals`, `scheduled_transactions`, `loans`).
    - The `users/{userId}` document.
    - The Firebase Authentication record via `admin.auth().deleteUser(uid)`.
  - Client handles `functions.httpsCallable('deleteUserAccount')` with clear UI feedback and auto-signs out locally.

---

### Incident 2: Missing Categories & Fallback to "General"
- **Symptom:** In Settings -> Categories, no categories were listed. When adding transactions, the category list was empty, and auto-categorization defaulted to "General".
- **Root Cause:**
  1. In `category_provider.dart`, the stream provider checked `if (userSyncProvider.valueOrNull != true) return const Stream.empty();`. If profile sync was delayed, pending, or encountered a transient network issue, the stream yielded empty permanently.
  2. In `firestore_service.dart`, `ensurePersonalWorkspace` had `if (!e.toString().contains('permission-denied')) rethrow;`. For a newly created account or post-delete account, reading a non-existent workspace caused an exception that aborted before `initializeDefaultCategories` was called.
  3. Category writes lacked the `'userId': userId` field, causing updates/deletions to fail Firestore security rule checks `isOwner(resource.data.userId)`.
- **Permanent Solution:**
  - Removed the blocking `userSyncProvider` gate in `category_provider.dart`.
  - Added `CategoryType.defaults(workspaceId)` containing all 22 standard categories across Income, Expense, Goals, Bills, and Loans.
  - Added self-healing: if a workspace has 0 categories in Firestore, `category_provider` immediately returns the full in-memory defaults and dispatches `initializeDefaultCategories` in the background.
  - Added `'userId': userId` to all category documents.
  - Added automatic category deduplication by `${transactionType}_${name}`.

---

### Incident 3: "Fresh Start" & "Reset Balance" Circular Progress Bar Hang
- **Symptom:** In Settings -> Workspace/Preferences, clicking "Fresh Start" or "Reset Balance" displayed a continuous loading indicator without completing.
- **Root Cause:**
  1. The reset method executed Firestore batch operations on collections with more than 500 documents without chunking, exceeding Firestore batch limits.
  2. Batch writes to documents missing `userId` or violating updated Firestore rules were silently blocked or threw unhandled permission errors.
- **Permanent Solution:**
  - Chunked all batch operations into 400-doc safe batches.
  - Added timeouts and comprehensive try-catch handlers with user-facing error snackbars instead of leaving `isProcessing` flag stuck on `true`.

---

### Incident 4: App Tour / Walkthrough Reappearing on Every Launch
- **Symptom:** Every time the user opened the app, the walkthrough tour re-triggered even after completion.
- **Root Cause:**
  - Walkthrough completion flag relied exclusively on an asynchronous remote Firestore user preference that had not yet loaded when the initial route rendered.
- **Permanent Solution:**
  - Stored `has_seen_walkthrough` locally in persistent `SharedPreferences` so it is checked synchronously at boot time, preventing the tour from showing again.

---

### Incident 5: Subscription "Pro Max" Plan Card Cropped
- **Symptom:** On the Subscription screen, the Pro Max plan card was cut off at the bottom on smaller/standard mobile displays.
- **Permanent Solution:**
  - Shortened description to exactly two lines, adjusted top padding, and made the plan container responsive to avoid viewport overflow.

---

### Incident 6: Crashlytics Issue `6ff79db1a2bb9354da6456029d675d86` (`FirebaseFirestoreHostApi.documentReferenceGet` / `cloud_firestore/unavailable`)
- **Symptom:** Fatal `FlutterError` in Crashlytics: `package:cloud_firestore_platform_interface/src/pigeon/messages.pigeon.dart - FirebaseFirestoreHostApi.documentReferenceGet`. Subtitle: `[cloud_firestore/unavailable] The service is currently unavailable.`
- **Affected Top Frames:**
  - `_AiInsightCardState._load` (`ai_insight_card.dart:39`)
  - `_ProfileTab._handleDeleteAccount` (`settings_screen.dart:1092`)
  - `_AICoachScreenState._loadUserPreferences` & `_generateDynamicSuggestions` (`ai_coach_screen.dart:94`)
- **Root Cause:**
  - In `initState()` or unawaited post-frame callbacks, components invoked direct `docRef.get()` calls to Firestore. When offline, on network latency, or during cold-start authentication, native Android Firestore threw `FirebaseFirestoreException: UNAVAILABLE` across the Pigeon bridge.
  - Because these unawaited futures lacked `try/catch` and offline cache fallbacks, the unhandled asynchronous exception bubbled up to `FlutterError.onError`, causing fatal crash reports.
- **Permanent Solution:**
  1. Wrapped `_load()` in `AiInsightCard` in a `try...catch` block with fallback to `GetOptions(source: Source.cache)` when `e.code == 'unavailable'`, preserving user preferences without crashing.
  2. Wrapped `_loadUserPreferences()` and `_generateDynamicSuggestions()` in `AICoachScreen` with `try...catch` and cache fallback.
  3. Wrapped `_handleDeleteAccount` in `SettingsScreen` with a timeout and graceful fallback to `user.displayName`.
  4. Updated `main.dart` error interceptors to classify transient Firestore Pigeon exceptions (`cloud_firestore`, `messages.pigeon`) as non-fatal instead of terminating fatal crashes.
  5. Replaced fragile `batch.update(...)` calls across `FirestoreService` with `batch.set(..., SetOptions(merge: true))` so missing documents never trigger fatal `NOT_FOUND` exceptions.

---

## 2. Potential Future Failure Modes & How to Fix

| Potential Failure Mode | Root Cause | Diagnostics | Fix / Resolution |
|---|---|---|---|
| **Categories Missing or Empty** | Network latency, workspace ID mismatch, or unseeded Firestore doc | Check logcat: `Category Initialization Error`. Inspect `users/{uid}` in Firestore. | Provider automatically falls back to `CategoryType.defaults()`. Call `FirestoreService.initializeDefaultCategories(workspaceId)` or tap "Initialize Defaults" in Settings. |
| **Delete Account Fails** | Cloud Function deployment missing or unauthenticated call | Check Cloud Functions logs in Google Cloud Console / Firebase Console under `deleteUserAccount`. | Run `firebase deploy --only functions:deleteUserAccount`. Ensure user token is valid before callable invocation. |
| **Firestore `permission-denied` on Writes** | Missing required fields in document (`userId`, `workspaceId`, `createdAt`) | Check `firestore.rules` for collection schemas. | Ensure all writes via `FirestoreService` include `userId: user.uid` and required metadata fields. |
| **Infinite Spinner on Action Buttons** | Unhandled exception inside `try` block without `finally { setState(() => _loading = false); }` | Check Flutter inspector / devtools stack trace. | Always wrap async operations in `try-finally` and ensure `mounted` check before updating state. |
| **Walkthrough Overlay Blocks Clicks** | `showWalkthroughProvider` remains `true` | Check `SharedPreferences` key `has_seen_walkthrough`. | Tap outside or press Back button (handled by `PopScope`), or clear key via Settings -> Replay Tour. |

---

## 3. Mandatory Development Guardrails (Never Violate)

1. **Never write `firestore.rules` directly without auditing:**
   - Security rules require strict validation of `userId` and ownership. Always verify with `firebase-security-rules-auditor` or delegate to `firestore-rules-author`.
2. **Never leave state flags un-reset:**
   - Any `setState(() => _isLoading = true)` MUST have a corresponding `finally { if (mounted) setState(() => _isLoading = false); }`.
3. **Always provide in-memory fallbacks for core data:**
   - Essential lookup data (like Categories) must never have an empty state; use static defaults so UI renders gracefully even offline or on brand-new accounts.
4. **Always test on real Android devices before publishing:**
   - Test full user journey: Fresh Install → Sign-in → Add Transaction → View Reports → Edit Categories → Delete Account.
5. **Always bump version code and name in `pubspec.yaml` before release:**
   - Example: `version: 3.3.1+18`. Google Play Console rejects duplicate version codes.
