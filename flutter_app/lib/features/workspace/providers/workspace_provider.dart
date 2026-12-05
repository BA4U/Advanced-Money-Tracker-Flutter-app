import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../models/workspace.dart';
import '../utils/workspace_naming.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../premium/providers/premium_provider.dart';
import '../../transactions/providers/category_provider.dart';

class WorkspaceState {
  final List<Workspace> workspaces;
  final List<WorkspaceInvite> pendingInvites;
  final String? activeWorkspaceId;
  final bool loading;

  WorkspaceState({
    this.workspaces = const [],
    this.pendingInvites = const [],
    this.activeWorkspaceId,
    this.loading = true,
  });

  Workspace? get activeWorkspace {
    if (activeWorkspaceId == null || workspaces.isEmpty) return null;
    try {
      return workspaces.firstWhere((w) => w.id == activeWorkspaceId);
    } catch (_) {
      return workspaces.first;
    }
  }

  WorkspaceState copyWith({
    List<Workspace>? workspaces,
    List<WorkspaceInvite>? pendingInvites,
    String? activeWorkspaceId,
    bool? loading,
  }) {
    return WorkspaceState(
      workspaces: workspaces ?? this.workspaces,
      pendingInvites: pendingInvites ?? this.pendingInvites,
      activeWorkspaceId: activeWorkspaceId ?? this.activeWorkspaceId,
      loading: loading ?? this.loading,
    );
  }
}

class WorkspaceNotifier extends StateNotifier<WorkspaceState> {
  final Ref ref;
  StreamSubscription? _pendingInvitesSub;

  WorkspaceNotifier(this.ref) : super(WorkspaceState()) {
    _init();
    
    // Cleanly isolate workspaces per user: when the authenticated user changes,
    // immediately clear the previous user's workspace state and switch to the new user.
    ref.listen(currentUserProvider, (prev, next) {
      if (prev?.uid != next?.uid) {
        state = WorkspaceState(
          loading: next != null,
          activeWorkspaceId: next?.uid,
        );
        if (next != null) {
          _loadWorkspaces(next.uid, next.email ?? '');
        }
      }
    });

    ref.listen(userSyncProvider, (prev, next) {
      final user = ref.read(currentUserProvider);
      if (user == null) return;
      // Try to load workspaces regardless of sync result.
      // If syncUserProfile failed (false), the profile may already exist from a
      // previous signup/login call (e.g. signup_screen calls syncUserProfile directly).
      // We still need to ensure the user has a workspace.
      if (next.valueOrNull == true || next.valueOrNull == false) {
        _loadWorkspaces(user.uid, user.email ?? '');
      }
    });
  }

  Future<void> _init() async {
    final syncReady = ref.read(userSyncProvider).valueOrNull ?? false;
    if (!syncReady) {
      // Still syncing profile, wait for the listener above
      return;
    }

    final user = ref.read(currentUserProvider);
    if (user == null) {
      state = WorkspaceState(loading: false);
      return;
    }

    _loadWorkspaces(user.uid, user.email ?? '');
  }

  Future<void> refresh() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    await _loadWorkspaces(user.uid, user.email ?? '');
  }

  Future<void> _loadWorkspaces(String userId, String email, {int attempt = 0}) async {
    state = state.copyWith(loading: true);
    final firestore = ref.read(firestoreServiceProvider);

    try {
      final userDoc = await firestore.userDoc(userId).get();
      final userData = userDoc.data() ?? {};
      final normalizedEmail = email.trim().toLowerCase();

      final workspaceIds = <String>{};
      
      // Always include personal workspace ID
      workspaceIds.add(userId);

      // 1. Owned workspaces from user doc
      if (userData['workspaces'] != null) {
        for (final id in userData['workspaces'] as List) {
          workspaceIds.add(id as String);
        }
      }

      // 1b. Accepted workspaces from user doc (fallback/redundancy)
      if (userData['acceptedWorkspaceInvites'] != null) {
        for (final id in userData['acceptedWorkspaceInvites'] as List) {
          workspaceIds.add(id as String);
        }
      }

      // 2. Query invitations (using the email from auth)
      if (normalizedEmail.isNotEmpty) {
        final invitesSnap = await firestore.db
            .collection('workspace_invites')
            .where('email', isEqualTo: normalizedEmail)
            .get();

        for (final doc in invitesSnap.docs) {
          final invite = WorkspaceInvite.fromMap(doc.data(), doc.id);
          if (invite.status == 'accepted') {
            workspaceIds.add(invite.workspaceId);
          }
        }
      }

      final loadedWorkspaces = <Workspace>[];
      final seenIds = <String>{};

      for (final id in workspaceIds) {
        if (seenIds.contains(id)) continue;
        try {
          final wsDoc = await firestore.workspaces.doc(id).get();
          if (wsDoc.exists) {
            final data = wsDoc.data();
            if (data != null) {
              loadedWorkspaces.add(Workspace.fromMap(data as Map<String, dynamic>, wsDoc.id));
              seenIds.add(id);
            }
          } else if (id == userId) {
            // Create personal workspace if it doesn't exist in Firestore but is the user's ID
            await _ensurePersonalWorkspace(userId, normalizedEmail, userData['displayName'], photoURL: userData['photoURL'] as String?);
            final newWsDoc = await firestore.workspaces.doc(id).get();
            if (newWsDoc.exists) {
              loadedWorkspaces.add(Workspace.fromMap(newWsDoc.data()! as Map<String, dynamic>, newWsDoc.id));
              seenIds.add(id);
            }
          }
        } catch (e) {
          // SAFE FALLBACK: If we can't load a specific workspace (e.g. permission denied)
          // we just skip it instead of letting the whole load fail.
          //
          // But only a real denial means "not yours any more". A transient
          // failure (cloud_firestore/unavailable or a timeout right after a
          // cold start on a slow network — seen on a real device 2026-11-13)
          // used to be skipped the same way, so a shared workspace silently
          // vanished from the switcher until the next app restart. Rethrow
          // those so the outer catch retries the whole load with backoff;
          // on the last attempt fall through and keep whatever did load.
          final isDenied = e is FirebaseException && e.code == 'permission-denied';
          if (!isDenied && attempt < 2) rethrow;
          debugPrint('Skipping inaccessible workspace $id: $e');
        }
      }

      // SAFETY NET: If no workspaces were loaded at all, create personal workspace
      if (loadedWorkspaces.isEmpty) {
        try {
          await _ensurePersonalWorkspace(userId, normalizedEmail, userData['displayName'], photoURL: userData['photoURL'] as String?);
          final newWsDoc = await firestore.workspaces.doc(userId).get();
          if (newWsDoc.exists) {
            loadedWorkspaces.add(Workspace.fromMap(newWsDoc.data()! as Map<String, dynamic>, newWsDoc.id));
            seenIds.add(userId);
          }
        } catch (e) {
          debugPrint('Error creating personal workspace safety net: $e');
        }

        // In-memory fallback if Firestore write/read failed (e.g. offline/unavailable)
        if (loadedWorkspaces.isEmpty) {
          loadedWorkspaces.add(Workspace(
            id: userId,
            name: personalWorkspaceName(
                displayName: userData['displayName'] as String?,
                email: normalizedEmail),
            ownerId: userId,
            members: {
              userId: WorkspaceMember(
                userId: userId,
                email: normalizedEmail,
                role: 'owner',
                joinedAt: DateTime.now().millisecondsSinceEpoch,
                status: 'accepted',
              ),
            },
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ));
          seenIds.add(userId);
        }
      }

      // Retry rather than committing an empty result — e.g. the safety net
      // above wrote the personal workspace but the immediate read-after-write
      // came back empty. Without this, a brand-new user could get stuck
      // permanently downgraded to viewer for the rest of the session.
      if (loadedWorkspaces.isEmpty && attempt < 2) {
        await Future.delayed(Duration(seconds: 1 << attempt));
        return _loadWorkspaces(userId, email, attempt: attempt + 1);
      }

      // Older accounts still have the hard-coded "Personal Workspace" name,
      // which makes invites read "join their Personal Workspace". Rename the
      // user's OWN workspace to "<Name> workspace" — only when it still has
      // the old default (a name the user chose is never touched). Entirely
      // best-effort: any failure leaves the old name and loading continues.
      try {
        final authName = ref.read(currentUserProvider)?.displayName;
        for (var i = 0; i < loadedWorkspaces.length; i++) {
          final ws = loadedWorkspaces[i];
          if (ws.id != userId || ws.ownerId != userId) continue;
          if (!isLegacyPersonalWorkspaceName(ws.name)) continue;
          final newName = personalWorkspaceName(
            displayName: (userData['displayName'] as String?) ?? authName,
            email: normalizedEmail,
          );
          loadedWorkspaces[i] = Workspace(
            id: ws.id,
            name: newName,
            ownerId: ws.ownerId,
            members: ws.members,
            createdAt: ws.createdAt,
            invitedByName: ws.invitedByName,
            icon: ws.icon,
          );
          // Persist so people you invite see the new name too. Owner may
          // update their workspace; a denial/offline is simply ignored.
          unawaited(firestore.workspaces
              .doc(userId)
              .update({'name': newName}).catchError((Object e) {
            debugPrint('Workspace rename not saved (non-fatal): $e');
          }));
        }
      } catch (e) {
        debugPrint('Workspace rename skipped (non-fatal): $e');
      }

      String? activeId = userData['lastActiveWorkspace'] as String?;

      if (activeId == null || !seenIds.contains(activeId)) {
        activeId = userId;
      }

      state = state.copyWith(
        workspaces: loadedWorkspaces,
        activeWorkspaceId: activeId,
        loading: false,
      );

      // Subscribe to real-time pending invites
      _subscribePendingInvites(normalizedEmail);
    } catch (e) {
      // Retry with backoff instead of giving up on the first transient
      // error (e.g. a network blip right after signup) — previously this
      // left `loading: false` with no workspace, permanently downgrading a
      // brand-new owner to viewer for the rest of the session with no way
      // to self-heal short of a manual refresh.
      if (attempt < 2) {
        debugPrint('Error in _loadWorkspaces (attempt $attempt), retrying: $e');
        await Future.delayed(Duration(seconds: 1 << attempt));
        return _loadWorkspaces(userId, email, attempt: attempt + 1);
      }
      debugPrint('Error in _loadWorkspaces (giving up after $attempt retries): $e');
      
      // Ensure the user always has their Personal Workspace available locally with owner rights
      final userWorkspaces = state.workspaces
          .where((w) => w.ownerId == userId || w.members.containsKey(userId))
          .toList();
      final fallbackWorkspaces = userWorkspaces.isNotEmpty
          ? userWorkspaces
          : [
              Workspace(
                id: userId,
                name: personalWorkspaceName(email: email),
                ownerId: userId,
                members: {
                  userId: WorkspaceMember(
                    userId: userId,
                    email: email,
                    role: 'owner',
                    joinedAt: DateTime.now().millisecondsSinceEpoch,
                    status: 'accepted',
                  ),
                },
                createdAt: DateTime.now().millisecondsSinceEpoch,
              ),
            ];

      state = state.copyWith(
        workspaces: fallbackWorkspaces,
        activeWorkspaceId: userId,
        loading: false,
      );
    }
  }

  void _subscribePendingInvites(String email) {
    if (email.isEmpty) return;
    _pendingInvitesSub?.cancel();
    final firestore = ref.read(firestoreServiceProvider);
    final normalized = email.trim().toLowerCase();
    _pendingInvitesSub = firestore.db
        .collection('workspace_invites')
        .where('email', isEqualTo: normalized)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .listen((snap) {
      final pending = snap.docs
          .map((doc) => WorkspaceInvite.fromMap(doc.data(), doc.id))
          .toList();
      pending.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      state = state.copyWith(pendingInvites: pending);
    }, onError: (e) {
      final msg = e.toString();
      if (msg.contains('index')) {
        debugPrint('Missing Firestore composite index for workspace_invites (email, status). '
            'Create it at: https://console.firebase.google.com/project/advanced-money-tracker/firestore/indexes');
      } else {
        debugPrint('Error listening to pending invites: $e');
      }
    });
  }

  @override
  void dispose() {
    _pendingInvitesSub?.cancel();
    super.dispose();
  }

  Future<void> _ensurePersonalWorkspace(String userId, String email, String? displayName, {String? photoURL}) async {
    final firestore = ref.read(firestoreServiceProvider);
    
    // Use part of email if displayName is 'User' or null
    String effectiveName = (displayName == null || displayName == 'User') 
        ? email.split('@')[0] 
        : displayName;
    // Capitalize first letter
    if (effectiveName.isNotEmpty) {
      effectiveName = effectiveName[0].toUpperCase() + effectiveName.substring(1);
    }

    await firestore.workspaces.doc(userId).set({
      'name': personalWorkspaceName(displayName: displayName, email: email),
      'ownerId': userId,
      'members': {
        userId: {
          'userId': userId,
          'email': email,
          'displayName': effectiveName,
          if (photoURL != null) 'photoURL': photoURL,
          'role': 'owner',
          'joinedAt': DateTime.now().millisecondsSinceEpoch,
          'status': 'accepted',
        }
      },
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
    await firestore.userDoc(userId).set({
      'workspaces': FieldValue.arrayUnion([userId]),
      'lastActiveWorkspace': userId,
    }, SetOptions(merge: true));
  }

  Future<void> switchWorkspace(String workspaceId) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    if (!state.workspaces.any((w) => w.id == workspaceId)) return;

    state = state.copyWith(activeWorkspaceId: workspaceId);
    
    final firestore = ref.read(firestoreServiceProvider);
    await firestore.userDoc(user.uid).set({
      'lastActiveWorkspace': workspaceId,
    }, SetOptions(merge: true));
  }

  Future<void> acceptInvitation(WorkspaceInvite invite) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final firestore = ref.read(firestoreServiceProvider);
    
    // EDGE CASE FIX: Verify workspace still exists before accepting
    final wsDoc = await firestore.workspaces.doc(invite.workspaceId).get();
    if (!wsDoc.exists) {
      // Cleanup the orphan invite
      await firestore.db.collection('workspace_invites').doc(invite.id).delete();
      throw Exception('This workspace no longer exists.');
    }

    final batch = firestore.db.batch();

    final joinedAt = DateTime.now().millisecondsSinceEpoch;
    final member = WorkspaceMember(
      userId: user.uid,
      email: user.email ?? '',
      displayName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
      photoURL: user.photoURL,
      invitedBy: invite.invitedBy,
      invitedByName: invite.invitedByName,
      inviteId: invite.id,
      role: invite.role,
      joinedAt: joinedAt,
      status: 'accepted',
      permissions: invite.permissions,
    );

    // 1. Add member to workspace
    batch.set(firestore.workspaces.doc(invite.workspaceId), {
      'members': {
        user.uid: member.toMap()
      }
    }, SetOptions(merge: true));

    // 2. Mark invite as accepted
    batch.set(firestore.db.collection('workspace_invites').doc(invite.id), {
      'status': 'accepted',
      'acceptedAt': joinedAt,
      'acceptedBy': user.uid,
    }, SetOptions(merge: true));

    // 3. Update user record
    batch.set(firestore.userDoc(user.uid), {
      'acceptedWorkspaceInvites': FieldValue.arrayUnion([invite.workspaceId]),
      'lastActiveWorkspace': invite.workspaceId,
    }, SetOptions(merge: true));

    await batch.commit();
    
    // Reload
    await _loadWorkspaces(user.uid, user.email ?? '');
  }

  Future<void> leaveWorkspace(String workspaceId) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final workspace = state.workspaces.firstWhere((w) => w.id == workspaceId);
    if (workspace.ownerId == user.uid) throw Exception('Owner cannot leave workspace');

    final firestore = ref.read(firestoreServiceProvider);
    
    // Remove from workspace members
    await firestore.workspaces.doc(workspaceId).update({
      'members.${user.uid}': FieldValue.delete(),
    });

    // Remove from user's accepted invites
    await firestore.userDoc(user.uid).update({
      'acceptedWorkspaceInvites': FieldValue.arrayRemove([workspaceId]),
      if (state.activeWorkspaceId == workspaceId) 'lastActiveWorkspace': user.uid,
    });

    // Reload
    await _loadWorkspaces(user.uid, user.email ?? '');
  }

  Future<void> removeMember(String workspaceId, String memberId) async {
    final firestore = ref.read(firestoreServiceProvider);
    
    // Get member info before deleting for the log
    final wsDoc = await firestore.workspaces.doc(workspaceId).get();
    final wsData = wsDoc.data() as Map<String, dynamic>?;
    final members = wsData?['members'] as Map<String, dynamic>?;
    final memberName = members?[memberId]?['displayName'] ?? members?[memberId]?['email'] ?? 'Member';

    // Only the workspace-side removal — NOT batched with a write to the
    // target member's own user doc. Firestore rules only let a user write
    // their own users/{uid} document (isOwner(userId) in firestore.rules),
    // so a batch that included cleaning up the target's own
    // acceptedWorkspaceInvites array would fail that rule and, since a
    // batch is atomic, take the whole removal down with it — which is
    // exactly the "you don't have permission" error reported, even though
    // the owner is fully authorized to remove a member from their own
    // workspace. That stray array entry is harmless: security rules
    // already deny the removed member read access to this workspace
    // (isMember fails once their entry is gone), so it's silently skipped
    // by the existing per-workspace try/catch in _loadWorkspaces(); it's
    // cleaned up for real if they ever explicitly leave a workspace
    // themselves via leaveWorkspace(), which writes to their own doc.
    await firestore.workspaces.doc(workspaceId).update({
      'members.$memberId': FieldValue.delete(),
    });
    
    final user = ref.read(currentUserProvider);
    if (user != null) {
      await firestore.recordLog(
        workspaceId: workspaceId,
        userId: user.uid,
        userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
        action: 'removed',
        entityType: 'member',
        entityName: memberName,
      );
      await _loadWorkspaces(user.uid, user.email ?? '');
    }
  }

  Future<void> updateMemberRole(String workspaceId, String memberId, String role) async {
    final firestore = ref.read(firestoreServiceProvider);
    
    // Get member info for the log
    final wsDoc = await firestore.workspaces.doc(workspaceId).get();
    final wsData = wsDoc.data() as Map<String, dynamic>?;
    final members = wsData?['members'] as Map<String, dynamic>?;
    final memberName = members?[memberId]?['displayName'] ?? members?[memberId]?['email'] ?? 'Member';

    // We preserve permissions if they exist, but update the role.
    // This allows granular permissions to survive a role transition (e.g. Admin -> Editor)
    await firestore.workspaces.doc(workspaceId).update({
      'members.$memberId.role': role,
    });
    
    final user = ref.read(currentUserProvider);
    if (user != null) {
      await firestore.recordLog(
        workspaceId: workspaceId,
        userId: user.uid,
        userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
        action: 'updated role',
        entityType: 'member',
        entityName: memberName,
        details: {'newRole': role},
      );
      await _loadWorkspaces(user.uid, user.email ?? '');
    }
  }

  Future<void> createWorkspace(String name, {String? icon}) async {
    final user = ref.read(currentUserProvider);
    if (user == null) throw Exception('User not logged in');

    // Premium Check
    final isPremium = ref.read(isPremiumProvider);
    if (!isPremium) {
      throw Exception('Upgrade to Savvy (Premium) to create multiple workspaces! Your current tier doesn\'t support this feature.');
    }

    // Workspace Limit Check (max 10)
    if (state.workspaces.length >= 10) {
      throw Exception('Maximum limit of 10 workspaces reached.');
    }

    final firestore = ref.read(firestoreServiceProvider);
    final docRef = firestore.workspaces.doc();
    final now = DateTime.now().millisecondsSinceEpoch;

    // Name Correction for owner
    String effectiveName = (user.displayName == null || user.displayName == 'User') 
        ? (user.email?.split('@')[0] ?? 'User') 
        : user.displayName!;
    if (effectiveName.isNotEmpty) {
      effectiveName = effectiveName[0].toUpperCase() + effectiveName.substring(1);
    }

    final workspace = {
      'name': name,
      'ownerId': user.uid,
      'members': {
        user.uid: {
          'userId': user.uid,
          'email': user.email ?? '',
          'displayName': effectiveName,
          if (user.photoURL != null) 'photoURL': user.photoURL,
          'role': 'owner',
          'joinedAt': now,
          'status': 'accepted',
        }
      },
      'createdAt': now,
      'totalBalance': 0.0,
      if (icon != null) 'icon': icon,
    };

    await docRef.set(workspace);
    
    // Initialize default categories for the new workspace
    await firestore.initializeDefaultCategories(docRef.id);

    // Ensure common workspace rules are followed: Add it to user's list and set as active
    await firestore.userDoc(user.uid).set({
      'workspaces': FieldValue.arrayUnion([docRef.id]),
      'lastActiveWorkspace': docRef.id,
    }, SetOptions(merge: true));

    // Force a fresh reload of categories to ensure the new ones are visible
    ref.invalidate(categoryTypesProvider);

    await firestore.recordLog(
      workspaceId: docRef.id,
      userId: user.uid,
      userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
      action: 'created',
      entityType: 'workspace',
      entityName: name,
    );

    await _loadWorkspaces(user.uid, user.email ?? '');
  }

  Future<void> renameWorkspace(String workspaceId, String newName) async {
    final firestore = ref.read(firestoreServiceProvider);
    await firestore.workspaces.doc(workspaceId).update({'name': newName});
    
    final user = ref.read(currentUserProvider);
    if (user != null) {
      await _loadWorkspaces(user.uid, user.email ?? '');
    }
  }

  Future<void> updateWorkspaceIcon(String workspaceId, String icon) async {
    final firestore = ref.read(firestoreServiceProvider);
    await firestore.workspaces.doc(workspaceId).update({'icon': icon});
    
    final user = ref.read(currentUserProvider);
    if (user != null) {
      await _loadWorkspaces(user.uid, user.email ?? '');
    }
  }

  Future<void> deleteWorkspace(String workspaceId) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    if (workspaceId == user.uid) {
      throw Exception('You cannot delete your Personal Workspace.');
    }

    if (state.workspaces.length <= 1) {
      throw Exception('You must have at least one workspace.');
    }

    final firestore = ref.read(firestoreServiceProvider);
    
    try {
      // 0. Get member info before deleting everything (to cleanup user docs later)
      final wsDoc = await firestore.workspaces.doc(workspaceId).get();
      final wsData = wsDoc.data() as Map<String, dynamic>?;

      // Only the owner may delete (firestore.rules). Check BEFORE touching any
      // data: an admin can delete the transactions but not the workspace doc,
      // which would wipe the data and then fail, leaving an empty shell.
      if (wsData == null) {
        throw Exception('This workspace no longer exists.');
      }
      if (wsData['ownerId'] != user.uid) {
        throw Exception('Only the workspace owner can delete this workspace.');
      }

      // 1. Delete associated data FIRST (Security rules require workspace doc to exist to verify membership)
      // Transactions
      final txs = await firestore.transactions.where('workspaceId', isEqualTo: workspaceId).get();
      for (var doc in txs.docs) {
        await doc.reference.delete();
      }

      // Goals
      final goals = await firestore.db.collection('goals').where('workspaceId', isEqualTo: workspaceId).get();
      for (var doc in goals.docs) {
        await doc.reference.delete();
      }

      // Loans
      final loans = await firestore.db.collection('loans').where('workspaceId', isEqualTo: workspaceId).get();
      for (var doc in loans.docs) {
        await doc.reference.delete();
      }

      // Recurring Transactions
      final recurring = await firestore.db.collection('recurring_transactions').where('workspaceId', isEqualTo: workspaceId).get();
      for (var doc in recurring.docs) {
        await doc.reference.delete();
      }

      // Categories (where workspaceId is the ID)
      final categories = await firestore.db.collection('categoryTypes').where('workspaceId', isEqualTo: workspaceId).get();
      for (var doc in categories.docs) {
        await doc.reference.delete();
      }

      // 2. Clean up all pending invites for this workspace
      final invitesSnap = await firestore.db
          .collection('workspace_invites')
          .where('workspaceId', isEqualTo: workspaceId)
          .get();
      
      final inviteBatch = firestore.db.batch();
      for (var doc in invitesSnap.docs) {
        inviteBatch.delete(doc.reference);
      }
      await inviteBatch.commit();

      // 3. Record log (Do this before deleting workspace doc)
      await firestore.recordLog(
        workspaceId: workspaceId,
        userId: user.uid,
        userName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
        action: 'deleted',
        entityType: 'workspace',
        entityName: 'Workspace',
      );

      // 4. Clean up the OWNER's own user record only. This used to batch a
      // write to every member's users/{uid} doc, but the rules only let a user
      // write their own doc, so with any other member present the whole batch
      // was denied — AFTER the data above was already deleted — and the
      // workspace doc was never removed. Other members' stale pointers are
      // harmless: _loadWorkspaces() skips workspaces that no longer exist.
      // Never let this housekeeping block the actual delete below.
      try {
        await firestore.userDoc(user.uid).set({
          'acceptedWorkspaceInvites': FieldValue.arrayRemove([workspaceId]),
          'workspaces': FieldValue.arrayRemove([workspaceId]),
          if (state.activeWorkspaceId == workspaceId) 'lastActiveWorkspace': user.uid,
        }, SetOptions(merge: true));
      } catch (e) {
        debugPrint('Workspace pointer cleanup failed (non-fatal): $e');
      }

      // 5. Delete the workspace document LAST
      await firestore.workspaces.doc(workspaceId).delete();
      
      await _loadWorkspaces(user.uid, user.email ?? '');
    } catch (e) {
      debugPrint('Error deleting workspace: $e');
      rethrow;
    }
  }
}

final workspaceProvider = StateNotifierProvider<WorkspaceNotifier, WorkspaceState>((ref) {
  return WorkspaceNotifier(ref);
});

final activeWorkspaceProvider = Provider<String?>((ref) {
  return ref.watch(workspaceProvider).activeWorkspaceId;
});

final currentWorkspaceProvider = Provider<Workspace?>((ref) {
  return ref.watch(workspaceProvider).activeWorkspace;
});
