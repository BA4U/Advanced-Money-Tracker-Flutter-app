# Firebase Plan Compatibility & Architecture Log

> **Last Updated:** 2026-10-07  
> **App Version:** Advanced Money Tracker (Flutter)  
> **Scope:** Spark (Free) Plan vs Blaze (Pay-As-You-Go) Plan Features & Resilience Architecture

---

## 1. Overview & Root Cause Summary

When the Firebase project recently dropped from the **Blaze plan** to the **Spark (Free) plan**:
* **Firebase Cloud Functions were completely disabled:** Firebase requires the Blaze plan to deploy and execute Cloud Functions (v1 & v2). On the Spark plan, Firebase rejects all function callables and database triggers.
* **Outbound network calls from Google Cloud were blocked:** Cloud Functions and GCP services could not connect to third-party APIs (such as Resend for emails, RevenueCat for subscription verification, and Google GenAI / Gemini).
* **Protected fields in `firestore.rules` prevented client-side overrides:** Sensitive user fields (`tier`, `aiUsageCount`, `aiDailyLimit`, `planExpiresAt`, `paymentStatus`) are locked in security rules so only Cloud Functions (running Admin SDK) can modify them.

---

## 2. Feature Compatibility Matrix

| Feature / Action | Works on Spark (Free) Plan? | Requires Cloud Functions? | Notes |
| :--- | :---: | :---: | :--- |
| **Log Out** | ✅ **100% Guaranteed** | No | Pre-signout cleanups isolated with strict timeouts; `_auth.signOut()` always runs. |
| **Add / Edit / Delete Transactions** | ✅ **100% Guaranteed** | No | Direct Firestore batch writes to `transactions` & `workspaces`. |
| **Category Management** | ✅ **100% Guaranteed** | No | Stored and managed in `categoryTypes` collection in Firestore. |
| **Monthly Budgets & Alerts** | ✅ **100% Guaranteed** | No | Client-side calculations and local budget notifications. |
| **Goals & Loans Tracking** | ✅ **100% Guaranteed** | No | Direct Firestore writes to `goals` & `loans` collections. |
| **Recurring Bills & Scheduled Payments** | ✅ **100% Guaranteed** | No | Managed via local database and `recurring_transactions` collection. |
| **Reports, Summary Charts & PDF Export** | ✅ **100% Guaranteed** | No | Computed locally on device in Flutter. |
| **User Sign-Up & Sign-In** | ✅ **100% Guaranteed** | No | Uses standard Firebase Authentication (Email/Password & Google Sign-In). |
| **AI Coach & Smart AI Input** | ✅ **Supported via Fallback** | Optional | Server quota check bypasses gracefully on error; client uses `system_config/ai_keys` fallback. |
| **Workspace Email Invites (Resend API)** | ⚡ *Requires Blaze Plan* | Yes | Triggered by `onInviteCreated` Cloud Function to send email via Resend API. |
| **Server-Verified Purchase Sync** | ⚡ *Requires Blaze Plan* | Yes | `syncRevenueCatEntitlement` verifies RevenueCat receipts server-side before granting tier. |
| **Activity Log Push Notifications** | ⚡ *Requires Blaze Plan* | Yes | `onActivityLogCreated` fans out push notifications via FCM. |

---

## 3. Recent Code Fixes & Resilience Improvements

### A. Bulletproof Sign-Out (`auth_service.dart`)
* **Problem:** On network failure or Spark plan blocking, `_removeFcmToken()` or `Purchases.logOut()` threw uncaught exceptions before `_auth.signOut()` was called, leaving the user permanently signed in.
* **Fix:** Wrapped FCM token removal, RevenueCat logout, and Google Sign-In logout in isolated `try-catch` blocks with 3-second timeouts. `_auth.signOut()` now executes reliably under all conditions.

### B. UI Loading Dialog Safety (`settings_screen.dart`)
* **Problem:** Logout displayed a non-dismissible loading dialog (`CircularProgressIndicator`). On error, the SnackBar showed but the loading dialog remained stuck on screen.
* **Fix:** Added `finally { if (context.mounted) Navigator.pop(context); }` to ensure the dialog is always popped.

### C. Firestore Security Rules & Signup Protection (`firestore.rules`)
* **Problem:** `syncUserProfile` failed on legacy user updates when attempting to patch missing protected fields.
* **Fix:** Rules were updated to allow backfilling missing fields on signup/migration without triggering `touchedExistingProtectedFields()` rejections.

---

## 4. Guidelines for Future Developers / Agents

1. **Keep Basic Features Cloud-Function-Independent:**
   Never block core money-tracking features (adding expenses, viewing reports, editing categories, logging out) on a Cloud Function call.
2. **Always Isolate Network Cleanups:**
   When performing pre-auth cleanups or network calls during user actions, always use `.timeout(...)` and `try-catch` so failures do not freeze the UI or block navigation.
3. **Graceful Degraded States:**
   If a Cloud Function call fails, provide a clear, friendly user message (*"Cloud feature temporarily unavailable"*) rather than a raw stack trace or infinite loading spinner.
