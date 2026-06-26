import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:adapty_flutter/adapty_flutter.dart';
import '../../features/workspace_v2/services/fcm_service.dart';
import '../services/background_task_service.dart';
import '../services/local_notification_service.dart';
import '../services/firestore_service.dart';
import '../services/auth_service.dart';
import 'platform_initializer.dart';

class MobileInitializer implements PlatformInitializer {
  @override
  Future<void> initMain() async {
    // We will initialize services in initAppState where we have access to 'ref'
    // or use a global singleton pattern for notifications.
  }

  @override
  void initAppState(WidgetRef ref) {
    _initializeAdapty();
    ref.read(fcmServiceProvider).initialize();
    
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
    
    // Initialize Background Tasks - This will now explicitly CANCEL any old tasks causing debug notifications.
    BackgroundTaskService.initialize();
  }

  Future<void> _initializeAdapty() async {
    try {
      final apiKey = dotenv.env['ADAPTY_API_KEY'];
      if (apiKey != null) {
        await Adapty().activate(
          configuration: AdaptyConfiguration(apiKey: apiKey),
        );
      }
    } catch (e) {
      debugPrint('Adapty init failed: $e');
    }
  }
}

PlatformInitializer getPlatformInitializer() => MobileInitializer();
