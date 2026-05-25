import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  }) {
    return logs.add({
      'workspaceId': workspaceId, // Keep for backward compatibility/clarity
      'userId': userId,           // Performer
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
}
