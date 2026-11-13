import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../services/in_app_review_service.dart';
import '../theme/colors.dart';

/// A private "how can we improve?" card shown at a neutral moment.
///
/// Deliberately independent of the Play Store rating prompt: it never asks
/// whether the user likes the app and never leads to the store (Google Play
/// policy forbids gating the rating prompt behind such a question). Whatever
/// is typed goes to the `user_feedback` collection only.
class FeedbackPrompt {
  static bool _showing = false;

  static Future<void> maybeShow(BuildContext context) async {
    if (_showing) return;
    if (!await InAppReviewService.shouldAskForFeedback()) return;
    if (!context.mounted) return;
    _showing = true;
    await InAppReviewService.markFeedbackAsked();
    if (!context.mounted) {
      _showing = false;
      return;
    }
    try {
      final text = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => const _FeedbackSheet(),
      );
      final trimmed = text?.trim() ?? '';
      if (trimmed.isEmpty) return;
      final user = FirebaseAuth.instance.currentUser;
      await FirebaseFirestore.instance.collection('user_feedback').add({
        'userId': user?.uid ?? 'anonymous',
        'email': user?.email ?? '',
        'feedback': trimmed,
        'source': 'in_app_prompt',
        'timestamp': FieldValue.serverTimestamp(),
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Thank you — your feedback reached the team.'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      debugPrint('[FeedbackPrompt] failed (non-fatal): $e');
    } finally {
      _showing = false;
    }
  }
}

class _FeedbackSheet extends StatefulWidget {
  const _FeedbackSheet();

  @override
  State<_FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<_FeedbackSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            24, 20, 24, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'How can we make this better for you?',
              style: TextStyle(
                  color: AppColors.textMain,
                  fontSize: 18,
                  fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              'Anything missing, confusing or annoying? It goes straight to the team.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              maxLines: 4,
              maxLength: 1000,
              style: const TextStyle(color: AppColors.textMain),
              decoration: const InputDecoration(
                hintText: 'Tell us what you think…',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Not now'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () =>
                        Navigator.of(context).pop(_controller.text),
                    child: const Text('Send'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
