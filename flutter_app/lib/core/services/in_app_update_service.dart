import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';

/// Professional Google Play In-App Update Manager.
/// Provides seamless in-app background updating:
/// 1. Runs non-blocking on app launch.
/// 2. Requests Flexible background update if available (user continues using the app).
/// 3. Automatically completes installation once download completes.
/// 4. 100% silent fallback on non-Play Store, debug, or sideloaded installs.
class InAppUpdateService {
  static final InAppUpdateService instance = InAppUpdateService._();
  InAppUpdateService._();

  bool _isChecking = false;

  /// Checks Google Play for any available update and initiates flexible update.
  Future<void> checkForUpdates() async {
    // Only available on Android and never in web
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android || _isChecking) {
      return;
    }

    _isChecking = true;

    try {
      final AppUpdateInfo updateInfo = await InAppUpdate.checkForUpdate();

      if (updateInfo.updateAvailability == UpdateAvailability.updateAvailable) {
        if (updateInfo.flexibleUpdateAllowed) {
          debugPrint('[InAppUpdate] Starting flexible background update...');
          await InAppUpdate.startFlexibleUpdate();
          debugPrint('[InAppUpdate] Download complete. Completing flexible update...');
          await InAppUpdate.completeFlexibleUpdate();
        } else if (updateInfo.immediateUpdateAllowed) {
          debugPrint('[InAppUpdate] Immediate update required. Presenting full-screen prompt...');
          await InAppUpdate.performImmediateUpdate();
        }
      } else {
        debugPrint('[InAppUpdate] App is up to date.');
      }
    } catch (e) {
      // Expected on debug/sideloaded builds or devices without Play Store
      debugPrint('[InAppUpdate] Check error (silent fallback): $e');
    } finally {
      _isChecking = false;
    }
  }
}
