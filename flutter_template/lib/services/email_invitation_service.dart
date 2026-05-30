import 'dart:convert';
import 'package:http/http.dart' as http;

class EmailInvitationService {
  // Replace these with your actual EmailJS credentials
  static const String _serviceId = 'YOUR_SERVICE_ID';
  static const String _templateId = 'YOUR_TEMPLATE_ID';
  static const String _userId = 'YOUR_PUBLIC_KEY'; // Usually called Public Key now in EmailJS

  /// Sends an invitation email using EmailJS REST API
  static Future<bool> sendInvitationEmail({
    required String toEmail,
    required String roleName,
    required String inviteLink,
    required String inviterName,
  }) async {
    final url = Uri.parse('https://api.emailjs.com/api/v1.0/email/send');

    try {
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'service_id': _serviceId,
          'template_id': _templateId,
          'user_id': _userId,
          'template_params': {
            'to_email': toEmail,
            'role_name': roleName,
            'invite_link': inviteLink,
            'inviter_name': inviterName,
          }
        }),
      );

      if (response.statusCode == 200) {
        print('Email sent successfully');
        return true;
      } else {
        print('Failed to send email. Status code: ${response.statusCode}');
        print('Response body: ${response.body}');
        return false;
      }
    } catch (e) {
      print('Error sending email: $e');
      return false;
    }
  }
}
