# Fix Notifications UI and Test

## Goal
Fix the notification panel positioning and add test notifications.

## Tasks
- [x] Task 1: Fix `_createOverlayEntry` in `app_scaffold.dart` to correctly use `Positioned` with `right: 16`. → Verify: Panel appears correctly at the top right.
- [x] Task 2: Update `NotificationPanel` to ensure it doesn't go off-screen on very small devices by using a flexible width. → Verify: Check layout on narrow width.
- [x] Task 3: Add a "Create Test Notification" button in `NotificationPanel` when empty for testing purposes. → Verify: Clicking button creates a notification.
- [x] Task 4: Verify notifications are being fetched correctly from Firestore.

## Done When
- [x] Notification panel is correctly positioned below the top bar on the right.
- [x] Panel is not clipped or pushed off-screen.
- [x] Test notifications can be generated and viewed in the panel.
