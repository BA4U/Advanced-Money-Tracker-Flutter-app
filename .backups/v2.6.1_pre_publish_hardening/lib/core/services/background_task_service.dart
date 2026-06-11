import 'package:workmanager/workmanager.dart';
import 'package:flutter/foundation.dart';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    // This is a stub to satisfy the Workmanager requirement if a task is still pending on the device.
    // We always return true to stop any retry cycles.
    return Future.value(true);
  });
}

class BackgroundTaskService {
  static Future<void> initialize() async {
    try {
      // Initialize with debugMode: false to suppress all technical notifications.
      await Workmanager().initialize(
        callbackDispatcher,
        isInDebugMode: false, 
      );
      
      // Explicitly cancel all tasks that might have been registered in previous versions.
      // This is the "Deep Clean" that removes the 'dailyNotificationTask' from the OS scheduler.
      await Workmanager().cancelAll();
      
      debugPrint('[BackgroundTaskService] Background tasks initialized and all pending tasks cancelled.');
    } catch (e) {
      debugPrint('[BackgroundTaskService] Error during cleanup: $e');
    }
  }
}
