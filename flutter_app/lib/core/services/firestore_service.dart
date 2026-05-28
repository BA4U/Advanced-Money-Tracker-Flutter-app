import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth_api;
import '../constants/firebase_constants.dart';
final firestoreServiceProvider = Provider<FirestoreService>((ref) => FirestoreService());

class FirestoreService {
  FirestoreService() {
    // Enable offline persistence
    _db.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
  }

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  FirebaseFirestore get db => _db;

  // --- FUTURE-PROOF USER SYNC ---
  Future<void> syncUserProfile(auth_api.User user) async {
    final docRef = userDoc(user.uid);
    final doc = await docRef.get();
    
    // Master Template: Add any new tier-based features here in the future
    final Map<String, dynamic> masterTemplate = {
      'uid': user.uid,
      'email': user.email,
      'displayName': user.displayName ?? user.email?.split('@').first,
      'tier': 'free',            // free, premium, pro
      'aiDailyLimit': 5,        // Default for free
      'smartAdvisor': false,     // Default for free
      'currency': 'INR',
      'language': 'en',
      'createdAt': FieldValue.serverTimestamp(),
      'lastSyncAt': DateTime.now().millisecondsSinceEpoch,
    };

    if (!doc.exists) {
      // New User: Create with full template
      await docRef.set(masterTemplate);
    } else {
      // Existing User: Check for missing "New Features"
      final data = doc.data()!;
      Map<String, dynamic> updates = {};
      
      masterTemplate.forEach((key, value) {
        if (!data.containsKey(key)) {
          updates[key] = value; // Found a new feature! Patch the old user.
        }
      });

      if (updates.isNotEmpty) {
        await docRef.update(updates);
      }
    }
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
    try {
      // Try to get the email from the current user if they match the logging userId
      String? userEmail;
      try {
        final currentUser = auth_api.FirebaseAuth.instance.currentUser;
        if (currentUser != null && currentUser.uid == userId) {
          userEmail = currentUser.email;
        }
      } catch (_) {}

      await logs.add({
        'workspaceId': workspaceId,
        'userId': userId,
        'userEmail': userEmail ?? '',
        'userName': userName,
        'action': action,
        'entityType': entityType,
        'entityName': entityName,
        'details': details,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      // SILENT FAIL FOR PRODUCTION: Don't show "Permission Denied" to user
      debugPrint('LOGGING ERROR (Silent): $e');
    }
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

  Future<void> upgradeUserTier(String uid, String tierId) async {
    final Map<String, dynamic> updates = {
      'tier': tierId,
      'lastUpgradeAt': DateTime.now().millisecondsSinceEpoch,
    };
    
    // Set specific capabilities based on tier
    if (tierId == 'premium' || tierId == 'pro') {
      updates['aiDailyLimit'] = tierId == 'pro' ? 999 : 50;
      updates['smartAdvisor'] = true;
    }

    await userDoc(uid).update(updates);
  }
}
