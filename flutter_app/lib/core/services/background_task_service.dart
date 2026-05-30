import 'package:workmanager/workmanager.dart';
import 'package:flutter/foundation.dart';
import 'local_notification_service.dart';

const backgroundTaskName = "dailyNotificationTask";

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      final notificationService = LocalNotificationService();
      await notificationService.initialize();

      switch (task) {
        case backgroundTaskName:
          // Here we would ideally fetch data from Firestore.
          // Since background isolates don't share ProviderScope with the main isolate,
          // we can perform direct API calls or minimal Firebase checks here.
          // For now, we will send a basic reminder if scheduled.
          
          await notificationService.showNotification(
            id: 1001,
            title: 'Daily Summary',
            body: 'Check your budget and upcoming scheduled expenses!',
          );
          break;
      }
      return Future.value(true);
    } catch (e) {
      debugPrint('Background task failed: $e');
      return Future.value(false);
    }
  });
}

class BackgroundTaskService {
  static Future<void> initialize() async {
    await Workmanager().initialize(
      callbackDispatcher,
      isInDebugMode: kDebugMode,
    );
    
    // Register a periodic task for daily notifications
    await Workmanager().registerPeriodicTask(
      "1",
      backgroundTaskName,
      frequency: const Duration(hours: 24),
      // Only run if battery is not low and device is not in power save mode
      constraints: Constraints(
        networkType: NetworkType.connected,
        requiresBatteryNotLow: true,
      ),
    );
  }
}
