import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../models/category_type.dart';

final categoryTypesProvider = StreamProvider<List<CategoryType>>((ref) {
  // EDGE CASE FIX: Wait for user profile sync before querying categories
  final syncStatus = ref.watch(userSyncProvider);
  if (syncStatus.valueOrNull != true) return const Stream.empty();

  final user = ref.read(currentUserProvider);
  if (user == null) return Stream.value([]);

  final workspaceId = ref.watch(activeWorkspaceProvider) ?? user.uid;
  final firestore = ref.read(firestoreServiceProvider);

  return firestore.categoryTypes
      .where('userId', isEqualTo: workspaceId)
      .snapshots()
      .map((snapshot) => snapshot.docs
          .map((doc) => CategoryType.fromMap((doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{}, doc.id))
          .toList());
});
