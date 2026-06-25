import 'dart:convert';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final cacheServiceProvider = Provider<CacheService>((ref) => CacheService());

class CacheService {
  static bool _initialized = false;
  static const _boxName = 'app_cache';

  static Future<void> init() async {
    if (_initialized) return;
    await Hive.initFlutter();
    await Hive.openBox(_boxName);
    _initialized = true;
  }

  Box get _box => Hive.box(_boxName);

  Future<void> putString(String key, String value) async {
    await _box.put(key, value);
  }

  String? getString(String key) {
    return _box.get(key);
  }

  Future<void> putJson(String key, dynamic value) async {
    await _box.put(key, jsonEncode(value));
  }

  T? getJson<T>(String key) {
    final raw = _box.get(key);
    if (raw == null) return null;
    return jsonDecode(raw) as T;
  }

  Future<void> remove(String key) async {
    await _box.delete(key);
  }

  Future<void> clear() async {
    await _box.clear();
  }
}
