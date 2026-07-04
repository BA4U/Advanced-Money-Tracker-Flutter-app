import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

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

  Box? _cachedBox;

  Future<Box> _getBox() async {
    if (_cachedBox != null && _cachedBox!.isOpen) return _cachedBox!;
    if (!_initialized) await init();
    _cachedBox = Hive.isBoxOpen(_boxName) ? Hive.box(_boxName) : await Hive.openBox(_boxName);
    _initialized = true;
    return _cachedBox!;
  }

  Future<void> putString(String key, String value) async {
    final box = await _getBox();
    await box.put(key, value);
  }

  Future<String?> getString(String key) async {
    final box = await _getBox();
    return box.get(key);
  }

  Future<void> putJson(String key, dynamic value) async {
    try {
      final sanitized = _sanitize(value);
      final box = await _getBox();
      await box.put(key, jsonEncode(sanitized));
    } catch (e) {
      print('Cache Put Error: $e');
    }
  }

  dynamic _sanitize(dynamic value) {
    if (value is Timestamp) {
      return value.millisecondsSinceEpoch;
    }
    if (value is DateTime) {
      return value.millisecondsSinceEpoch;
    }
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), _sanitize(v)));
    }
    if (value is List) {
      return value.map((v) => _sanitize(v)).toList();
    }
    if (value is num || value is bool || value == null) {
      return value;
    }
    if (value is String) return value;
    return value.toString();
  }

  Future<T?> getJson<T>(String key) async {
    try {
      final box = await _getBox();
      final raw = box.get(key);
      if (raw == null) return null;
      return jsonDecode(raw) as T;
    } catch (e) {
      debugPrint('Cache Get Error: $e');
      return null;
    }
  }

  Future<void> remove(String key) async {
    final box = await _getBox();
    await box.delete(key);
  }

  Future<void> clear() async {
    final box = await _getBox();
    await box.clear();
  }
}
