# Offline Readiness and User Feedback Plan

The goal is to ensure the app remains functional and provides clear feedback to the user when they are offline. Since Firestore persistence is already enabled, the app will save data locally and sync it automatically when the internet returns. We need to add UI indicators to let users know their status.

## Proposed Changes

### [Core Services]

#### [firestore_service.dart](file:///E:/Advanced Money Tracker app - Android and IOS/flutter_app/lib/core/services/firestore_service.dart)
- Add a stream for online/offline status using Firestore's `snapshotsInSync`.
- Add a helper to check if a specific write is currently pending (optional, but useful for feedback).

#### [NEW] [connectivity_service.dart](file:///E:/Advanced Money Tracker app - Android and IOS/flutter_app/lib/core/services/connectivity_service.dart)
- A simple provider that monitors Firestore's connection state (`.snapshotsInSync` or `metadata.isFromCache`).

---

### [UI Components]

#### [app_scaffold.dart](file:///E:/Advanced Money Tracker app - Android and IOS/flutter_app/lib/core/widgets/app_scaffold.dart)
- Add a subtle "Offline Mode" banner or icon in the header/sidebar when the connection is lost.

#### [transaction_modal.dart](file:///E:/Advanced Money Tracker app - Android and IOS/flutter_app/lib/features/transactions/widgets/transaction_modal.dart)
- Update the "Save" logic to show a "Saved locally. Will sync when online." message if the write is happening while offline.

#### [goal_modal.dart](file:///E:/Advanced Money Tracker app - Android and IOS/flutter_app/lib/features/goals/widgets/goal_modal.dart)
- Similar feedback to Transaction Modal.

#### [loan_modal.dart](file:///E:/Advanced Money Tracker app - Android and IOS/flutter_app/lib/features/loans/widgets/loan_modal.dart)
- Similar feedback to Transaction Modal.

#### [recurring_modal.dart](file:///E:/Advanced Money Tracker app - Android and IOS/flutter_app/lib/features/scheduled/widgets/recurring_modal.dart)
- Similar feedback to Transaction Modal.

## Verification Plan

### Manual Verification
- **Test 1**: Open the app with internet, then turn off Wi-Fi/Data.
    - **Expected**: "Offline Mode" indicator appears.
- **Test 2**: Add a transaction while offline.
    - **Expected**: Modal closes, success message says "Saved locally", and the transaction appears in the list (loaded from cache).
- **Test 3**: Turn internet back on.
    - **Expected**: "Offline Mode" indicator disappears, and the transaction is automatically pushed to Firestore.
- **Test 4**: Attempt to log in while offline.
    - **Expected**: Auth normally requires internet, so a clear "Internet required for login" error should be shown.
