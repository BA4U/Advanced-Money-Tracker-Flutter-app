import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';

// Mobile-specific imports (will be ignored by compiler if kIsWeb is true and tree-shaken)
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:adapty_flutter/adapty_flutter.dart';
import 'features/workspace_v2/services/email_service.dart';
import 'features/workspace_v2/services/fcm_service.dart';
import 'core/services/background_task_service.dart';
import 'core/services/local_notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    // 1. Initialize Firebase first (required for all platforms)
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // 2. Load Environment Variables
    try {
      await dotenv.load(fileName: ".env");
      EmailService.configure(
        publicKey: dotenv.env['EMAILJS_PUBLIC_KEY'] ?? '',
        privateKey: dotenv.env['EMAILJS_PRIVATE_KEY'] ?? '',
        serviceId: dotenv.env['EMAILJS_SERVICE_ID'] ?? '',
        templateId: dotenv.env['EMAILJS_TEMPLATE_ID'] ?? '',
      );
    } catch (e) {
      debugPrint('Warning: .env failed to load. Check assets configuration.');
    }

    // 3. Platform-specific initialization
    if (!kIsWeb) {
      // Mobile-only setup
      await _initMobileServices();
    } else {
      // Web-only setup (optional)
      debugPrint('App running in Web environment');
    }
  } catch (e) {
    debugPrint('Critical Initialization Error: $e');
  }

  runApp(
    const ProviderScope(
      child: MoneyTrackerApp(),
    ),
  );
}

/// Helper function to encapsulate mobile-only services
Future<void> _initMobileServices() async {
  try {
    final localNotificationService = LocalNotificationService();
    await localNotificationService.initialize();
    await BackgroundTaskService.initialize();
    
    // Crashlytics & Performance
    FirebasePerformance.instance.setPerformanceCollectionEnabled(true);
    FlutterError.onError = (errorDetails) {
      FirebaseCrashlytics.instance.recordFlutterFatalError(errorDetails);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };
  } catch (e) {
    debugPrint('Mobile service init failed (non-fatal): $e');
  }
}

class MoneyTrackerApp extends ConsumerStatefulWidget {
  const MoneyTrackerApp({super.key});

  @override
  ConsumerState<MoneyTrackerApp> createState() => _MoneyTrackerAppState();
}

class _MoneyTrackerAppState extends ConsumerState<MoneyTrackerApp> {
  @override
  void initState() {
    super.initState();
    _initializeAdapty();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Safely initialize FCM on mobile
      if (!kIsWeb) {
        ref.read(fcmServiceProvider).initialize();
      }
    });
  }

  Future<void> _initializeAdapty() async {
    if (kIsWeb) return;
    try {
      final apiKey = dotenv.env['ADAPTY_API_KEY'];
      if (apiKey != null) {
        await Adapty().activate(
          configuration: AdaptyConfiguration(apiKey: apiKey),
        );
      }
    } catch (e) {
      debugPrint('Adapty init failed (non-fatal): $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'Advanced Money Tracker',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      routerConfig: router,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('en'),
        Locale('hi'),
      ],
    );
  }
}
