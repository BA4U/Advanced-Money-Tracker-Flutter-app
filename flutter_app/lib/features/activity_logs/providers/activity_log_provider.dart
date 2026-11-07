import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../models/activity_log.dart';

final activityLogsProvider = StreamProvider.family<List<ActivityLog>, String>((ref, userId) {
  // EDGE CASE FIX: Wait for user sync
  final syncStatus = ref.watch(userSyncProvider);
  if (syncStatus.valueOrNull != true) return const Stream.empty();

  final firestore = ref.read(firestoreServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  
  // FIXED: Filter by workspaceId in the query to respect security rules and performance
  return firestore.logs
      .where('workspaceId', isEqualTo: activeWorkspaceId)
      .limit(100)
      .snapshots()
      .map((snapshot) {
        final logs = snapshot.docs
          .map((doc) => ActivityLog.fromMap((doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{}, doc.id))
          .toList();

        logs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        return logs;
      }).handleError((e) {
        return <ActivityLog>[];
      });
});
