import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/workspace.dart';
import '../models/invitation.dart';

class WorkspaceService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Create a new workspace
  Future<Workspace?> createWorkspace(String name) async {
    try {
      final user = _auth.currentUser;
      if (user == null) return null;

      final docRef = _db.collection('workspaces').doc();
      final workspace = Workspace(
        workspaceId: docRef.id,
        name: name,
        ownerId: user.uid,
        members: {user.uid: 'Owner'}, // Creator is the Owner
        memberIds: [user.uid],
        createdAt: DateTime.now(),
      );

      await docRef.set(workspace.toMap());
      return workspace;
    } catch (e) {
      print('Error creating workspace: $e');
      return null;
    }
  }

  // Get user's workspaces
  Stream<List<Workspace>> getUserWorkspaces() {
    final user = _auth.currentUser;
    if (user == null) return Stream.value([]);

    // Query workspaces where the user's uid exists in the members map keys
    // In Firestore, checking existence of a key in a map requires a specific query structure,
    // or you store a separate array of member IDs.
    // BEST PRACTICE: Add an array 'memberIds' alongside the 'members' map for easy querying.
    // Since we used a map, we can use a workaround: query by a nested field path.
    // e.g. where('members.${user.uid}', isNotEqualTo: null) - but this needs an index per user.
    
    // Better approach: Since we can't query maps dynamically without specific indexes,
    // it's highly recommended to store an array of userIds in the document as well.
    // For this perfect implementation, let's assume we modify the creation to include `memberIds`.
    
    // For now, assuming we added a 'memberIds' array:
    return _db
        .collection('workspaces')
        .where('memberIds', arrayContains: user.uid)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => Workspace.fromMap(doc.data(), doc.id))
            .toList());
  }

  // Generate an invitation
  Future<String?> createInvitation(String workspaceId, String email, String role) async {
    try {
      final docRef = _db.collection('invitations').doc();
      // Generate a simple random token (in a real app, use a secure crypto random string)
      final token = DateTime.now().millisecondsSinceEpoch.toString() + docRef.id.substring(0, 5); 

      final invitation = Invitation(
        inviteId: docRef.id,
        workspaceId: workspaceId,
        invitedEmail: email,
        roleAssigned: role,
        status: 'pending',
        token: token,
        createdAt: DateTime.now(),
      );

      await docRef.set(invitation.toMap());
      return token;
    } catch (e) {
      print('Error creating invitation: $e');
      return null;
    }
  }

  // Accept an invitation
  Future<bool> acceptInvitation(String token) async {
    try {
      final user = _auth.currentUser;
      if (user == null) return false;

      // 1. Find the invitation by token
      final querySnapshot = await _db
          .collection('invitations')
          .where('token', isEqualTo: token)
          .where('status', isEqualTo: 'pending')
          .limit(1)
          .get();

      if (querySnapshot.docs.isEmpty) return false;

      final inviteDoc = querySnapshot.docs.first;
      final invitation = Invitation.fromMap(inviteDoc.data(), inviteDoc.id);

      // 2. Add user to workspace
      final workspaceRef = _db.collection('workspaces').doc(invitation.workspaceId);
      
      // Update both the members map and memberIds array
      await workspaceRef.update({
        'members.${user.uid}': invitation.roleAssigned,
        'memberIds': FieldValue.arrayUnion([user.uid])
      });

      // 3. Mark invitation as accepted
      await inviteDoc.reference.update({
        'status': 'accepted'
      });

      return true;
    } catch (e) {
      print('Error accepting invitation: $e');
      return false;
    }
  }
}
