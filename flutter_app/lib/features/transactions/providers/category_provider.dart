import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../models/category_type.dart';

final categoryTypesProvider = StreamProvider<List<CategoryType>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value([]);

  final workspaceId = ref.watch(activeWorkspaceProvider) ?? user.uid;
  final firestore = ref.read(firestoreServiceProvider);

  return firestore.categoryTypes
      .where('workspaceId', isEqualTo: workspaceId)
      .snapshots()
      .map((snapshot) {
        if (snapshot.docs.isEmpty) {
          // AUTO-INITIALIZE: If user workspace has no categories yet, seed them in Firestore
          unawaited(firestore.initializeDefaultCategories(workspaceId));
          // Return full defaults immediately so UI never has missing categories
          return CategoryType.defaults(workspaceId);
        }
        final uniqueMap = <String, CategoryType>{};
        for (final doc in snapshot.docs) {
          final data = (doc.data() as Map<String, dynamic>?) ?? {};
          final cat = CategoryType.fromMap(data, doc.id);
          final key = '${cat.transactionType}_${cat.name.trim().toLowerCase()}';
          if (!uniqueMap.containsKey(key)) {
            uniqueMap[key] = cat;
          }
        }
        return uniqueMap.values.toList();
      }).handleError((e) {
        // Safe fallback on network or offline error: return defaults
        return CategoryType.defaults(workspaceId);
      });
});
