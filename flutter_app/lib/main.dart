import 'core/services/error_reporter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'firebase_options.dart';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';
import 'core/providers/locale_provider.dart';
import 'l10n/gen/app_localizations.dart';
import 'core/services/cache_service.dart';
import 'core/services/auth_service.dart';
import 'core/services/offline_sync_service.dart';
import 'core/services/app_lock_service.dart';
import 'features/sms_detection/services/sms_detection_repository.dart';
import 'core/widgets/splash_screen.dart';
import 'core/widgets/lock_screen.dart';

import 'core/providers/common_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'core/services/revenuecat_service.dart';

// THE DEEP FIX: Conditional imports for platform-specific services
import 'core/platform/mobile_initializer.dart' 
    if (dart.library.js_interop) 'core/platform/web_initializer.dart' as platform;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Android 15 (targetSdk 35+) draws every app edge-to-edge whether it opts
  // in or not. Flutter already does this on recent versions, but declaring
  // it explicitly makes the behaviour identical below API 35 too, rather
  // than the app looking subtly different across versions. Transparent bars
  // go with it so the system doesn't paint its own scrim over our
  // background, and contrast enforcement is off for the same reason.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
    systemStatusBarContrastEnforced: false,
  ));

  // Initialize SharedPreferences early
  final prefs = await SharedPreferences.getInstance();

  // Initialize Cache (Hive) before Firebase to prevent "Box not found" errors
  try {
    await CacheService.init();
    await OfflineSyncService.ensureBox();
    await SmsDetectionRepository.ensureBox();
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
    // firebase_crashlytics has no web implementation: every call there fails
    // asynchronously, and that failure lands back in the handler below.
    if (kIsWeb) {
      // Web has no Crashlytics: send it to our own error log instead, but
      // skip pure layout overflows (cosmetic, and very noisy).
      if (!details.exceptionAsString().contains('overflowed')) {
        ErrorReporter.reportFlutterError(details, fatal: true);
      }
      return;
    }

    // A RenderFlex overflow is a layout defect, not a crash: the app keeps
    // running and the user sees a few clipped pixels.
    final errStr = details.exceptionAsString();
    final isLayoutOverflow = errStr.contains('overflowed');
    final isFirestorePlatformError =
        errStr.contains('cloud_firestore') ||
        errStr.contains('messages.pigeon') ||
        errStr.contains('FirebaseFirestore');

    if (isLayoutOverflow || isFirestorePlatformError) {
      FirebaseCrashlytics.instance.recordFlutterError(details, fatal: false);
    } else {
      FirebaseCrashlytics.instance.recordFlutterFatalError(details);
    }
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    if (kIsWeb) {
      debugPrint('Uncaught error: $error');
      ErrorReporter.report(error, stack, fatal: true, context: 'uncaught');
      return true;
    }
    final errStr = error.toString();
    final isFirestorePlatformError =
        errStr.contains('cloud_firestore') ||
        errStr.contains('messages.pigeon') ||
        errStr.contains('FirebaseFirestore');

    FirebaseCrashlytics.instance.recordError(
      error,
      stack,
      fatal: !isFirestorePlatformError,
    );
    return true;
  };

  // Global graceful crash fallback for rendering/widget exceptions
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return Material(
      color: const Color(0xFF0B0F19),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF00A3FF).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.refresh_rounded, size: 36, color: Color(0xFF00A3FF)),
              ),
              const SizedBox(height: 16),
              const Text(
                'Something took an unexpected turn',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFFF9FAFB), fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              const Text(
                'Your financial data is completely safe.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 13),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () {
                  rootNavigatorKey.currentState?.pushNamedAndRemoveUntil('/', (route) => false);
                },
                icon: const Icon(Icons.home_rounded, size: 18),
                label: const Text('Return to Dashboard', style: TextStyle(fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00A3FF),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  };

  // Show splash immediately while deferred init runs in background
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const MoneyTrackerApp(),
    ),
  );
}

/// Deferred initialisation — runs after the first frame so the splash
/// screen is visible immediately instead of showing a blank white screen.
Future<void> _deferredInit() async {
  try {
    // .env is intentionally NOT bundled (it held secrets). Invite emails are
    // sent server-side via Resend, so no client-side email config is needed.
    await platform.getPlatformInitializer().initMain();
  } catch (e) {
    debugPrint('Deferred init error: $e');
  }

  // Initialize RevenueCat for in-app purchases (mobile only — web uses Razorpay)
  if (!kIsWeb) {
    try {
      await Purchases.setLogLevel(kDebugMode ? LogLevel.debug : LogLevel.error);
      await Purchases.configure(PurchasesConfiguration(
        RevenueCatService.apiKey,
      ));
    } catch (e) {
      debugPrint('RevenueCat init error: $e');
    }
  }
}

class MoneyTrackerApp extends ConsumerStatefulWidget {
  const MoneyTrackerApp({super.key});

  @override
  ConsumerState<MoneyTrackerApp> createState() => _MoneyTrackerAppState();
}

class _MoneyTrackerAppState extends ConsumerState<MoneyTrackerApp> with WidgetsBindingObserver {
  bool _minimumSplashDone = false;
  bool _pendingLockOnResume = false;
  bool _isBackgrounded = false;

  @override
  void initState() {
    super.initState();
    debugPrint('[DIAG-APP] MoneyTrackerApp.initState @ ${DateTime.now()}');
    WidgetsBinding.instance.addObserver(this);

    // Minimum splash time — aligned with the splash screen animation duration (2400ms)
    // plus a small buffer so the gentle fade-out fully completes before the
    // splash is removed and content is revealed.
    Future.delayed(const Duration(milliseconds: 2500), () {
      debugPrint('[DIAG-APP] minimumSplashDone timer fired @ ${DateTime.now()}');
      if (mounted) setState(() => _minimumSplashDone = true);
    });

    // Defer non-critical init to after the first frame so the splash
    // screen paints immediately.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _deferredInit();
      platform.getPlatformInitializer().initAppState(ref);
      _engageLockIfEnabled(); // cold start — lock immediately if enabled

      if (mounted) {
        // Splash logo first so it's decoded and fades in smoothly (no pop-in).
        precacheImage(const AssetImage('assets/images/logo_square.png'), context);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Engaging on `paused` (confirmed backgrounded) rather than `inactive`
  // (a brief transient state also hit during normal transitions like
  // opening a system picker) avoids locking the app on every incidental
  // focus change.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pendingLockOnResume = true;
      if (mounted) setState(() => _isBackgrounded = true);
    } else if (state == AppLifecycleState.resumed) {
      if (mounted) setState(() => _isBackgrounded = false);
      if (_pendingLockOnResume) {
        _pendingLockOnResume = false;
        _engageLockIfEnabled();
      }
    }
  }

  Future<void> _engageLockIfEnabled() async {
    final lockService = ref.read(appLockServiceProvider);
    final enabled = await lockService.isEnabled();
    final hasPin = await lockService.hasPin();
    if (enabled && hasPin && mounted) {
      ref.read(appLockEngagedProvider.notifier).state = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final userSync = ref.watch(userSyncProvider);
    final locale = ref.watch(localeProvider);

    final isSyncing = authState.valueOrNull != null && userSync.isLoading;
    final showSplash = authState.isLoading || !_minimumSplashDone || isSyncing;
    debugPrint('[DIAG-APP] build() authLoading=${authState.isLoading} minDone=$_minimumSplashDone '
        'isSyncing=$isSyncing => showSplash=$showSplash @ ${DateTime.now()}');

    final router = ref.watch(routerProvider);
    final lockEngaged = ref.watch(appLockEngagedProvider);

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
      builder: (context, child) {
        return Stack(
          children: [
            if (child != null) child,
            if (_isBackgrounded)
              Container(
                color: const Color(0xFF0B0F19),
                child: Center(
                  child: Image.asset(
                    'assets/images/logo_square.png',
                    width: 72,
                    height: 72,
                  ),
                ),
              ),
            if (!showSplash && lockEngaged)
              const LockScreen(),
            if (showSplash)
              const SplashScreen(),
          ],
        );
      },
    );
  }
}
