// ⚠️ DEPRECATED — LEGACY / BACKUP CODE. DO NOT USE.
// Workspace invitation emails are now sent SERVER-SIDE via Resend in the
// `onInviteCreated` Cloud Function (functions/index.js). This EmailJS client
// service is kept only as a reference/backup and is no longer called anywhere.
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

  static Future<void> sendInviteEmail({
    required String toEmail,
    required String inviterName,
    required String workspaceName,
    required String role,
    required String inviteId,
    required String workspaceId,
    String? appDownloadLink,
  }) async {
    if (!_configured) {
      throw Exception('Email service is not configured. Contact the developer to set it up.');
    }

    try {
      final baseUrl = appDownloadLink ?? 'https://app.advancedmoneytracker.com';
      final acceptLink = '$baseUrl/invite?id=$inviteId';
      await send(
        _serviceId!,
        _templateId!,
        {
          'to_email': toEmail,
          'to_name': toEmail.split('@').first,
          'from_name': inviterName,
          'workspace_name': workspaceName,
          'role': role,
          'invite_id': inviteId,
          'workspace_id': workspaceId,
          'accept_link': acceptLink,
          'app_link': baseUrl,
          'subject': '$inviterName invited you to $workspaceName',
        },
        Options(
          publicKey: _publicKey!,
          privateKey: _privateKey!,
        ),
      );
    } on EmailJSResponseStatus catch (e) {
      debugPrint('EmailJS API Error: [${e.status}] ${e.text}');
      if (e.status == 429) {
        throw Exception('Too many invitations sent recently. Please wait a moment before sending more.');
      }
      if (e.status == 403) {
        throw Exception('Could not send email to this address. It may have been blocked. Try a different email.');
      }
      throw Exception('Email service returned an error (${e.status}). Please try again later.');
    } catch (e, stack) {
      debugPrint('EmailJS Network Error: $e');
      debugPrint('Stacktrace: $stack');
      throw Exception('Could not connect to the email service. Check your internet connection and try again.');
    }
  }
}
