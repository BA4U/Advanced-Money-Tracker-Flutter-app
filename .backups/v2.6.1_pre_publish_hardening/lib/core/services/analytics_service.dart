import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final analyticsServiceProvider = Provider<AnalyticsService>((ref) => AnalyticsService());

class AnalyticsService {
  final FirebaseAnalytics _analytics = FirebaseAnalytics.instance;

  FirebaseAnalyticsObserver get observer => FirebaseAnalyticsObserver(analytics: _analytics);

  Future<void> logAppOpen() async {
    await _analytics.logAppOpen();
  }

  Future<void> logLogin(String method) async {
    await _analytics.logLogin(loginMethod: method);
  }

  Future<void> logTransactionAdded(String category, double amount, String type) async {
    await _analytics.logEvent(
      name: 'add_transaction',
      parameters: {
        'category': category,
        'amount': amount,
        'type': type,
      },
    );
  }

  Future<void> logGoalCreated(String category, double targetAmount) async {
    await _analytics.logEvent(
      name: 'create_goal',
      parameters: {
        'category': category,
        'target_amount': targetAmount,
      },
    );
  }

  Future<void> setUserProperties(String userId, String? currency) async {
    await _analytics.setUserId(id: userId);
    if (currency != null) {
      await _analytics.setUserProperty(name: 'currency', value: currency);
    }
  }
}
