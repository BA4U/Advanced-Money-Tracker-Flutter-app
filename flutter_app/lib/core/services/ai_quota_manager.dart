import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/common_providers.dart';

class AiQuotaManager {
  final SharedPreferences? _prefs;

  AiQuotaManager(this._prefs);

  static String _todayKey([String? userId]) {
    final now = DateTime.now();
    final today = '${now.year}_${now.month}_${now.day}';
    return userId != null && userId.isNotEmpty
        ? 'ai_usage_${userId}_$today'
        : 'ai_usage_$today';
  }

  /// Get locally recorded AI usage count for today synchronously.
  int getLocalUsageToday([String? userId]) {
    try {
      final key = _todayKey(userId);
      final count = _prefs?.getInt(key) ?? 0;
      if (count == 0 && userId != null) {
        return _prefs?.getInt(_todayKey()) ?? 0;
      }
      return count;
    } catch (_) {
      return 0;
    }
  }

  /// Increment locally recorded AI usage count for today and return updated value.
  Future<int> incrementUsage([String? userId]) async {
    try {
      final key = _todayKey(userId);
      final current = getLocalUsageToday(userId);
      final next = current + 1;
      await _prefs?.setInt(key, next);
      if (userId != null) {
        await _prefs?.setInt(_todayKey(), next);
      }
      return next;
    } catch (_) {
      return 1;
    }
  }
}

final aiQuotaManagerProvider = Provider<AiQuotaManager>((ref) {
  try {
    final prefs = ref.watch(sharedPreferencesProvider);
    return AiQuotaManager(prefs);
  } catch (_) {
    return AiQuotaManager(null);
  }
});

class AiLocalUsageNotifier extends StateNotifier<int> {
  final AiQuotaManager _manager;

  AiLocalUsageNotifier(this._manager) : super(0) {
    // Read synchronously on creation without async race conditions
    state = _manager.getLocalUsageToday();
  }

  Future<int> recordUsage([String? userId]) async {
    final next = await _manager.incrementUsage(userId);
    // Never allow counter to drop during the same day
    state = max(state + 1, next);
    return state;
  }

  void syncWithServer(int serverCount) {
    if (serverCount > state) {
      state = serverCount;
    }
  }

  void forceCount(int count) {
    if (count > state) {
      state = count;
    }
  }
}

final aiLocalUsageProvider =
    StateNotifierProvider<AiLocalUsageNotifier, int>((ref) {
  return AiLocalUsageNotifier(ref.watch(aiQuotaManagerProvider));
});

