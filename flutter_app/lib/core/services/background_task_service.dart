import 'package:workmanager/workmanager.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'local_notification_service.dart';

const backgroundTaskName = "dailyNotificationTask";

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await Firebase.initializeApp();
      final db = FirebaseFirestore.instance;
      
      // 1. LIVE GUARD: Check Admin Control first
      final configSnap = await db.collection('notification_configs').doc('engagement_config').get();
      final config = configSnap.data();
      
      if (config == null || config['isActive'] != true) {
        debugPrint('[BackgroundTask] Engagement is DISABLED in Firestore. Skipping.');
        return Future.value(true);
      }

      final notificationService = LocalNotificationService();
      await notificationService.initialize();

      switch (task) {
        case backgroundTaskName:
          // 2. CHECK USER DATA: Only send if they haven't synced in 48 hours
          // This ensures the message is truly "Smart" and doesn't annoy active users.
          final user = FirebaseAuth.instance.currentUser;
          if (user != null) {
            final userDoc = await db.collection('users').doc(user.uid).get();
            final lastSync = userDoc.data()?['lastSyncAt'] ?? 0;
            final now = DateTime.now().millisecondsSinceEpoch;
            
            // 48 hours = 172,800,000 milliseconds
            if (now - lastSync > 172800000) {
              await notificationService.showNotification(
                id: 1001,
                title: 'We Miss You! 👋',
                body: 'It\'s been 2 days! Log your expenses now to keep your financial goals on track.',
              );
            }
          }
          break;
      }
      return Future.value(true);
    } catch (e) {
      return Future.value(false);
    }
  });
}

class BackgroundTaskService {
  static Future<void> initialize() async {
    await Workmanager().initialize(
      callbackDispatcher,
      isInDebugMode: false,
    );
    
    // PERIODIC TASK REMOVED: 
    // We no longer register the "dailyNotificationTask" automatically.
    // This gives you full control. If you want to send a notification, 
    // you can do so manually via Firebase Cloud Messaging console.
  }
}
