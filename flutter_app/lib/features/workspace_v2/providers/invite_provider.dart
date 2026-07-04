import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/constants/firebase_constants.dart';
import '../../workspace/models/workspace.dart';
import '../models/permissions.dart';
import '../services/email_service.dart';
import '../services/fcm_sender.dart';
import '../../premium/providers/premium_provider.dart';

/// In-memory rate limiter: max 5 invites per 60s per workspace
final _inviteRateBuckets = <String, List<int>>{};

void _checkInviteRateLimit(String workspaceId) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final cutoff = now - 60000;
  final bucket = _inviteRateBuckets.putIfAbsent(workspaceId, () => []);
  bucket.removeWhere((ts) => ts < cutoff);
  if (bucket.length >= 5) {
    throw Exception('Too many invites sent. Please wait a moment before sending more.');
  }
  bucket.add(now);
}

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

    // Server-side self-invite guard (enforced here, not just in the UI).
    if (user.email != null && normalizedEmail == user.email!.trim().toLowerCase()) {
      throw Exception('You cannot invite yourself to your own workspace.');
    }

    _checkInviteRateLimit(workspaceId);

    // 1. Check if a pending invite already exists
    // NOTE: This query requires a composite index (workspaceId, email, status).
    // If it fails due to missing index, we catch and log but proceed to avoid blocking.
    try {
      final pendingInvites = await firestore.db
          .collection(FirebaseConstants.workspaceInvitesCollection)
          .where('workspaceId', isEqualTo: workspaceId)
          .where('email', isEqualTo: normalizedEmail)
          .where('status', isEqualTo: 'pending')
          .limit(1)
          .get();

      if (pendingInvites.docs.isNotEmpty) {
        throw Exception('An invitation is already pending for this email.');
      }
    } catch (e) {
      if (e.toString().contains('index')) {
        debugPrint('Firestore Warning: Missing index for workspace_invites query. Skipping duplicate check.');
      } else if (e.toString().contains('permission-denied')) {
        // Fallback for strict rules: proceed and let the creation fail if actually unauthorized
        debugPrint('Firestore Warning: Permission denied on duplicate check. Proceeding anyway.');
      } else {
        rethrow;
      }
    }

    // 2. Check if the user is already a member
    // We get this from the local state or fetch the workspace doc again
    final workspaceDoc = await firestore.db
        .collection(FirebaseConstants.workspacesCollection)
        .doc(workspaceId)
        .get();
    
    final members = workspaceDoc.data()?['members'] as Map<String, dynamic>?;
    if (members != null) {
      bool alreadyMember = members.values.any((m) => 
        (m as Map<String, dynamic>)['email']?.toString().toLowerCase() == normalizedEmail
      );
      if (alreadyMember) {
        throw Exception('This user is already a member of the workspace.');
      }
    }

    // 2a. Verify the invitee already has an account BEFORE creating any invite doc.
    // Prevents a false "sent successfully" (and a phantom pending invite) for an
    // email that isn't registered in the app.
    try {
      final userQuery = await firestore.db
          .collection(FirebaseConstants.usersCollection)
          .where('email', isEqualTo: normalizedEmail)
          .limit(1)
          .get();

      if (userQuery.docs.isEmpty) {
        throw Exception(
          'No Advanced Money Tracker account is registered with "$normalizedEmail". '
          'Please double-check the email — the person must sign up in the app first.',
        );
      }
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('index') || msg.contains('permission-denied')) {
        // Only ignore genuine infra issues; the "no account" error must surface.
        debugPrint('User lookup skipped (non-blocking infra issue): $e');
      } else {
        rethrow;
      }
    }

    // 2b. Daily invite limit for Premium users (max 5/day to save EmailJS credits)
    final isPremium = ref.read(isPremiumProvider);
    final isPro = ref.read(isProProvider);
    if (isPremium && !isPro) {
      final wsData = workspaceDoc.data() ?? {};
      final today = DateTime.now().toIso8601String().split('T')[0];
      final inviteDate = wsData['dailyInviteDate'] as String? ?? '';
      int dailyCount = wsData['dailyInviteCount'] as int? ?? 0;

      if (inviteDate != today) {
        dailyCount = 0;
        await firestore.workspaces.doc(workspaceId).set({
          'dailyInviteCount': 1,
          'dailyInviteDate': today,
        }, SetOptions(merge: true));
      } else if (dailyCount >= 5) {
        throw Exception('Daily invite limit reached (max 5/day). Try again tomorrow.');
      } else {
        await firestore.workspaces.doc(workspaceId).update({
          'dailyInviteCount': FieldValue.increment(1),
        });
      }
    }

    // 3. Create the invitation document
    final docRef = await firestore.db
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

    try {
      final displayRole = role[0].toUpperCase() + role.substring(1);
      await _notifyInvitee(
        firestore: firestore,
        targetEmail: normalizedEmail,
        workspaceName: workspaceName,
        invitedByName:
            user.displayName ?? user.email?.split('@').first ?? 'User',
        workspaceId: workspaceId,
        inviteId: docRef.id,
        role: displayRole,
      );
    } catch (e) {
      // Email/notification failure is non-critical — the cloud function
      // onInviteCreated will send the email server-side. The invite
      // document stays so the link works when the user clicks it.
      debugPrint('Invite notification failed (non-critical): $e');
    }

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
  required String inviteId,
  required String role,
}) async {
  // Step 1: Send email
  await EmailService.sendInviteEmail(
    toEmail: targetEmail,
    inviterName: invitedByName,
    workspaceName: workspaceName,
    role: role,
    inviteId: inviteId,
    workspaceId: workspaceId,
  );

  // Mark email as sent so the cloud function doesn't send a duplicate
  unawaited(firestore.db
      .collection(FirebaseConstants.workspaceInvitesCollection)
      .doc(inviteId)
      .update({'emailSent': true})
      .catchError((_) {}));

  // Step 2: Look up registered user for in-app notification + FCM push
  // (non-critical — failures here won't rollback the invite)
  try {
    final userQuery = await firestore.db
        .collection(FirebaseConstants.usersCollection)
        .where('email', isEqualTo: targetEmail)
        .limit(1)
        .get();

    if (userQuery.docs.isEmpty) return;

    final targetUid = userQuery.docs.first.id;

    // Create in-app notification (appears in notification bell + screen)
    await firestore.db
        .collection(FirebaseConstants.notificationsCollection)
        .add({
      'userId': targetUid,
      'type': 'workspace_invite',
      'title': 'Workspace Invitation',
      'message': '$invitedByName invited you to "$workspaceName"',
      'link': '/invite?id=$inviteId',
      'inviteId': inviteId,
      'workspaceId': workspaceId,
      'read': false,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });

    // Step 3: Send FCM push notification (non-critical)
    try {
      final userDoc = await firestore.db
          .collection(FirebaseConstants.usersCollection)
          .doc(targetUid)
          .get();
      final fcmTokens = userDoc.data()?['fcmTokens'] as List<dynamic>?;
      if (fcmTokens != null && fcmTokens.isNotEmpty) {
        await FcmSender.sendToMultipleTokens(
          tokens: fcmTokens.cast<String>(),
          title: 'Workspace Invitation',
          body: '$invitedByName invited you to "$workspaceName"',
          data: {
            'type': 'workspace_invite',
            'route': '/notifications',
            'workspaceId': workspaceId,
            'inviteId': inviteId,
          },
        );
      }
    } catch (e) {
      debugPrint('FCM push failed (non-critical): $e');
    }
  } catch (e) {
    debugPrint('In-app notification creation failed (non-critical): $e');
  }
}

/// Stream of pending invitations sent FROM a workspace (for owner/admin view).
final workspaceSentInvitesProvider =
    StreamProvider.family<List<WorkspaceInvite>, String>((ref, workspaceId) {
  final db = ref.watch(firestoreServiceProvider).db;
  return db
      .collection(FirebaseConstants.workspaceInvitesCollection)
      .where('workspaceId', isEqualTo: workspaceId)
      .where('status', isEqualTo: 'pending')
      .snapshots()
      .map((snap) {
    final invites = snap.docs
        .map((doc) =>
            WorkspaceInvite.fromMap(doc.data(), doc.id))
        .toList();
    invites.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return invites;
  });
});

/// Cancel (revoke) a pending invitation by its document ID.
final cancelInviteProvider =
    Provider.autoDispose<Future<void> Function({required String inviteId})>((ref) {
  return ({required String inviteId}) async {
    final firestore = ref.read(firestoreServiceProvider);
    await firestore.db
        .collection(FirebaseConstants.workspaceInvitesCollection)
        .doc(inviteId)
        .update({'status': 'cancelled'});
  };
});

/// Change the role on a pending invite before acceptance.
final changeInviteRoleProvider =
    Provider.autoDispose<Future<void> Function({required String inviteId, required String role})>((ref) {
  return ({required String inviteId, required String role}) async {
    final firestore = ref.read(firestoreServiceProvider);
    await firestore.db
        .collection(FirebaseConstants.workspaceInvitesCollection)
        .doc(inviteId)
        .update({'role': role});
  };
});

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

/// Stream of pending invitations sent TO the current user.
final userPendingInvitesProvider =
    StreamProvider.autoDispose<List<WorkspaceInvite>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null || user.email == null) return Stream.value([]);
  
  final db = ref.watch(firestoreServiceProvider).db;
  final normalizedEmail = user.email!.trim().toLowerCase();

  return db
      .collection(FirebaseConstants.workspaceInvitesCollection)
      .where('email', isEqualTo: normalizedEmail)
      .where('status', isEqualTo: 'pending')
      .snapshots()
      .map((snap) {
    final invites = snap.docs
        .map((doc) => WorkspaceInvite.fromMap(doc.data(), doc.id))
        .toList();
    invites.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return invites;
  });
});

final acceptInviteProvider = Provider.autoDispose<
    Future<void> Function({required WorkspaceInvite invite})>((ref) {
  return ({required WorkspaceInvite invite}) async {
    final firestore = ref.read(firestoreServiceProvider);
    final user = ref.read(currentUserProvider);
    if (invite.id == null) throw Exception('Invalid invitation');
    if (user == null) throw Exception('Not authenticated');

    // Check workspace still exists before accepting
    final wsDoc = await firestore.db
        .collection(FirebaseConstants.workspacesCollection)
        .doc(invite.workspaceId)
        .get();
    if (!wsDoc.exists) {
      await firestore.db
          .collection(FirebaseConstants.workspaceInvitesCollection)
          .doc(invite.id)
          .delete();
      throw Exception('This workspace no longer exists.');
    }

    final joinedAt = DateTime.now().millisecondsSinceEpoch;
    final batch = firestore.db.batch();

    // 1. Update invite status
    final inviteRef = firestore.db
        .collection(FirebaseConstants.workspaceInvitesCollection)
        .doc(invite.id);
    batch.update(inviteRef, {
      'status': 'accepted',
      'acceptedAt': joinedAt,
      'acceptedBy': user.uid,
    });

    // 2. Add user to workspace members
    final workspaceRef = firestore.db
        .collection(FirebaseConstants.workspacesCollection)
        .doc(invite.workspaceId);
    
    // We add the user to the members map with their details
    final memberData = {
      'userId': user.uid,
      'role': invite.role,
      'email': user.email,
      'joinedAt': joinedAt,
      'status': 'accepted',
      'invitedBy': invite.invitedBy,
      'invitedByName': invite.invitedByName,
      'inviteId': invite.id,
      if (invite.permissions != null) 'permissions': invite.permissions!.toMap(),
    };
    if (user.displayName != null) {
      memberData['displayName'] = user.displayName;
    }

    batch.set(workspaceRef, {
      'members': {
        user.uid: memberData
      }
    }, SetOptions(merge: true));

    // 3. Update user record
    final userRef = firestore.db
        .collection(FirebaseConstants.usersCollection)
        .doc(user.uid);
    batch.set(userRef, {
      'acceptedWorkspaceInvites': FieldValue.arrayUnion([invite.workspaceId]),
      'lastActiveWorkspace': invite.workspaceId,
    }, SetOptions(merge: true));

    // 4. Notify the inviter
    if (invite.invitedBy.isNotEmpty) {
      final notifRef = firestore.db.collection(FirebaseConstants.notificationsCollection).doc();
      batch.set(notifRef, {
        'userId': invite.invitedBy,
        'type': 'invite_accepted',
        'title': 'Invitation Accepted',
        'message': '${user.displayName ?? user.email ?? "Someone"} joined "${invite.workspaceName}"',
        'read': false,
        'createdAt': joinedAt,
      });
    }

    await batch.commit();
  };
});
