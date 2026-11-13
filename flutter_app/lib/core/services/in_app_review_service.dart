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

  // ── Timing rules (2026-11-13) ─────────────────────────────────────────────
  // Google Play policy: the rating prompt must NOT be preceded by a question
  // such as "Do you like the app?", and unhappy users must not be steered
  // away from the store. So the two things below are deliberately separate
  // and never chained:
  //   1. recordHappyMoment()  -> Google's own rating card, shown directly,
  //      only right after something good happened for the user.
  //   2. shouldAskForFeedback() -> a private "how can we improve?" card at a
  //      neutral moment. It never leads to the store.
  static const String _prefFirstUse = 'in_app_review_first_use_ms';
  static const String _prefOpenCount = 'in_app_review_open_count';
  static const String _prefFeedbackLast = 'feedback_prompt_last_ms';
  static const String _prefFeedbackCount = 'feedback_prompt_count';
  static const int _dayMs = 24 * 60 * 60 * 1000;

  /// Transaction counts that count as a "nice, this is working for me" moment.
  static const Set<int> _transactionMilestones = {5, 25, 100, 250, 500};

  static final Set<String> _goalsSeenThisSession = <String>{};

  /// Call once per app open (dashboard shown). Tracks how long and how often
  /// the app has been used, which gates both prompts.
  static Future<void> noteAppOpen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!prefs.containsKey(_prefFirstUse)) {
        await prefs.setInt(_prefFirstUse, DateTime.now().millisecondsSinceEpoch);
      }
      await prefs.setInt(_prefOpenCount, (prefs.getInt(_prefOpenCount) ?? 0) + 1);
    } catch (_) {}
  }

  /// Kept for existing callers: asks only when [transactionCount] is exactly
  /// one of the milestone counts, or [isMilestoneAchieved] is set.
  static Future<void> checkAndRequestMilestoneReview({
    required int transactionCount,
    bool isMilestoneAchieved = false,
  }) async {
    if (!isMilestoneAchieved && !_transactionMilestones.contains(transactionCount)) {
      return;
    }
    await recordHappyMoment('transactions_$transactionCount');
  }

  /// A savings goal reached 100%. Fires at most once per goal, ever.
  static Future<void> goalReached(String goalId) async {
    if (goalId.isEmpty || !_goalsSeenThisSession.add(goalId)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'goal_celebrated_$goalId';
      if (prefs.getBool(key) == true) return;
      await prefs.setBool(key, true);
    } catch (_) {
      return;
    }
    await recordHappyMoment('goal_reached');
  }

  /// Something good just happened for the user. Shows Google's rating card
  /// directly if — and only if — every timing rule allows it.
  static Future<void> recordHappyMoment(String reason) async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_prefHasRated) ?? false) return;

      final promptCount = prefs.getInt(_prefPromptCount) ?? 0;
      if (promptCount >= 3) return; // Cap at 3 lifetime prompts

      final nowMs = DateTime.now().millisecondsSinceEpoch;

      // Not in the first two days: the user has not formed an opinion yet.
      final firstUse = prefs.getInt(_prefFirstUse) ?? nowMs;
      if (!prefs.containsKey(_prefFirstUse)) {
        await prefs.setInt(_prefFirstUse, nowMs);
      }
      if (nowMs - firstUse < 2 * _dayMs) return;

      final lastPromptMs = prefs.getInt(_prefLastPromptTime) ?? 0;
      if (lastPromptMs > 0 && (nowMs - lastPromptMs) < 30 * _dayMs) {
        return; // Within 30-day cool-down
      }

      // Never right after we asked for private feedback.
      final lastFeedbackMs = prefs.getInt(_prefFeedbackLast) ?? 0;
      if (lastFeedbackMs > 0 && (nowMs - lastFeedbackMs) < 7 * _dayMs) return;

      final isAvailable = await _inAppReview.isAvailable();
      if (!isAvailable) {
        debugPrint('[InAppReviewService] InAppReview not available on this device/environment.');
        return;
      }

      // Record attempt before prompting to maintain cooldown even if dismissed
      await prefs.setInt(_prefLastPromptTime, nowMs);
      await prefs.setInt(_prefPromptCount, promptCount + 1);

      // Let the success UI (snackbar, animation) land first.
      await Future.delayed(const Duration(milliseconds: 1500));
      await _inAppReview.requestReview();
      debugPrint('[InAppReviewService] Review card requested after: $reason');
    } catch (e) {
      // Must NEVER crash or block the user
      debugPrint('[InAppReviewService] Handled silent fallback in recordHappyMoment: $e');
    }
  }

  /// Whether to show the private "how can we improve?" card now. Neutral
  /// moment only: a week of use, a handful of opens, at most twice ever,
  /// 90 days apart, and never within a week of the rating card.
  static Future<bool> shouldAskForFeedback() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final firstUse = prefs.getInt(_prefFirstUse);
      if (firstUse == null || nowMs - firstUse < 7 * _dayMs) return false;
      if ((prefs.getInt(_prefOpenCount) ?? 0) < 8) return false;
      if ((prefs.getInt(_prefFeedbackCount) ?? 0) >= 2) return false;
      final last = prefs.getInt(_prefFeedbackLast) ?? 0;
      if (last > 0 && nowMs - last < 90 * _dayMs) return false;
      final lastReview = prefs.getInt(_prefLastPromptTime) ?? 0;
      if (lastReview > 0 && nowMs - lastReview < 7 * _dayMs) return false;
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markFeedbackAsked() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefFeedbackLast, DateTime.now().millisecondsSinceEpoch);
      await prefs.setInt(_prefFeedbackCount, (prefs.getInt(_prefFeedbackCount) ?? 0) + 1);
    } catch (_) {}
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
