import '../services/error_reporter.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/signup_screen.dart';
import '../../features/auth/screens/welcome_screen.dart';
import '../../features/auth/screens/email_verification_screen.dart';
import '../../features/dashboard/screens/dashboard_screen.dart';
import '../../features/transactions/screens/transactions_screen.dart';
import '../../features/goals/screens/goals_screen.dart';
import '../../features/loans/screens/loans_screen.dart';
import '../../features/reports/screens/reports_screen.dart';
import '../../features/scheduled/screens/scheduled_screen.dart';
import '../../features/ai_coach/screens/ai_coach_screen.dart';
import '../../features/sms_detection/screens/sms_detection_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../../features/activity_logs/screens/activity_logs_screen.dart';
import '../../features/workspace_v2/screens/notifications_screen.dart';
import '../../features/workspace/screens/invite_accept_screen.dart';
import '../../features/premium/screens/premium_screen.dart';
import '../widgets/app_scaffold.dart';
import '../services/auth_service.dart';
import '../services/analytics_service.dart';
import '../providers/common_providers.dart';
import '../theme/colors.dart';

/// Stable across GoRouter rebuilds (routerProvider recreates GoRouter on auth
/// changes) — lets non-widget code (e.g. a notification tap callback) navigate
/// without needing a BuildContext of its own.
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Records the current route with Crashlytics on every navigation.
///
/// Layout errors (a RenderFlex overflow, say) are caught by the global
/// `FlutterError.onError` in main.dart, so the only stack frame Crashlytics
/// ever sees is that handler — the report says "overflowed by 6.3 pixels"
/// and gives no clue which screen did it. Release builds strip the widget
/// creator info that would name it, but the route is always available, and
/// knowing the screen is enough to find the widget.
///
/// Breadcrumbs (`log`) keep the navigation history leading up to the error;
/// the custom key answers "where was the user when it broke".
class _CrashlyticsRouteObserver extends NavigatorObserver {
  void _record(Route<dynamic>? route) {
    final name = route?.settings.name;
    if (name != null && name.isNotEmpty) ErrorReporter.currentRoute = name;
    if (kIsWeb || name == null || name.isEmpty) return;
    FirebaseCrashlytics.instance.setCustomKey('current_route', name);
    FirebaseCrashlytics.instance.log('navigated to $name');
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record(previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _record(newRoute);
}

final routerProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authStateProvider);
  final userSync = ref.watch(userSyncProvider);
  final hasSeenWelcome = ref.watch(hasSeenWelcomeProvider);
  final analytics = ref.watch(analyticsServiceProvider);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/',
    observers: [analytics.observer, _CrashlyticsRouteObserver()],
    redirect: (context, state) {
      final user = authState.valueOrNull;
      final isLoggedIn = user != null;

      // 1. Loading Guard: If auth is ready but sync is still running, 
      // the App already shows the SplashScreen (in main.dart).
      // We return null here to let GoRouter wait for the next state update.
      if (isLoggedIn && userSync.isLoading) return null;

      final isAuthRoute = state.matchedLocation == '/login' ||
          state.matchedLocation == '/signup' ||
          state.matchedLocation == '/welcome' ||
          state.matchedLocation == '/verify-email';

      // 2. Welcome Screen Logic (Show only once for new users)
      if (!isLoggedIn && !hasSeenWelcome && state.matchedLocation != '/welcome') {
        return '/welcome';
      }

      // 3. Auth Redirection
      if (!isLoggedIn && !isAuthRoute) {
        final original = state.uri.toString();
        return '/login?redirect=${Uri.encodeComponent(original)}';
      }

      if (isLoggedIn && isAuthRoute) {
        if (state.matchedLocation == '/verify-email') return null;
        final redirect = state.uri.queryParameters['redirect'];
        if (redirect != null && redirect.isNotEmpty) return redirect;
        return '/';
      }

      // 4. Verification Guard
      if (isLoggedIn && !user.emailVerified && !user.isAnonymous &&
          state.matchedLocation != '/verify-email') {
        final original = state.uri.toString();
        return '/verify-email?redirect=${Uri.encodeComponent(original)}';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/welcome',
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/signup',
        builder: (context, state) => const SignupScreen(),
      ),
      GoRoute(
        path: '/verify-email',
        builder: (context, state) => const EmailVerificationScreen(),
      ),
      GoRoute(
        path: '/invite',
        builder: (context, state) {
          final id = state.uri.queryParameters['id'] ?? '';
          return InviteAcceptScreen(inviteId: id);
        },
      ),
      GoRoute(
        path: '/subscription',
        builder: (context, state) => const SubscriptionScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) => AppScaffold(child: child),
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/transactions',
            builder: (context, state) => const TransactionsScreen(),
          ),
          GoRoute(
            path: '/goals',
            builder: (context, state) => const GoalsScreen(),
          ),
          GoRoute(
            path: '/loans',
            builder: (context, state) => const LoansScreen(),
          ),
          GoRoute(
            path: '/reports',
            builder: (context, state) => const ReportsScreen(),
          ),
          GoRoute(
            path: '/scheduled',
            builder: (context, state) => const ScheduledScreen(),
          ),
          GoRoute(
            path: '/ai-coach',
            builder: (context, state) => const AICoachScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsScreen(),
          ),
          GoRoute(
            path: '/activity-logs',
            builder: (context, state) => const ActivityLogsScreen(),
          ),
          GoRoute(
            path: '/notifications',
            builder: (context, state) => const NotificationsScreen(),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const SettingsScreen(),
          ),
          GoRoute(
            path: '/sms-detections',
            builder: (context, state) => const SmsDetectionScreen(),
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 64, color: AppColors.danger),
              const SizedBox(height: 24),
              const Text('Navigation Error',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textMain)),
              const SizedBox(height: 12),
              Text(state.error?.toString() ?? 'An unexpected error occurred.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textMuted)),
              const SizedBox(height: 32),
              ElevatedButton(
                onPressed: () => context.go('/'),
                child: const Text('Go to Home'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
});
