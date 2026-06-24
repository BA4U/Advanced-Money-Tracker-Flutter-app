import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/firebase_service.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../auth/screens/login_screen.dart';
import '../../../core/utils/error_handler.dart';

class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final firebaseInit = ref.watch(firebaseInitializedProvider);
    final authState = ref.watch(authStateProvider);

    return firebaseInit.when(
      loading: () => const LoadingWidget(message: 'Initializing...'),
      error: (e, _) => Scaffold(
        body: Center(child: Text(ErrorHandler.userFriendlyError(e))),
      ),
      data: (_) {
        return authState.when(
          loading: () => const LoadingWidget(message: 'Loading...'),
          error: (e, _) => Scaffold(
            body: Center(child: Text(ErrorHandler.userFriendlyError(e))),
          ),
          data: (user) {
            if (user != null) {
              return const SizedBox(); // Router handles redirect
            }
            return const LoginScreen();
          },
        );
      },
    );
  }
}
