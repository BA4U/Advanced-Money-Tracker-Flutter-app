import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../models/permissions.dart';

final updateMemberPermissionsProvider = Provider.autoDispose<
    Future<void> Function({
      required String workspaceId,
      required String memberId,
      required WorkspacePermissionsV2 permissions,
    })>((ref) {
  return (
      {required String workspaceId,
      required String memberId,
      required WorkspacePermissionsV2 permissions}) async {
    final firestore = ref.read(firestoreServiceProvider);
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    await firestore.workspaces.doc(workspaceId).update({
      'members.$memberId.permissions': permissions.toMap(),
    });

    final wsDoc = await firestore.workspaces.doc(workspaceId).get();
    final wsData = wsDoc.data() as Map<String, dynamic>?;
    final members = wsData?['members'] as Map<String, dynamic>?;
    final memberName =
        members?[memberId]?['displayName'] ?? members?[memberId]?['email'] ?? 'Member';

    await firestore.recordLog(
      workspaceId: workspaceId,
      userId: user.uid,
      userName: user.displayName ?? user.email?.split('@').first ?? 'User',
      action: 'updated permissions',
      entityType: 'member',
      entityName: memberName,
    );
  };
});

final updateMemberRoleProvider = Provider.autoDispose<
    Future<void> Function({
      required String workspaceId,
      required String memberId,
      required String newRole,
    })>((ref) {
  return (
      {required String workspaceId,
      required String memberId,
      required String newRole}) async {
    final firestore = ref.read(firestoreServiceProvider);
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    await firestore.workspaces.doc(workspaceId).update({
      'members.$memberId.role': newRole,
      'members.$memberId.permissions': FieldValue.delete(),
    });

    final wsDoc = await firestore.workspaces.doc(workspaceId).get();
    final wsData = wsDoc.data() as Map<String, dynamic>?;
    final members = wsData?['members'] as Map<String, dynamic>?;
    final memberName =
        members?[memberId]?['displayName'] ?? members?[memberId]?['email'] ?? 'Member';

    await firestore.recordLog(
      workspaceId: workspaceId,
      userId: user.uid,
      userName: user.displayName ?? user.email?.split('@').first ?? 'User',
      action: 'updated role',
      entityType: 'member',
      entityName: memberName,
      details: {'newRole': newRole},
    );
  };
});
