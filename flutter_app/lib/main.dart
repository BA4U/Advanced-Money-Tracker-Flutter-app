import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';
import 'core/providers/locale_provider.dart';
import 'l10n/gen/app_localizations.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'features/workspace_v2/services/email_service.dart';

// THE DEEP FIX: Conditional imports for platform-specific services
import 'core/platform/mobile_initializer.dart' 
    if (dart.library.js_interop) 'core/platform/web_initializer.dart' as platform;
import 'core/widgets/splash_screen.dart';

/// Provider to track the core initialization state (Firebase, .env, etc.)
final coreInitProvider = FutureProvider<void>((ref) async {
  // Parallelize initialization to reduce splash screen time
  await Future.wait([
    Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    ),
    dotenv.load(fileName: ".env").catchError((e) => debugPrint('Warning: .env failed to load.')),
  ]);

  EmailService.configure(
    publicKey: dotenv.env['EMAILJS_PUBLIC_KEY'] ?? '',
    privateKey: dotenv.env['EMAILJS_PRIVATE_KEY'] ?? '',
    serviceId: dotenv.env['EMAILJS_SERVICE_ID'] ?? '',
    templateId: dotenv.env['EMAILJS_TEMPLATE_ID'] ?? '',
  );

  // Call the platform-specific initializer
  await platform.getPlatformInitializer().initMain();
});

void main() {
  // 1. Initialize bindings immediately
  WidgetsFlutterBinding.ensureInitialized();

  // 2. Global crash protection
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('Global Flutter Error: \${details.exception}');
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Global Platform Error: \$error');
    return true; 
  };

  // 3. Run App IMMEDIATELY (Do not await anything here to prevent dark screen delay)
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
        precacheImage(const AssetImage('assets/images/logo_square.png'), context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Watch core initialization state
    final initStatus = ref.watch(coreInitProvider);

    // Show splash if on mobile AND (init hasn't finished OR splash timer hasn't finished)
    if (_showSplash) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: SplashScreen(
          // We only finish splash when BOTH core init AND data sync are done
          isReady: initStatus.hasValue,
          onFinish: () {
            setState(() => _showSplash = false);
          }
        ),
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
