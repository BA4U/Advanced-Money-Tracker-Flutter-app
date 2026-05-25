import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../models/activity_log.dart';

final activityLogsProvider = StreamProvider.family<List<ActivityLog>, String>((ref, userId) {
  final firestore = ref.read(firestoreServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  
  return firestore.logs
      .where('workspaceId', isEqualTo: activeWorkspaceId)
      .limit(100)
      .snapshots()
      .map((snapshot) {
        final logs = snapshot.docs
          .map((doc) => ActivityLog.fromMap(doc.data() as Map<String, dynamic>, doc.id))
          .toList();
        // Sort client-side to avoid index requirements
        logs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        return logs;
      });
});
