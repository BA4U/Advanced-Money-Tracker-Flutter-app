import 'dart:convert';
import 'package:http/http.dart' as http;

class FcmSender {
  FcmSender._();

  static String? _serverKey;
  static String? _projectId;

  static void configure({
    required String serverKey,
    required String projectId,
  }) {
    _serverKey = serverKey;
    _projectId = projectId;
  }

  static bool get isConfigured => _serverKey != null && _projectId != null;

  static Future<bool> sendToUser({
    required String token,
    required String title,
    required String body,
    Map<String, String> data = const {},
  }) async {
    if (!isConfigured) return false;

    try {
      final response = await http.post(
        Uri.parse('https://fcm.googleapis.com/fcm/send'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'key=$_serverKey',
        },
        body: jsonEncode({
          'to': token,
          'notification': {
            'title': title,
            'body': body,
            'sound': 'default',
          },
          'data': data,
          'priority': 'high',
        }),
      );

      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<void> sendToMultipleTokens({
    required List<String> tokens,
    required String title,
    required String body,
    Map<String, String> data = const {},
  }) async {
    if (!isConfigured || tokens.isEmpty) return;

    for (final token in tokens) {
      await sendToUser(
        token: token,
        title: title,
        body: body,
        data: data,
      );
    }
  }
}
