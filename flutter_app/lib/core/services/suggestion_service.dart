import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../utils/formatters.dart';

final suggestionServiceProvider = Provider((ref) => SuggestionService());

class SuggestionService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Stream<Map<String, dynamic>> get configStream => 
    _db.collection('system_config').doc('suggestions').snapshots().map((doc) => doc.data() ?? {}).handleError((e) {
      debugPrint('Suggestion config stream error (handled): $e');
      return <String, dynamic>{};
    });

  String getGoalSuggestion({
    required Map<String, dynamic> config,
    required String tier,
    required double monthlyRequired,
    required double impact,
    required String goalName,
    required double userBalance,
  }) {
    final templates = config['goal_shortfall'] ?? {};
    final isPremium = tier == 'premium' || tier == 'pro';
    
    // Logic: If balance is high, suggest achieving sooner
    if (userBalance > 10000 && isPremium) {
      return "AI Suggests: You have ${Formatters.compactCurrency(userBalance)} available. Consider a lump-sum boost to reach '$goalName' 4 months earlier!";
    }

    if (isPremium) {
      String template = templates['premium'] ?? "AI Suggests: Save ${Formatters.compactCurrency(monthlyRequired)} this month to avoid a ${Formatters.compactCurrency(impact)} hike next month. See what AI suggests for you.";
      return template.replaceAll('\${amount}', Formatters.compactCurrency(monthlyRequired)).replaceAll('\${impact}', Formatters.compactCurrency(impact));
    }

    return templates['free'] ?? "If you miss saving this month, your monthly requirement will increase. See what AI suggests for you.";
  }

  String getOverdueGoalSuggestion({
    required String tier,
    required double remaining,
    required String goalName,
  }) {
    final isPremium = tier == 'premium' || tier == 'pro';
    if (isPremium) {
      return "AI Suggests: '$goalName' passed its target date with ${Formatters.compactCurrency(remaining)} still to go. Tap for a new realistic timeline and catch-up plan.";
    }
    return "This goal's target date has passed with ${Formatters.compactCurrency(remaining)} still to go. Update the deadline or add funds to get back on track.";
  }

  String getLoanSuggestion({
    required Map<String, dynamic> config,
    required String tier,
    required double impact,
    required double projectedBalance,
  }) {
    final templates = config['loan_risk'] ?? {};
    final isPremium = tier == 'premium' || tier == 'pro';

    if (isPremium) {
      return templates['premium'] ?? "AI Suggests: Missing this payment adds ${Formatters.compactCurrency(impact)} in penalties. Pay now to keep your debt at ${Formatters.compactCurrency(projectedBalance - impact)} and protect your credit score. Tap to see more.";
    }

    return templates['free'] ?? "Late payments lead to interest hikes and penalty fees. Tap to see how AI suggests to manage this debt.";
  }
}
