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
}

final hasSeenWelcomeProvider = NotifierProvider<HasSeenWelcomeNotifier, bool>(() {
  return HasSeenWelcomeNotifier();
});
