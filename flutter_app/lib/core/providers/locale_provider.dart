import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Holds the user's chosen app language and persists it locally so it
/// applies instantly on every launch (before any network calls).
final localeProvider = StateNotifierProvider<LocaleNotifier, Locale?>(
  (ref) => LocaleNotifier(),
);

class LocaleNotifier extends StateNotifier<Locale?> {
  static const _prefsKey = 'app_language';

  LocaleNotifier() : super(null) {
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final code = prefs.getString(_prefsKey);
      if (code != null && code.isNotEmpty && mounted) {
        state = Locale(code);
      }
    } catch (e) {
      debugPrint('Locale load error: $e');
    }
  }

  /// Applies the language immediately and remembers it for next launch.
  Future<void> setLocale(String languageCode) async {
    if (state?.languageCode == languageCode) return;
    state = Locale(languageCode);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, languageCode);
    } catch (e) {
      debugPrint('Locale save error: $e');
    }
  }
}
