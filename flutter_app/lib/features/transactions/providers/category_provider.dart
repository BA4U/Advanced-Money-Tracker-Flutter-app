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
      .where('workspaceId', isEqualTo: workspaceId)
      .snapshots()
      .map((snapshot) {
        if (snapshot.docs.isEmpty) {
          // SAFE FALLBACK: Provide basic categories if none exist yet
          return [
            CategoryType(id: 'default_salary', name: 'Salary', color: '#10B981', transactionType: 'income', icon: 'money'),
            CategoryType(id: 'default_food', name: 'Food', color: '#EF4444', transactionType: 'expense', icon: 'pizza'),
            CategoryType(id: 'default_other', name: 'Other', color: '#64748B', transactionType: 'expense', icon: 'tag'),
          ];
        }
        return snapshot.docs
            .map((doc) => CategoryType.fromMap((doc.data() as Map<String, dynamic>?) ?? {}, doc.id))
            .toList();
      });
});
