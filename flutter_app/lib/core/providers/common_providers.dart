import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Provider for SharedPreferences instance, initialized in main.dart
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('Initialize this in main.dart via override');
});

/// Notifier for the 'has_seen_welcome' flag
class HasSeenWelcomeNotifier extends Notifier<bool> {
  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return prefs.getBool('has_seen_welcome') ?? false;
  }

  Future<void> markSeen() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool('has_seen_welcome', true);
    state = true;
  }

  // Called on sign-out so a logged-out user lands back on the Welcome
  // screen instead of skipping straight to Login forever (this flag used
  // to only ever be set to true, never cleared).
  Future<void> markUnseen() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool('has_seen_welcome', false);
    state = false;
  }
}

final hasSeenWelcomeProvider = NotifierProvider<HasSeenWelcomeNotifier, bool>(() {
  return HasSeenWelcomeNotifier();
});
