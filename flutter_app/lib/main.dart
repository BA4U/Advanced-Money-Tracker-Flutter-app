import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'features/workspace_v2/services/email_service.dart';
import 'core/services/auth_service.dart';

// THE DEEP FIX: Conditional imports for platform-specific services
import 'core/platform/mobile_initializer.dart' 
    if (dart.library.js_interop) 'core/platform/web_initializer.dart' as platform;
import 'core/widgets/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // --- GLOBAL CRASH PROTECTION ---
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('Global Flutter Error: ${details.exception}');
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Global Platform Error: $error');
    return true; // Prevents the "Gray Screen of Death"
  };

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    try {
      await dotenv.load(fileName: ".env");
      EmailService.configure(
        publicKey: dotenv.env['EMAILJS_PUBLIC_KEY'] ?? '',
        privateKey: dotenv.env['EMAILJS_PRIVATE_KEY'] ?? '',
        serviceId: dotenv.env['EMAILJS_SERVICE_ID'] ?? '',
        templateId: dotenv.env['EMAILJS_TEMPLATE_ID'] ?? '',
      );
    } catch (e) {
      debugPrint('Warning: .env failed to load.');
    }

    // Call the platform-specific initializer
    await platform.getPlatformInitializer().initMain();
    
  } catch (e) {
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
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    _initializeBackground();
  }

  Future<void> _initializeBackground() async {
    // 1. Start platform services (Sync call)
    platform.getPlatformInitializer().initAppState(ref);
    
    // 2. Wait for basic Auth state to resolve
    final auth = ref.read(authServiceProvider);
    if (auth.currentUser != null) {
      ref.read(userSyncProvider.future).catchError((e) => false);
    }

    // 3. Short minimum delay for smooth animation
    await Future.delayed(const Duration(milliseconds: 600));
    
    if (mounted) {
      setState(() => _showSplash = false);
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
      builder: (context, child) {
        return Stack(
          children: [
            if (child != null) child,
            if (_showSplash)
              Positioned.fill(
                child: SplashScreen(
                  onFinish: () {}, // Triggered by state change above
                ),
              ),
          ],
        );
      },
    );
  }
}
