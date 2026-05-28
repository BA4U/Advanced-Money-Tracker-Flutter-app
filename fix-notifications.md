# Fix Notifications UI and Test

## Goal
Fix the notification panel positioning and add test notifications.

## Tasks
- [ ] Task 1: Fix `_createOverlayEntry` in `app_scaffold.dart` to correctly use `CompositedTransformFollower` without conflicting `Positioned`. → Verify: Panel appears correctly below the bell.
- [ ] Task 2: Update `NotificationPanel` to ensure it doesn't go off-screen on very small devices. → Verify: Check layout on narrow width.
- [ ] Task 3: Add a "Create Test Notification" button in `NotificationPanel` when empty for testing purposes. → Verify: Clicking button creates a notification.
- [ ] Task 4: Verify notifications are being fetched correctly from Firestore.

## Done When
- [ ] Notification panel is correctly positioned below the bell icon.
- [ ] Panel is not clipped or pushed off-screen.
- [ ] Test notifications can be generated and viewed in the panel.
