import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:adapty_flutter/adapty_flutter.dart';
import '../../features/workspace_v2/services/fcm_service.dart';
import '../services/background_task_service.dart';
import '../services/local_notification_service.dart';
import 'platform_initializer.dart';

class MobileInitializer implements PlatformInitializer {
  @override
  Future<void> initMain() async {
    try {
      final localNotificationService = LocalNotificationService();
      await localNotificationService.initialize();
      await BackgroundTaskService.initialize();
      
      FirebasePerformance.instance.setPerformanceCollectionEnabled(true);
      FlutterError.onError = (errorDetails) {
        FirebaseCrashlytics.instance.recordFlutterFatalError(errorDetails);
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true;
      };
    } catch (e) {
      debugPrint('Mobile service init failed: $e');
    }
  }

  @override
  void initAppState(WidgetRef ref) {
    _initializeAdapty();
    ref.read(fcmServiceProvider).initialize();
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
