import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

class FcmSender {
  FcmSender._();

  static Future<bool> sendToUser({
    required String userId,
    required String title,
    required String body,
    Map<String, String> data = const {},
  }) async {
    try {
      final function = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('sendPushNotification');
      final result = await function.call({
        'userId': userId,
        'title': title,
        'body': body,
        'data': data,
      });
      return (result.data as Map)['success'] == true;
    } catch (e) {
      debugPrint('[FcmSender] sendToUser failed: $e');
      return false;
    }
  }

  static Future<void> sendToMultipleUsers({
    required List<String> userIds,
    required String title,
    required String body,
    Map<String, String> data = const {},
  }) async {
    for (final uid in userIds) {
      await sendToUser(userId: uid, title: title, body: body, data: data);
    }
  }

  static Future<bool> subscribeToTopic({
    required String topic,
    required List<String> tokens,
  }) async {
    try {
      final function = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('subscribeToTopic');
      final result = await function.call({
        'topic': topic,
        'tokens': tokens,
      });
      return (result.data as Map)['success'] == true;
    } catch (e) {
      debugPrint('[FcmSender] subscribeToTopic failed: $e');
      return false;
    }
  }

  static Future<bool> unsubscribeFromTopic({
    required String topic,
    required List<String> tokens,
  }) async {
    try {
      final function = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('unsubscribeFromTopic');
      final result = await function.call({
        'topic': topic,
        'tokens': tokens,
      });
      return (result.data as Map)['success'] == true;
    } catch (e) {
      debugPrint('[FcmSender] unsubscribeFromTopic failed: $e');
      return false;
    }
  }

  static Future<bool> sendToTopic({
    required String topic,
    required String title,
    required String body,
    Map<String, String> data = const {},
  }) async {
    try {
      final function = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('sendToTopic');
      final result = await function.call({
        'topic': topic,
        'title': title,
        'body': body,
        'data': data,
      });
      return (result.data as Map)['success'] == true;
    } catch (e) {
      debugPrint('[FcmSender] sendToTopic failed: $e');
      return false;
    }
  }
}
