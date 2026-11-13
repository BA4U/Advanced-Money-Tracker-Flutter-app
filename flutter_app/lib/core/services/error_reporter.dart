import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// One place that reports problems users run into, on every platform.
///
///  * **Android / iOS** -> Firebase Crashlytics (crash-free stats, stack
///    traces, device info — viewed in the Firebase console).
///  * **Web** -> Crashlytics has no web implementation, so the error is written
///    to the `error_logs` Firestore collection instead (the same collection the AI
///    service already uses). The Cloud Function `onErrorLogCreated` sends an
///    alert email, at most once per kind of error every few hours.
///
/// Design rules — this runs inside error handlers, so it must be harmless:
///  * It NEVER throws, and a failure inside the reporter is swallowed.
///    It never reports its own failures (no feedback loop).
///  * Rate-limited per session and de-duplicated, so a render loop cannot
///    flood the database or the quota.
///  * Only the error text, a truncated stack, the screen, app version and
///    platform are sent — no transaction data, no balances.
class ErrorReporter {
  ErrorReporter._();

  /// Screen the user is on; set by the router observer.
  static String currentRoute = '';

  static const int _maxReportsPerSession = 25;
  static const Duration _sameErrorCooldown = Duration(minutes: 10);

  static bool _busy = false;
  static int _sent = 0;
  static final Map<String, DateTime> _lastSentByFingerprint = {};
  static String? _version;

  /// Report a caught or uncaught error. Fire-and-forget; safe to call anywhere.
  static void report(
    Object error,
    StackTrace? stack, {
    bool fatal = false,
    String? context,
  }) {
    if (_busy) return; // never recurse from inside the reporter
    _busy = true;
    try {
      unawaited(_report(error, stack, fatal: fatal, context: context)
          .catchError((Object _) {})
          .whenComplete(() => _busy = false));
    } catch (_) {
      _busy = false;
    }
  }

  /// Convenience for [FlutterError.onError].
  static void reportFlutterError(FlutterErrorDetails details,
      {bool fatal = false}) {
    report(details.exception, details.stack, fatal: fatal, context: 'flutter');
  }

  static Future<void> _report(
    Object error,
    StackTrace? stack, {
    required bool fatal,
    String? context,
  }) async {
    final message = _truncate(error.toString(), 600);
    final stackText = _truncate(stack?.toString() ?? '', 3500);
    final fingerprint = _fingerprint(message, stackText);

    if (!kIsWeb) {
      // Native: Crashlytics. Handled errors are non-fatal; the global crash
      // handlers in main.dart still use the fatal API for real crashes.
      try {
        final c = FirebaseCrashlytics.instance;
        if (context != null) await c.setCustomKey('error_context', context);
        if (currentRoute.isNotEmpty) {
          await c.setCustomKey('current_route', currentRoute);
        }
        await c.recordError(error, stack, fatal: fatal, reason: context);
      } catch (_) {}
      return;
    }

    // ---- Web fallback: Firestore ----
    final user = _currentUid();
    if (user == null) return; // rules only accept signed-in writers
    if (_sent >= _maxReportsPerSession) return;
    final last = _lastSentByFingerprint[fingerprint];
    if (last != null && DateTime.now().difference(last) < _sameErrorCooldown) {
      return;
    }
    _lastSentByFingerprint[fingerprint] = DateTime.now();
    _sent++;

    final version = await _appVersion();
    await FirebaseFirestore.instance.collection('error_logs').add({
      'platform': 'web',
      'appVersion': version,
      'route': _truncate(currentRoute, 120),
      'message': message,
      'stack': stackText,
      'fatal': fatal,
      'fingerprint': fingerprint,
      'userId': user,
      if (context != null) 'context': _truncate(context, 80),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  static String? _currentUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  static Future<String> _appVersion() async {
    if (_version != null) return _version!;
    try {
      final info = await PackageInfo.fromPlatform();
      _version = '${info.version}+${info.buildNumber}';
    } catch (_) {
      _version = 'unknown';
    }
    return _version!;
  }

  /// Same bug -> same fingerprint, so the alert email fires once per bug,
  /// not once per user. Ignores numbers/addresses that vary between runs.
  static String _fingerprint(String message, String stack) {
    final firstLine = message.split('\n').first.replaceAll(RegExp(r'[0-9]+'), '#');
    final frame = stack
        .split('\n')
        .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '')
        .replaceAll(RegExp(r'[0-9]+'), '#');
    var h = 5381;
    for (final c in '$firstLine|$frame'.codeUnits) {
      h = ((h * 33) ^ c) & 0x7fffffff;
    }
    return h.toRadixString(16);
  }

  static String _truncate(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);
}
