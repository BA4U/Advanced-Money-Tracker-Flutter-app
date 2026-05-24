import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/firestore_service.dart';
import '../models/workspace.dart';

final workspaceProvider = FutureProvider.family<List<Workspace>, String>((ref, userId) async {
  final firestore = ref.read(firestoreServiceProvider);

  // Load user's workspaces
  final userDoc = await firestore.userDoc(userId).get();
  final userData = userDoc.data() ?? {};

  final workspaceIds = <String>[];
  final userWorkspaces = userData['workspaces'] as List<dynamic>? ?? [];
  for (final w in userWorkspaces) {
    if (w is String) workspaceIds.add(w);
  }

  if (workspaceIds.isEmpty) {
    // Create personal workspace
    await firestore.workspaces.doc(userId).set({
      'name': 'Personal Workspace',
      'ownerId': userId,
      'members': {
        userId: {
          'userId': userId,
          'email': userData['email'] ?? '',
          'displayName': userData['displayName'] ?? 'User',
          'role': 'owner',
          'joinedAt': DateTime.now().millisecondsSinceEpoch,
        }
      },
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
    workspaceIds.add(userId);
  }

  final workspaces = <Workspace>[];
  for (final id in workspaceIds) {
    final doc = await firestore.workspaces.doc(id).get();
    if (doc.exists) {
      workspaces.add(Workspace.fromMap(doc.data()! as Map<String, dynamic>, doc.id));
    }
  }

  return workspaces;
});

final activeWorkspaceProvider = StateProvider<String?>((ref) => null);
