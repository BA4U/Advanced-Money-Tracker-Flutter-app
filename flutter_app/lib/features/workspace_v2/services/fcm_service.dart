import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';

final fcmServiceProvider = Provider<FcmService>((ref) => FcmService(ref));

class FcmService {
  final Ref _ref;
  late final FirebaseMessaging _messaging;

  FcmService(this._ref) {
    _messaging = FirebaseMessaging.instance;
  }

  Future<void> initialize() async {
    NotificationSettings settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      announcement: false,
      carPlay: false,
      criticalAlert: false,
      provisional: false,
    );

    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      debugPrint('[FCM] Notification permission denied');
      return;
    }

    await _registerToken();

    _messaging.onTokenRefresh.listen(_onTokenRefresh);

    FirebaseMessaging.onMessage.listen(_onForegroundMessage);

    FirebaseMessaging.onMessageOpenedApp.listen(_onNotificationTap);

    final remoteMessage = await _messaging.getInitialMessage();
    if (remoteMessage != null) {
      _onNotificationTap(remoteMessage);
    }
  }

  Future<void> _registerToken() async {
    try {
      final token = await _messaging.getToken();
      if (token != null) {
        await _saveToken(token);
      }
    } catch (e) {
      debugPrint('[FCM] Token registration failed: $e');
    }
  }

  Future<void> _onTokenRefresh(String token) async {
    await _saveToken(token);
  }

  Future<void> _saveToken(String token) async {
    final user = _ref.read(currentUserProvider);
    if (user == null) return;

    final firestore = _ref.read(firestoreServiceProvider);
    await firestore.userDoc(user.uid).set({
      'fcmTokens': FieldValue.arrayUnion([token]),
    }, SetOptions(merge: true));
  }

  Future<void> removeToken() async {
    try {
      final token = await _messaging.getToken();
      final user = _ref.read(currentUserProvider);
      if (user != null && token != null) {
        final firestore = _ref.read(firestoreServiceProvider);
        await firestore.userDoc(user.uid).set({
          'fcmTokens': FieldValue.arrayRemove([token]),
        }, SetOptions(merge: true));
      }
    } catch (e) {
      debugPrint('[FCM] Token removal failed: $e');
    }
  }

  void _onForegroundMessage(RemoteMessage message) {
    debugPrint('[FCM] Foreground message: ${message.messageId}');
  }

  void _onNotificationTap(RemoteMessage message) {
    final data = message.data;
    if (data case {'type': final String type, 'route': final String route}) {
      _navigateTo(type, route);
    }
  }

  void _navigateTo(String type, String route) {}
}
