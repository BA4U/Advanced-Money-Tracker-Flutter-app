# SMS Expense Detection — Change Manifest

This document lists every change made to existing project files for the SMS
Expense Detection feature. Revert these changes to remove the feature.

---

## New Files Added

### `flutter_app/lib/features/sms_detection/`

| File | Lines | Purpose |
|------|-------|---------|
| `models/detected_sms_transaction.dart` | 97 | Hive-compatible JSON model for detected transactions |
| `models/sms_data.dart` | 26 | DTO for native→Flutter bridge |
| `services/sms_transaction_parser.dart` | 410 | 40+ regex patterns for Indian/US/UK/EU banks |
| `services/sms_detection_repository.dart` | 165 | Hive-backed persistence layer |
| `services/sms_detection_service.dart` | 210 | Main orchestrator: init, permission, read, listen |
| `providers/sms_detection_providers.dart` | 56 | Riverpod providers (pending count, list, etc.) |
| `screens/sms_detection_screen.dart` | 290 | Full detection history screen (Pending/Confirmed/Ignored) |
| `widgets/detected_transaction_tile.dart` | 225 | List tile with confidence badge + actions |
| `widgets/confirm_transaction_sheet.dart` | 255 | Bottom sheet to review & confirm detected txns |

### `flutter_app/android/app/src/main/kotlin/.../sms/`

| File | Lines | Purpose |
|------|-------|---------|
| `SmsBroadcastReceiver.kt` | 83 | BroadcastReceiver for incoming SMS |
| `SmsReader.kt` | 62 | Inbox scanner via ContentProvider |
| `SmsPlugin.kt` | 150 | MethodChannel handler |
| `SmsNotificationListener.kt` | 88 | NotificationListenerService for banking app push |

---

## Existing Files Modified

### 1. `flutter_app/android/app/src/main/AndroidManifest.xml`

**Changes:**
- Added `<uses-permission android:name="android.permission.READ_SMS"/>` (line 14)
- Added `<uses-permission android:name="android.permission.RECEIVE_SMS"/>` (line 15)
- Added `<receiver android:name=".sms.SmsBroadcastReceiver" ...>` block (lines 54–61)
- Added `<service android:name=".sms.SmsNotificationListener" ...>` (lines 63–66)

**Revert:** Remove lines 14–15 and lines 53–66.

### 2. `flutter_app/android/.../MainActivity.kt`

**Changes:**
- Added `import com.advancedmoneytracker.advanced_money_tracker.sms.SmsPlugin`
- Added `private var smsPlugin: SmsPlugin? = null`
- Added `override fun configureFlutterEngine()` to set up MethodChannel
- Added `override fun onRequestPermissionsResult()` to handle SMS permission result

**Revert:** Remove the `smsPlugin` field and both override methods.

### 3. `flutter_app/lib/main.dart`

**Changes:**
- Added `import 'features/sms_detection/services/sms_detection_repository.dart';` (line 16)
- Added `await SmsDetectionRepository.ensureBox();` after `OfflineSyncService.ensureBox()` (line 39)

**Revert:** Remove the import and the `ensureBox()` call.

### 4. `flutter_app/lib/core/platform/mobile_initializer.dart`

**Changes:**
- Added imports for `sms_detection_service` and `sms_detection_providers` (lines 9–10)
- In `initMain()`: initializes `SmsDetectionService` with `SmsTransactionParser` + `SmsDetectionRepository` (lines 14–18)
- In `initAppState()`: initializes SMS service via `ref.read(smsDetectionServiceProvider).initialize()` (lines 63–64)

**Revert:** Remove the two imports, the `initMain()` body content (lines 14–18), and the two `initAppState()` lines (lines 63–64).

### 5. `flutter_app/lib/core/services/local_notification_service.dart`

**Changes:**
- Filled in previously-empty `onDidReceiveNotificationResponse` to parse `sms_detected:` payload (lines 86–96)
- Added new `showSmsDetectionNotification()` method with `sms_detection` channel (lines 99–129)

**Revert:** Remove lines 86–96 and lines 99–129. Restore the empty callback.

### 6. `flutter_app/lib/core/services/background_task_service.dart`

**Changes:**
- Removed `Workmanager().cancelAll()` call (was line 24)
- Added `smsInboxScan` task handler in `callbackDispatcher()` (lines 7–9)
- Added periodic task registration for `smsInboxScan` (lines 25–36)

**Revert:** Remove lines 7–9, remove lines 25–36, add back `await Workmanager().cancelAll()`.

### 7. `flutter_app/lib/core/router/app_router.dart`

**Changes:**
- Added import for `SmsDetectionScreen` (line 14)
- Added `GoRoute(path: '/sms-detections', builder: ...)` inside ShellRoute (lines 152–155)

**Revert:** Remove the import and the route entry.

### 8. `flutter_app/lib/features/transactions/models/transaction.dart`

**Changes:**
- Added `final bool detectedFromSms;` field (line 16)
- Added `this.detectedFromSms = false,` to constructor (line 32)
- Added `detectedFromSms: map['detectedFromSms'] as bool? ?? false,` to `fromMap()` (line 50)
- Added `'detectedFromSms': detectedFromSms,` to `toMap()` (line 65)

**Revert:** Remove the field, constructor default, fromMap line, and toMap line.

### 9. `flutter_app/lib/core/services/capability_service.dart`

**Changes:**
- Added `smsDetection` to the `Feature` enum (line 11)
- Added `case Feature.smsDetection: return tier == 'premium' \|\| tier == 'pro';` to `canAccess()` (lines 29–30)

**Revert:** Remove the enum value and the switch case.

### 10. `flutter_app/lib/features/settings/screens/settings_screen.dart`

**Changes:**
- Added imports for sms_detection providers and service (lines 36–38)
- Added `const _SmsDetectionSetting()` widget after `_AppLockSetting` (line 1609)
- Added `_SmsDetectionSetting` + `_SmsDetectionSettingState` consumer widgets (lines 1799–1882)

**Revert:** Remove the three imports, remove `const _SmsDetectionSetting()` line, remove the two widget classes.

### 11. `flutter_app/lib/core/widgets/app_scaffold.dart`

**Changes:**
- Added import for `sms_detection_providers.dart` (line 22)
- Added `const _SmsDetectionBadge()` widget in `_TopBar` row (lines 438–439)
- Added `_SmsDetectionBadge` consumer widget class (lines 742–792)

**Revert:** Remove the import, the badge widget from the row, and the widget class.

---

## How to Completely Remove This Feature

1. **Delete these directories:**
   - `flutter_app/lib/features/sms_detection/` (all Dart code)
   - `flutter_app/android/.../sms/` (all native Android code)
   - `sms_detection/` (this manifest)

2. **Revert each of the 11 existing-file changes listed above**

3. Run `flutter clean && flutter pub get`

4. Run `flutter analyze` to confirm no errors remain
