import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/constants/firebase_constants.dart';
import '../models/permissions.dart';
import '../utils/rbac_helper.dart';

class DataService {
  DataService._();

  static Query userTransactions(
    FirestoreService firestore, {
    required String workspaceId,
    required WorkspacePermissionsV2 perms,
  }) {
    var query = firestore.db
        .collection(FirebaseConstants.transactionsCollection)
        .where('userId', isEqualTo: workspaceId);

    final historyDays = RbacHelper.transactionHistoryDays(perms);
    if (historyDays != null) {
      final cutoff =
          DateTime.now().subtract(Duration(days: historyDays));
      query = query.where('date',
          isGreaterThanOrEqualTo: cutoff.millisecondsSinceEpoch);
    }

    return query.orderBy('date', descending: true);
  }
}
