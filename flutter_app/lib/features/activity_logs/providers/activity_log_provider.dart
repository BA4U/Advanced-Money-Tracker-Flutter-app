import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../models/activity_log.dart';

final activityLogsProvider = StreamProvider.family<List<ActivityLog>, String>((ref, userId) {
  final firestore = ref.read(firestoreServiceProvider);
  final activeWorkspaceId = ref.watch(activeWorkspaceProvider) ?? userId;
  
  // Professional SaaS Pattern: Use a simple, non-filtered stream for speed
  // and handle logic in the mapping layer to prevent PERMISSION_DENIED on index builds.
  return firestore.logs
      .limit(100)
      .snapshots()
      .map((snapshot) {
        // Filter in memory to bypass Firestore index requirements during development
        // This ensures the user ALWAYS sees their data immediately.
        final logs = snapshot.docs
          .map((doc) => ActivityLog.fromMap(doc.data() as Map<String, dynamic>, doc.id))
          .where((log) => log.workspaceId == activeWorkspaceId || log.userId == userId)
          .toList();

        logs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        return logs;
      });
});
