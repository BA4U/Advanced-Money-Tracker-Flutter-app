import 'package:emailjs/emailjs.dart';
import 'package:flutter/foundation.dart';

class EmailService {
  EmailService._();

  static bool _configured = false;
  static String? _publicKey;
  static String? _privateKey;
  static String? _serviceId;
  static String? _templateId;

  static void configure({
    required String publicKey,
    required String privateKey,
    required String serviceId,
    required String templateId,
  }) {
    _publicKey = publicKey;
    _privateKey = privateKey;
    _serviceId = serviceId;
    _templateId = templateId;
    _configured = true;
  }

  static bool get isConfigured => _configured;

  static Future<bool> sendInviteEmail({
    required String toEmail,
    required String inviterName,
    required String workspaceName,
    String? appDownloadLink,
  }) async {
    if (!_configured) return false;

    try {
      await send(
        _serviceId!,
        _templateId!,
        {
          'to_email': toEmail,
          'to_name': toEmail.split('@').first,
          'from_name': inviterName,
          'workspace_name': workspaceName,
          'app_link': appDownloadLink ?? 'https://advancedmoneytracker.app',
          'subject': '$inviterName invited you to $workspaceName',
        },
        Options(
          publicKey: _publicKey!,
          privateKey: _privateKey!,
        ),
      );
      return true;
    } catch (e, stack) {
      debugPrint('EmailJS Error: $e');
      debugPrint('Stacktrace: $stack');
      return false;
    }
  }
}
