import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/workspace_v2/services/fcm_service.dart';
import '../services/local_notification_service.dart';
import '../services/firestore_service.dart';
import '../services/auth_service.dart';
import '../services/offline_sync_service.dart';
import '../services/quick_actions_service.dart';
import '../services/in_app_update_service.dart';
import '../../features/sms_detection/providers/sms_detection_providers.dart';
import 'platform_initializer.dart';

class MobileInitializer implements PlatformInitializer {
  @override
  Future<void> initMain() async {
    // Initialize native App Icon Quick Actions (Home Screen long-press shortcuts)
    await QuickActionsService.instance.initialize();
  }

  @override
  void initAppState(WidgetRef ref) {
    // Check for flexible background in-app updates from Google Play (non-blocking)
    unawaited(InAppUpdateService.instance.checkForUpdates());

    ref.read(fcmServiceProvider).initialize();
    
    // Initialize Offline Sync Service
    ref.read(offlineSyncServiceProvider).init();
    
    // Initialize Local Notifications using the Provider instance
    final localNotif = ref.read(localNotificationServiceProvider);
    localNotif.initialize().then((_) async {
      final firestore = ref.read(firestoreServiceProvider);
      final user = ref.read(currentUserProvider);

      if (user != null) {
        // Start pending_push listener — Firebase Functions write here to deliver
        // targeted push notifications without an app update.
        localNotif.startPendingPushListener(user.uid);

        // Check master engagement switch (notification_rules/engagement_master)
        // This is now inside user != null to satisfy security rules (isSignedIn())
        try {
          final masterConfig = await firestore.getDoc('notification_rules', 'engagement_master');
          final isActive = masterConfig?['isActive'] ?? true;

          if (isActive) {
            // Fetch scheduled notification configs from notification_rules
            final motivationConfig = await firestore.getDoc('notification_rules', 'daily_motivation');

            localNotif.scheduleSmartEngagement(
              user.displayName ?? 'there',
              dailyActive: motivationConfig?['isActive'] ?? true,
              dailyMessage: motivationConfig?['body'],
            );
          } else {
            debugPrint('[Notifications] Master switch OFF — cancelling scheduled notifications.');
            localNotif.cancelNotification(2001); // Daily motivation
            localNotif.cancelNotification(2002); // We miss you
          }
        } catch (e) {
          debugPrint('[Notifications] Failed to fetch rules: $e');
        }
      }
    });
    
    // Initialize SMS Detection Service (fire-and-forget after other services).
    // `smsDetectionEnabledProvider` now derives its value from the persisted
    // setting directly, so the only thing left to do here is re-arm the
    // native listener on cold start if it was previously turned on —
    // otherwise the toggle looked "on" in the UI but nothing was actually
    // listening until the user re-flipped it.
    final smsService = ref.read(smsDetectionServiceProvider);
    final smsRepo = ref.read(smsDetectionRepositoryProvider);
    final smsParser = ref.read(smsTransactionParserProvider);
    smsService.initialize().then((_) async {
      // Restores any patterns the user previously taught the parser (see
      // teachSmsPatternProvider) — the parser instance itself only holds
      // them in memory, so this has to run on every cold start.
      smsParser.loadUserPatterns(await smsRepo.getUserPatterns());

      if (ref.read(smsDetectionEnabledProvider)) {
        await smsService.enableDetection(true);
        // Replays any SMS the native side stashed while the app was fully
        // closed (see SmsBroadcastReceiver/SmsCatchUpWorker dead-letter
        // queue) — must run after enableDetection so _onSmsReceived doesn't
        // discard them as "detection disabled".
        await smsService.drainPendingBackgroundSms();
      }
    });
  }
}

PlatformInitializer getPlatformInitializer() => MobileInitializer();
