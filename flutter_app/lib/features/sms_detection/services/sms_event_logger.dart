import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// Structured event log for SMS detection support. Stores timestamped events
/// in a Hive box so users/diagnostics can read what happened without needing
/// adb logcat. Rotated at [maxEntries].
class SmsEventLogger {
  static const _boxName = 'sms_event_log';
  static const _key = 'events';
  static const maxEntries = 500;

  static bool _initialized = false;
  Box? _box;

  Future<Box> _getBox() async {
    if (_box != null && _box!.isOpen) return _box!;
    if (!_initialized) {
      if (!Hive.isBoxOpen(_boxName)) {
        await Hive.openBox(_boxName);
      }
      _initialized = true;
    }
    _box = Hive.isBoxOpen(_boxName)
        ? Hive.box(_boxName)
        : await Hive.openBox(_boxName);
    return _box!;
  }

  Future<void> log({
    required String event,
    String? detail,
    Map<String, dynamic>? data,
  }) async {
    try {
      final box = await _getBox();
      final raw = box.get(_key, defaultValue: '[]') as String;
      final events = (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();

      events.add({
        'ts': DateTime.now().toIso8601String(),
        'event': event,
        if (detail != null) 'detail': detail,
        if (data != null) 'data': data,
      });

      if (events.length > maxEntries) {
        events.removeRange(0, events.length - maxEntries);
      }

      await box.put(_key, jsonEncode(events));
    } catch (e) {
      debugPrint('[SmsEventLogger] Failed to write event: $e');
    }
  }

  Future<List<Map<String, dynamic>>> getEvents({int? limit}) async {
    try {
      final box = await _getBox();
      final raw = box.get(_key, defaultValue: '[]') as String;
      final events = (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
      if (limit != null && events.length > limit) {
        return events.sublist(events.length - limit);
      }
      return events;
    } catch (e) {
      debugPrint('[SmsEventLogger] Failed to read events: $e');
      return [];
    }
  }

  Future<void> clear() async {
    try {
      final box = await _getBox();
      await box.delete(_key);
    } catch (e) {
      debugPrint('[SmsEventLogger] Failed to clear: $e');
    }
  }
}
