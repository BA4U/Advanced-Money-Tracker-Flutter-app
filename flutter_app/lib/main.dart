import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'firebase_options.dart';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';
import 'core/providers/locale_provider.dart';
import 'l10n/gen/app_localizations.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'features/workspace_v2/services/email_service.dart';
import 'core/services/cache_service.dart';

// THE DEEP FIX: Conditional imports for platform-specific services
import 'core/platform/mobile_initializer.dart' 
    if (dart.library.js_interop) 'core/platform/web_initializer.dart' as platform;
import 'core/widgets/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // --- GLOBAL CRASH PROTECTION ---
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    FirebaseCrashlytics.instance.recordFlutterFatalError(details);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true; // Prevents the "Gray Screen of Death"
  };

  try {
    // Parallelize initialization to reduce splash screen time
    await Future.wait([
      Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      ),
      dotenv.load(fileName: ".env"),
    ]);

    EmailService.configure(
      publicKey: dotenv.env['EMAILJS_PUBLIC_KEY'] ?? '',
      privateKey: dotenv.env['EMAILJS_PRIVATE_KEY'] ?? '',
      serviceId: dotenv.env['EMAILJS_SERVICE_ID'] ?? '',
      templateId: dotenv.env['EMAILJS_TEMPLATE_ID'] ?? '',
    );

    // Call the platform-specific initializer
    await platform.getPlatformInitializer().initMain();

    // Initialize local cache (Hive)
    await CacheService.init();
    
  } catch (e, stack) {
    FirebaseCrashlytics.instance.recordError(e, stack);
    debugPrint('Critical Initialization Error: $e');
  }

  runApp(
    const ProviderScope(
      child: MoneyTrackerApp(),
    ),
  );
}

class MoneyTrackerApp extends ConsumerStatefulWidget {
  const MoneyTrackerApp({super.key});

  @override
  ConsumerState<MoneyTrackerApp> createState() => _MoneyTrackerAppState();
}

class _MoneyTrackerAppState extends ConsumerState<MoneyTrackerApp> {
  // PERF: on web the browser already shows a loading screen while the engine
  // downloads, so the extra 1.5s branded splash only delays the app. Mobile
  // keeps the splash animation.
  bool _showSplash = !kIsWeb;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Safely initialize platform services after widget build
      platform.getPlatformInitializer().initAppState(ref);
      
      // Precache images for a smoother experience
      if (mounted) {
        precacheImage(const AssetImage('assets/images/logo_horizontal.png'), context);
        precacheImage(const AssetImage('assets/images/app_icon_source.png'), context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_showSplash) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: SplashScreen(onFinish: () {
          setState(() => _showSplash = false);
        }),
      );
    }

    final router = ref.watch(routerProvider);
    final locale = ref.watch(localeProvider);

    return MaterialApp.router(
      title: 'Advanced Money Tracker',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      routerConfig: router,
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
    );
  }
}
