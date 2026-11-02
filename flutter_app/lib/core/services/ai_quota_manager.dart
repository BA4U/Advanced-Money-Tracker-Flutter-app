import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AiQuotaManager {
  static String _todayKey() {
    final now = DateTime.now();
    return 'ai_usage_${now.year}_${now.month}_${now.day}';
  }

  /// Get locally recorded AI usage count for today.
  Future<int> getLocalUsageToday() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt(_todayKey()) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Increment locally recorded AI usage count for today and return updated value.
  Future<int> incrementUsage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _todayKey();
      final current = prefs.getInt(key) ?? 0;
      final next = current + 1;
      await prefs.setInt(key, next);
      return next;
    } catch (_) {
      return 1;
    }
  }
}

final aiQuotaManagerProvider = Provider<AiQuotaManager>((ref) {
  return AiQuotaManager();
});

class AiLocalUsageNotifier extends StateNotifier<int> {
  final AiQuotaManager _manager;

  AiLocalUsageNotifier(this._manager) : super(0) {
    _init();
  }

  Future<void> _init() async {
    state = await _manager.getLocalUsageToday();
  }

  Future<int> recordUsage() async {
    final next = await _manager.incrementUsage();
    state = next;
    return next;
  }

  void syncWithServer(int serverCount) {
    state = max(state, serverCount);
  }
}

final aiLocalUsageProvider =
    StateNotifierProvider<AiLocalUsageNotifier, int>((ref) {
  return AiLocalUsageNotifier(ref.watch(aiQuotaManagerProvider));
});
