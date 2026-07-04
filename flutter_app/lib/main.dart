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
import 'core/services/auth_service.dart';
import 'core/services/offline_sync_service.dart';
import 'core/widgets/splash_screen.dart';

// THE DEEP FIX: Conditional imports for platform-specific services
import 'core/platform/mobile_initializer.dart' 
    if (dart.library.js_interop) 'core/platform/web_initializer.dart' as platform;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Cache (Hive) before Firebase to prevent "Box not found" errors
  try {
    await CacheService.init();
    await OfflineSyncService.ensureBox();
  } catch (e) {
    debugPrint('Cache init error: $e');
  }

  // Only Firebase is critical before first frame — rest is deferred
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Firebase init error: $e');
  }

  // Global crash handlers — set up ASAP
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    FirebaseCrashlytics.instance.recordFlutterFatalError(details);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true;
  };

  // Show splash immediately while deferred init runs in background
  runApp(
    const ProviderScope(
      child: MoneyTrackerApp(),
    ),
  );
}

/// Deferred initialisation — runs after the first frame so the splash
/// screen is visible immediately instead of showing a blank white screen.
Future<void> _deferredInit() async {
  try {
    await dotenv.load(fileName: ".env");

    EmailService.configure(
      publicKey: dotenv.env['EMAILJS_PUBLIC_KEY'] ?? '',
      privateKey: dotenv.env['EMAILJS_PRIVATE_KEY'] ?? '',
      serviceId: dotenv.env['EMAILJS_SERVICE_ID'] ?? '',
      templateId: dotenv.env['EMAILJS_TEMPLATE_ID'] ?? '',
    );

    await platform.getPlatformInitializer().initMain();
  } catch (e) {
    debugPrint('Deferred init error: $e');
  }
}

class MoneyTrackerApp extends ConsumerStatefulWidget {
  const MoneyTrackerApp({super.key});

  @override
  ConsumerState<MoneyTrackerApp> createState() => _MoneyTrackerAppState();
}

class _MoneyTrackerAppState extends ConsumerState<MoneyTrackerApp> {
  bool _minimumSplashDone = false;

  @override
  void initState() {
    super.initState();
    // Minimum splash time — aligned just after the progress bar finishes
    // filling (~1300ms) so the bar visibly completes, then the app loads.
    Future.delayed(const Duration(milliseconds: 1450), () {
      if (mounted) setState(() => _minimumSplashDone = true);
    });

    // Defer non-critical init to after the first frame so the splash
    // screen paints immediately.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _deferredInit();
      platform.getPlatformInitializer().initAppState(ref);

      if (mounted) {
        // Splash logo first so it's decoded and fades in smoothly (no pop-in).
        precacheImage(const AssetImage('assets/images/logo_square.png'), context);
        precacheImage(const AssetImage('assets/images/logo_horizontal.png'), context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final locale = ref.watch(localeProvider);

    final showSplash = authState.isLoading || !_minimumSplashDone;

    if (showSplash) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SplashScreen(),
      );
    }

    final router = ref.watch(routerProvider);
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
