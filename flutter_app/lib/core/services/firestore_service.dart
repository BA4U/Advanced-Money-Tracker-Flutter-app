import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth_api;
import '../constants/firebase_constants.dart';
final firestoreServiceProvider = Provider<FirestoreService>((ref) => FirestoreService());

class FirestoreService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  FirebaseFirestore get db => _db;

  // User profile
  Future<void> createUserProfile({
    required String uid,
    required String email,
    String? displayName,
    String? photoURL,
  }) {
    return _db.collection(FirebaseConstants.usersCollection).doc(uid).set({
      'uid': uid,
      'email': email,
      'displayName': displayName ?? email.split('@').first,
      'photoURL': photoURL,
      'currency': 'USD',
      'notificationsEnabled': true,
      'budgetAlerts': true,
      'language': 'en',
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'lastNameChangeAt': 0, // Initialize with 0
    });
  }

  DocumentReference<Map<String, dynamic>> userDoc(String uid) {
    return _db.collection(FirebaseConstants.usersCollection).doc(uid);
  }

  // Transactions
  CollectionReference get transactions =>
      _db.collection(FirebaseConstants.transactionsCollection);

  // Simplified query to avoid index requirements
  Query userTransactions(String userId) {
    return transactions.where('userId', isEqualTo: userId);
  }

  // Categories
  CollectionReference get categories =>
      _db.collection(FirebaseConstants.categoriesCollection);

  Query userCategories(String userId) {
    return categories.where('userId', isEqualTo: userId);
  }

  // Category Types
  CollectionReference get categoryTypes =>
      _db.collection(FirebaseConstants.categoryTypesCollection);

  Query userCategoryTypes(String userId) {
    return categoryTypes.where('userId', isEqualTo: userId);
  }

  // Goals
  CollectionReference get goals =>
      _db.collection(FirebaseConstants.goalsCollection);

  Query userGoals(String userId) {
    return goals.where('userId', isEqualTo: userId);
  }

  // Loans
  CollectionReference get loans =>
      _db.collection(FirebaseConstants.loansCollection);

  Query userLoans(String userId) {
    return loans.where('userId', isEqualTo: userId);
  }

  // Recurring
  CollectionReference get recurring =>
      _db.collection(FirebaseConstants.recurringCollection);

  Query userRecurring(String userId) {
    return recurring.where('userId', isEqualTo: userId);
  }

  // Workspaces
  CollectionReference get workspaces =>
      _db.collection(FirebaseConstants.workspacesCollection);

  // Notifications
  CollectionReference get notifications =>
      _db.collection(FirebaseConstants.notificationsCollection);

  Query userNotifications(String userId) {
    return notifications
        .where('userId', isEqualTo: userId)
        .orderBy('createdAt', descending: true);
  }

  // Logs
  CollectionReference get logs => _db.collection('activity_logs');

  Future<void> recordLog({
    required String workspaceId,
    required String userId,
    required String userName,
    required String action,
    required String entityType,
    required String entityName,
    Map<String, dynamic>? details,
  }) async {
    // Try to get the email from the current user if they match the logging userId
    String? userEmail;
    try {
      final currentUser = auth_api.FirebaseAuth.instance.currentUser;
      if (currentUser != null && currentUser.uid == userId) {
        userEmail = currentUser.email;
      }
    } catch (_) {}

    await logs.add({
      'workspaceId': workspaceId, // Keep for backward compatibility/clarity
      'userId': userId,           // Performer
      'userEmail': userEmail ?? '', // Store email for disambiguation
      'workspaceRef': workspaceId, // For rule consistency if needed
      'userName': userName,
      'action': action,
      'entityType': entityType,
      'entityName': entityName,
      'details': details,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  // Generic helpers
  Future<void> setDoc(String collection, String id, Map<String, dynamic> data) {
    return _db.collection(collection).doc(id).set(data, SetOptions(merge: true));
  }

  Future<void> deleteDoc(String collection, String id) {
    return _db.collection(collection).doc(id).delete();
  }

  Future<Map<String, dynamic>?> getDoc(String collection, String id) async {
    final doc = await _db.collection(collection).doc(id).get();
    return doc.data();
  }

  // Name Update with Consistency
  Future<void> updateUserName(String uid, String newName) async {
    final batch = _db.batch();
    
    // 1. Update user profile
    batch.update(userDoc(uid), {
      'displayName': newName,
      'lastNameChangeAt': DateTime.now().millisecondsSinceEpoch,
    });

    // 2. Fetch user's workspaces and update member map
    final userSnapshot = await userDoc(uid).get();
    final userData = userSnapshot.data() ?? {};
    final workspaceIds = <String>{};
    workspaceIds.add(uid); // Personal workspace

    if (userData['workspaces'] != null) {
      for (final id in userData['workspaces'] as List) {
        workspaceIds.add(id as String);
      }
    }
    if (userData['acceptedWorkspaceInvites'] != null) {
      for (final id in userData['acceptedWorkspaceInvites'] as List) {
        workspaceIds.add(id as String);
      }
    }

    for (final wsId in workspaceIds) {
      batch.update(workspaces.doc(wsId), {
        'members.$uid.displayName': newName,
      });
    }

    // 3. Update Activity Logs (batch size limit 500, but we assume fewer for now, or just do it in one batch)
    final logsSnapshot = await logs.where('userId', isEqualTo: uid).get();
    for (final doc in logsSnapshot.docs) {
      batch.update(doc.reference, {'userName': newName});
    }

    await batch.commit();
  }
}
