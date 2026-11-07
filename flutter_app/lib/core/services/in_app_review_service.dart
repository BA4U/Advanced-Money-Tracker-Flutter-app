import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// Professional, non-intrusive In-App Review manager.
/// Adheres strictly to Google Play review guidelines and user experience best practices:
/// 1. Only requests after genuine user delight milestones (e.g. 5+ transactions or goal progress).
/// 2. Strictly enforces a 30-day quiet period between prompts.
/// 3. Maximum 3 lifetime automatic prompts.
/// 4. 100% silent fallback on errors or unsupported environments — zero user friction.
class InAppReviewService {
  static const String _prefLastPromptTime = 'in_app_review_last_prompt_time';
  static const String _prefPromptCount = 'in_app_review_prompt_count';
  static const String _prefHasRated = 'in_app_review_has_rated';
  static const String _playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.advancedmoneytracker.advanced_money_tracker';

  static final InAppReview _inAppReview = InAppReview.instance;

  /// Check if the user qualifies for an in-app review prompt after a milestone.
  static Future<void> checkAndRequestMilestoneReview({
    required int transactionCount,
    bool isMilestoneAchieved = false,
  }) async {
    // Only consider after minimum 5 transactions or a milestone
    if (transactionCount < 5 && !isMilestoneAchieved) {
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final hasRated = prefs.getBool(_prefHasRated) ?? false;
      if (hasRated) return;

      final promptCount = prefs.getInt(_prefPromptCount) ?? 0;
      if (promptCount >= 3) return; // Cap at 3 lifetime prompts

      final lastPromptMs = prefs.getInt(_prefLastPromptTime) ?? 0;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      const thirtyDaysMs = 30 * 24 * 60 * 60 * 1000;

      if (lastPromptMs > 0 && (nowMs - lastPromptMs) < thirtyDaysMs) {
        return; // Within 30-day cool-down
      }

      final isAvailable = await _inAppReview.isAvailable();
      if (!isAvailable) {
        debugPrint('[InAppReviewService] InAppReview not available on this device/environment.');
        return;
      }

      // Record attempt before prompting to maintain cooldown even if dismissed
      await prefs.setInt(_prefLastPromptTime, nowMs);
      await prefs.setInt(_prefPromptCount, promptCount + 1);

      await _inAppReview.requestReview();
      debugPrint('[InAppReviewService] In-App Review dialog presented successfully.');
    } catch (e) {
      // Must NEVER crash or block the user
      debugPrint('[InAppReviewService] Handled silent fallback in checkAndRequestMilestoneReview: $e');
    }
  }

  /// Explicit user-initiated "Rate Us" action (e.g. from Settings or Help).
  static Future<void> openStoreListing() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefHasRated, true);

      final isAvailable = await _inAppReview.isAvailable();
      if (isAvailable) {
        await _inAppReview.openStoreListing();
        return;
      }
    } catch (e) {
      debugPrint('[InAppReviewService] Native store listing failed, falling back to URL launcher: $e');
    }

    // Fallback directly to browser / Play Store intent
    try {
      final uri = Uri.parse(_playStoreUrl);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('[InAppReviewService] URL fallback failed: $e');
    }
  }
}
