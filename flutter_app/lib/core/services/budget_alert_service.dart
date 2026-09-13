import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../constants/firebase_constants.dart';

final budgetAlertServiceProvider = Provider<BudgetAlertService>((ref) => BudgetAlertService());

class BudgetAlertService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<void> checkTransactionBudget({
    required String userId,
    required Map<String, dynamic> txData,
  }) async {
    try {
    if (txData['type'] != 'expense') return;

    final categoryName = txData['category'] as String?;
    if (categoryName == null || categoryName.isEmpty) return;

    // Categories and transactions are scoped by workspaceId, not userId —
    // for a personal workspace the two happen to be equal, which is why
    // this silently worked for solo users but never matched anything for a
    // transaction recorded in a shared/family workspace (workspaceId !=
    // the acting user's own uid). `userId` is still what we use to read
    // *this* user's own "Smart Budget Alerts" toggle and to address the
    // alert notification, since that preference and inbox are per-user.
    final workspaceId = txData['workspaceId'] as String? ?? userId;

    final userSnap = await _db.collection(FirebaseConstants.usersCollection).doc(userId).get();
    final userData = (userSnap.data() as Map<String, dynamic>?) ?? {};
    if (userData['budgetAlerts'] != true) return;

    final categoryQuery = await _db
        .collection(FirebaseConstants.categoryTypesCollection)
        .where('workspaceId', isEqualTo: workspaceId)
        .where('name', isEqualTo: categoryName)
        .where('transactionType', isEqualTo: 'expense')
        .get();

    if (categoryQuery.docs.isEmpty) return;

    final budgetLimit = ((categoryQuery.docs.first.data() as Map<String, dynamic>)['budgetLimit'] as num?)?.toDouble() ?? 0.0;
    if (budgetLimit <= 0) return;

    final now = DateTime.now();
    final startOfMonth = DateTime(now.year, now.month, 1);
    final startOfMonthMillis = startOfMonth.millisecondsSinceEpoch;

    final txQuery = await _db
        .collection(FirebaseConstants.transactionsCollection)
        .where('workspaceId', isEqualTo: workspaceId)
        .where('type', isEqualTo: 'expense')
        .get();

    double totalSpent = 0;
    for (final doc in txQuery.docs) {
      final data = doc.data() as Map<String, dynamic>;
      final date = (data['date'] as num?)?.toInt() ?? 0;
      final cat = data['category'] as String? ?? '';
      if (cat == categoryName && date >= startOfMonthMillis) {
        totalSpent += (data['amount'] as num?)?.toDouble() ?? 0.0;
      }
    }

    final usagePercent = (totalSpent / budgetLimit) * 100;

    int lastLevel = 0;
    final notifiedQuery = await _db
        .collection(FirebaseConstants.notificationsCollection)
        .where('userId', isEqualTo: userId)
        .where('type', isEqualTo: 'budget_alert')
        .get();

    for (final doc in notifiedQuery.docs) {
      final data = doc.data() as Map<String, dynamic>;
      if (data['category'] == categoryName) {
        final level = (data['level'] as num?)?.toInt() ?? 0;
        if (level > lastLevel) lastLevel = level;
      }
    }

    if (usagePercent >= 100 && lastLevel < 100) {
      const title = 'Budget Exhausted';
      final body = 'You\'ve used your full $categoryName budget this month. Try to minimize further spending.';
      // Delivery is handled by the onNotificationCreated Cloud Function
      // (FCM), triggered by the write below — do not also show a local
      // notification here, or every alert double-fires on a foregrounded
      // device.
      await _recordAlert(userId, categoryName, 100, title: '$title: $categoryName', message: body);
    } else if (usagePercent >= 80 && lastLevel < 80) {
      const title = 'Budget Warning';
      final body = 'You\'ve used ${usagePercent.round()}% of your $categoryName budget.';
      await _recordAlert(userId, categoryName, 80, title: '$title: $categoryName', message: body);
    }
    } catch (e) {
      debugPrint('Budget alert error: $e');
    }
  }

  Future<void> _recordAlert(String userId, String categoryName, int level, {required String title, required String message}) async {
    await _db.collection(FirebaseConstants.notificationsCollection).add({
      'userId': userId,
      'category': categoryName,
      'type': 'budget_alert',
      'level': level,
      // Without these, the onNotificationCreated Cloud Function's
      // `if (!userId || !body) return;` guard silently dropped every
      // budget alert — they only ever reached the device that triggered
      // them, in the same app session, never as a real cross-device push.
      'title': title,
      'message': message,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }
}
