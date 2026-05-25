import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/constants/firebase_constants.dart';
import '../../workspace/models/workspace.dart';
import '../models/permissions.dart';
import '../services/email_service.dart';

final sendInviteV2Provider = Provider.autoDispose<
    Future<void> Function({
      required String workspaceId,
      required String workspaceName,
      required String targetEmail,
      required String role,
      required WorkspacePermissionsV2 permissions,
    })>((ref) {
  return (
      {required String workspaceId,
      required String workspaceName,
      required String targetEmail,
      required String role,
      required WorkspacePermissionsV2 permissions}) async {
    final user = ref.read(currentUserProvider);
    if (user == null) throw Exception('Not authenticated');

    final firestore = ref.read(firestoreServiceProvider);
    final normalizedEmail = targetEmail.trim().toLowerCase();

    await firestore.db
        .collection(FirebaseConstants.workspaceInvitesCollection)
        .add({
      'workspaceId': workspaceId,
      'workspaceName': workspaceName,
      'email': normalizedEmail,
      'role': role,
      'permissions': permissions.toMap(),
      'invitedBy': user.uid,
      'invitedByName':
          user.displayName ?? user.email?.split('@').first ?? 'User',
      'status': 'pending',
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });

    await _notifyInvitee(
      firestore: firestore,
      targetEmail: normalizedEmail,
      workspaceName: workspaceName,
      invitedByName:
          user.displayName ?? user.email?.split('@').first ?? 'User',
      workspaceId: workspaceId,
    );

    await firestore.recordLog(
      workspaceId: workspaceId,
      userId: user.uid,
      userName: user.displayName ?? user.email?.split('@').first ?? 'User',
      action: 'invited',
      entityType: 'member',
      entityName: normalizedEmail,
      details: {'role': role},
    );
  };
});

Future<void> _notifyInvitee({
  required FirestoreService firestore,
  required String targetEmail,
  required String workspaceName,
  required String invitedByName,
  required String workspaceId,
}) async {
  try {
    final userQuery = await firestore.db
        .collection(FirebaseConstants.usersCollection)
        .where('email', isEqualTo: targetEmail)
        .limit(1)
        .get();

    if (userQuery.docs.isEmpty) {
      await EmailService.sendInviteEmail(
        toEmail: targetEmail,
        inviterName: invitedByName,
        workspaceName: workspaceName,
      );
      return;
    }

    final targetUid = userQuery.docs.first.id;

    await firestore.db
        .collection(FirebaseConstants.notificationsCollection)
        .add({
      'userId': targetUid,
      'type': 'workspace_invite',
      'title': 'Workspace Invitation',
      'message': '$invitedByName invited you to "$workspaceName"',
      'link': '/workspace-invite/$workspaceId',
      'read': false,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
  } catch (_) {}
}

final declineInviteProvider = Provider.autoDispose<
    Future<void> Function({required WorkspaceInvite invite})>((ref) {
  return ({required WorkspaceInvite invite}) async {
    final firestore = ref.read(firestoreServiceProvider);
    final user = ref.read(currentUserProvider);
    if (invite.id == null) return;

    await firestore.db
        .collection(FirebaseConstants.workspaceInvitesCollection)
        .doc(invite.id)
        .update({
      'status': 'rejected',
      if (user != null) 'rejectedBy': user.uid,
    });

    if (invite.invitedBy.isNotEmpty) {
      await firestore.db
          .collection(FirebaseConstants.notificationsCollection)
          .add({
        'userId': invite.invitedBy,
        'type': 'invite_declined',
        'title': 'Invitation Declined',
        'message':
            '${user?.displayName ?? user?.email ?? "Someone"} declined your invitation to "${invite.workspaceName}"',
        'read': false,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });
    }
  };
});
