import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart' as cf;
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth_api;
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import '../constants/firebase_constants.dart';
import '../../features/transactions/models/transaction.dart' as app;

final firestoreServiceProvider = Provider<FirestoreService>((ref) => FirestoreService());

class FirestoreService {
  FirestoreService() {
    // Enable offline persistence
    _db.settings = const cf.Settings(
      persistenceEnabled: true,
      cacheSizeBytes: cf.Settings.CACHE_SIZE_UNLIMITED,
    );
  }

  final cf.FirebaseFirestore _db = cf.FirebaseFirestore.instance;

  cf.FirebaseFirestore get db => _db;

  // --- TRANSACTION HELPERS ---
  /// Returns the new transaction's Firestore document ID, so callers that
  /// need to link back to it (e.g. SMS detection confirming a real
  /// transaction) don't have to duplicate this write.
  Future<String> addTransaction(app.Transaction txn) async {
    final batch = _db.batch();

    // Add transaction
    final txRef = transactions.doc();
    batch.set(txRef, txn.toMap());

    // Update Workspace balance (txn.workspaceId stores the active workspace ID)
    final workspaceRef = workspaces.doc(txn.workspaceId);
    final amount = txn.type == 'income' ? txn.amount : -txn.amount;
    batch.update(workspaceRef, {
      'totalBalance': cf.FieldValue.increment(amount),
      'lastTransactionAt': DateTime.now().millisecondsSinceEpoch,
    });

    await batch.commit();
    return txRef.id;
  }

  Future<void> updateTransaction(app.Transaction oldTxn, app.Transaction newTxn) async {
    if (newTxn.id == null) {
      debugPrint('UpdateTransaction skipped: newTxn.id is null');
      return;
    }
    final batch = _db.batch();
    
    // Update transaction
    batch.update(transactions.doc(newTxn.id), newTxn.toMap());

    // Update Workspace balance: remove old amount and add new amount
    final workspaceRef = workspaces.doc(newTxn.workspaceId);
    final oldAmount = oldTxn.type == 'income' ? oldTxn.amount : -oldTxn.amount;
    final newAmount = newTxn.type == 'income' ? newTxn.amount : -newTxn.amount;
    final diff = newAmount - oldAmount;
    
    if (diff != 0) {
      batch.update(workspaceRef, {
        'totalBalance': cf.FieldValue.increment(diff),
      });
    }

    await batch.commit();
  }

  Future<void> deleteTransaction(app.Transaction txn) async {
    if (txn.id == null) {
      debugPrint('DeleteTransaction skipped: txn.id is null');
      return;
    }
    final batch = _db.batch();
    
    // Delete transaction
    batch.delete(transactions.doc(txn.id));

    // Update Workspace balance
    final workspaceRef = workspaces.doc(txn.workspaceId);
    final amount = txn.type == 'income' ? txn.amount : -txn.amount;
    batch.update(workspaceRef, {
      'totalBalance': cf.FieldValue.increment(-amount),
    });

    await batch.commit();
  }

  // --- FUTURE-PROOF USER SYNC ---
  Future<bool> syncUserProfile(auth_api.User user) async {
    try {
      final docRef = userDoc(user.uid);
      final doc = await docRef.get();
      
      // Master Template: Add any new tier-based features here in the future
      final Map<String, dynamic> masterTemplate = {
        'uid': user.uid,
        'email': user.email,
        'displayName': user.displayName ?? user.email?.split('@').first ?? 'User',
        'tier': 'free',            // free, premium, pro
        'aiUsageCount': 0,         // Quota counter — firestore.rules requires 0 on user-doc create
        'aiDailyLimit': 5,        // Default for free
        'smartAdvisor': false,     // Default for free
        'currency': 'INR',
        'language': 'en',
        'totalBalance': 0.0,
        'monthlyCycleStart': 1,
        'showProjections': false,
        'createdAt': cf.FieldValue.serverTimestamp(),
        'lastSyncAt': DateTime.now().millisecondsSinceEpoch,
      };

      if (!doc.exists) {
        // New User: Create with full template
        await docRef.set(masterTemplate);
        await ensurePersonalWorkspace(user.uid, user.email ?? '', user.displayName);
        await initializeDefaultCategories(user.uid);
      } else {
        // Existing User: Check for missing "New Features"
        final data = doc.data() ?? <String, dynamic>{};
        Map<String, dynamic> updates = {};
        
        masterTemplate.forEach((key, value) {
          if (!data.containsKey(key)) {
            updates[key] = value; // Found a new feature! Patch the old user.
          }
        });

        // SPECIAL CASE: Calculate balance for old users who don't have totalBalance yet
        if (!data.containsKey('totalBalance')) {
          final txs = await transactions.where('userId', isEqualTo: user.uid).get();
          double balance = 0;
          for (var txDoc in txs.docs) {
            final txData = txDoc.data() as Map<String, dynamic>;
            final amt = (txData['amount'] as num?)?.toDouble() ?? 0.0;
            if (txData['type'] == 'income') {
              balance += amt;
            } else {
              balance -= amt;
            }
          }
          updates['totalBalance'] = balance;
        }

        if (updates.isNotEmpty) {
          await docRef.update(updates);
        }

        // --- MIGRATION: Ensure Personal Workspace is fully compliant ---
        unawaited(migrateLegacyData(user.uid));

        final personalWsRef = workspaces.doc(user.uid);
        final wsDoc = await personalWsRef.get();
        if (wsDoc.exists) {
          final wsData = wsDoc.data() as Map<String, dynamic>?;
          if (wsData != null && !wsData.containsKey('totalBalance')) {
            // Copy balance from user profile to workspace doc for legacy users
            final currentBalance = (doc.data()?['totalBalance'] as num? ?? updates['totalBalance'] as num? ?? 0.0).toDouble();
            await personalWsRef.update({'totalBalance': currentBalance});
          }
        } else {
          // If workspace doesn't exist for some reason, ensure it now
          await ensurePersonalWorkspace(user.uid, user.email ?? '', user.displayName);
        }
        
        // Patch categories if none exist (for older users)
        final cats = await categoryTypes.where('workspaceId', isEqualTo: user.uid).limit(1).get();
        if (cats.docs.isEmpty) {
          // Check if they have old-style categories (userId field)
          final oldCats = await categoryTypes.where('userId', isEqualTo: user.uid).get();
          if (oldCats.docs.isNotEmpty) {
            final batch = _db.batch();
            for (var doc in oldCats.docs) {
              batch.update(doc.reference, {'workspaceId': user.uid});
            }
            await batch.commit();
          } else {
            await initializeDefaultCategories(user.uid);
          }
        } else {
          // CLEANUP EXISTING DUPLICATES — non-critical housekeeping,
          // run in the background so startup doesn't wait on it.
          unawaited(cleanupDuplicateCategories(user.uid));
        }
      }
      return true;
    } catch (e, stack) {
      // Onboarding failing silently is how new accounts ended up in Firebase
      // Auth with no users/{uid} doc and no workspace: the error was caught,
      // false was returned, and nothing anywhere recorded why. Report it so
      // the next occurrence names itself in Crashlytics instead of being
      // found by noticing an empty collection weeks later.
      debugPrint('Sync Error: $e');
      FirebaseCrashlytics.instance.setCustomKey('sync_uid', user.uid);
      FirebaseCrashlytics.instance.recordError(
        e,
        stack,
        reason: 'syncUserProfile failed — user doc or workspace may be missing',
        fatal: false,
      );
      return false;
    }
  }

  Future<void> cleanupDuplicateCategories(String userId) async {
    try {
      final snapshot = await categoryTypes.where('workspaceId', isEqualTo: userId).get();
      final Map<String, String> seenKeys = {}; // "type_name" -> docId
      final List<String> toDelete = [];

      for (var doc in snapshot.docs) {
        final data = doc.data() as Map<String, dynamic>;
        final name = (data['name'] ?? '').toString().toLowerCase().trim();
        final type = (data['transactionType'] ?? '').toString();
        final key = '${type}_$name';

        if (seenKeys.containsKey(key)) {
          // Duplicate found! Mark for deletion.
          toDelete.add(doc.id);
        } else {
          seenKeys[key] = doc.id;
        }
      }

      if (toDelete.isNotEmpty) {
        final batch = _db.batch();
        for (final id in toDelete) {
          batch.delete(categoryTypes.doc(id));
        }
        await batch.commit();
        debugPrint('[Cleanup] Removed ${toDelete.length} duplicate categories for $userId');
      }
    } catch (e) {
      debugPrint('[Cleanup] Error: $e');
    }
  }

  /// Ensures a personal workspace exists for the user.
  /// Called eagerly during signup/login so the user always has a workspace.
  Future<void> ensurePersonalWorkspace(String userId, String email, String? displayName) async {
    try {
      final wsDoc = await workspaces.doc(userId).get();
      if (wsDoc.exists) return;
    } catch (e) {
      // A workspace doc that doesn't exist yet fails the membership read
      // rule, which surfaces as permission-denied — treat exactly that as
      // "needs creating". Anything else (e.g. network) is rethrown so we
      // never blindly overwrite a doc we couldn't read.
      if (!e.toString().contains('permission-denied')) rethrow;
    }

    String effectiveName = (displayName == null || displayName == 'User')
        ? email.split('@')[0]
        : displayName;
    if (effectiveName.isNotEmpty) {
      effectiveName = effectiveName[0].toUpperCase() + effectiveName.substring(1);
    }

    await workspaces.doc(userId).set({
      'name': 'Personal Workspace',
      'ownerId': userId,
      'members': {
        userId: {
          'userId': userId,
          'email': email,
          'displayName': effectiveName,
          'role': 'owner',
          'joinedAt': DateTime.now().millisecondsSinceEpoch,
          'status': 'accepted',
        }
      },
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'totalBalance': 0.0,
    });
    // A merge-set on a user doc that does not exist yet is a CREATE, and the
    // create rule demands tier/aiUsageCount/aiDailyLimit. A two-field pointer
    // write fails that check, which left accounts with a workspace but no
    // user doc. So branch: seed the full template when the doc is missing,
    // and write only the pointer when it is already there.
    //
    // The pointer-only branch matters as much as the other one. This method
    // runs on EVERY login, and tier/aiUsageCount/aiDailyLimit are protected
    // fields — resending them would count as changing them for anyone on a
    // paid plan, and the update rule would deny the write and fail login.
    final userRef = userDoc(userId);
    final userSnap = await userRef.get();
    final pointer = <String, dynamic>{
      'workspaces': cf.FieldValue.arrayUnion([userId]),
      'lastActiveWorkspace': userId,
    };

    if (userSnap.exists) {
      await userRef.set(pointer, cf.SetOptions(merge: true));
    } else {
      await userRef.set({
        'uid': userId,
        'email': email,
        'displayName': effectiveName,
        'tier': 'free',
        'aiUsageCount': 0,
        'aiDailyLimit': 5,
        'smartAdvisor': false,
        'currency': 'INR',
        'language': 'en',
        'totalBalance': 0.0,
        'monthlyCycleStart': 1,
        'showProjections': false,
        'createdAt': cf.FieldValue.serverTimestamp(),
        'lastSyncAt': DateTime.now().millisecondsSinceEpoch,
        ...pointer,
      });
    }
  }

  Future<void> deleteUserAccount(String uid) async {
    final batch = _db.batch();
    
    // 1. Clean up pending invites sent by this user
    final sentInvites = await _db.collection('workspace_invites').where('invitedBy', isEqualTo: uid).get();
    for (var doc in sentInvites.docs) {
      batch.delete(doc.reference);
    }

    // 2. Clean up pending invites sent to this user email
    final userDocSnap = await userDoc(uid).get();
    final email = userDocSnap.data()?['email'];
    if (email != null) {
      final receivedInvites = await _db.collection('workspace_invites').where('email', isEqualTo: email).get();
      for (var doc in receivedInvites.docs) {
        batch.delete(doc.reference);
      }
    }

    // 3. SAFE DATA WIPEOUT (Only delete from Personal Workspace)
    // We only delete data where the workspaceId is the user's own UID.
    // Shared data in other workspaces is preserved for the remaining members.
    final workspaceAwareCollections = [
      FirebaseConstants.transactionsCollection,
      FirebaseConstants.categoryTypesCollection,
      FirebaseConstants.goalsCollection,
      FirebaseConstants.loansCollection,
      FirebaseConstants.recurringCollection,
      FirebaseConstants.notificationsCollection,
    ];

    for (final collection in workspaceAwareCollections) {
      // Find docs where this IS the workspace (personal workspace)
      final docs = await _db.collection(collection).where('workspaceId', isEqualTo: uid).get();
      for (var doc in docs.docs) {
        batch.delete(doc.reference);
      }
      
      // Fallback: Also check userId for collections that might not use workspaceId yet
      if (collection != FirebaseConstants.categoryTypesCollection) {
        final userDocs = await _db.collection(collection).where('userId', isEqualTo: uid).get();
        for (var doc in userDocs.docs) {
          final data = doc.data();
          final wsId = data['workspaceId'] as String?;
          if (wsId == null || wsId == uid) {
            batch.delete(doc.reference);
          }
        }
      }
    }

    // 4. Delete activity logs
    final logsSnapshot = await logs.where('userId', isEqualTo: uid).get();
    for (final doc in logsSnapshot.docs) {
      batch.delete(doc.reference);
    }

    // 5. Delete personal workspace
    batch.delete(_db.collection(FirebaseConstants.workspacesCollection).doc(uid));
    
    // 6. Delete user document
    batch.delete(userDoc(uid));

    try {
      await batch.commit();
    } catch (e) {
      debugPrint('Account deletion batch failed: $e');
      rethrow;
    }
  }

  Future<void> initializeDefaultCategories(String userId) async {
    final defaults = [
      // Income
      {'name': 'Salary', 'color': '#10B981', 'transactionType': 'income', 'icon': 'money'},
      {'name': 'Freelance', 'color': '#8B5CF6', 'transactionType': 'income', 'icon': 'briefcase'},
      {'name': 'Other', 'color': '#64748B', 'transactionType': 'income', 'icon': 'tag'},
      
      // Expense
      {'name': 'Food', 'color': '#EF4444', 'transactionType': 'expense', 'icon': 'pizza'},
      {'name': 'Need', 'color': '#EF4444', 'transactionType': 'expense', 'icon': 'bag'},
      {'name': 'Want', 'color': '#F59E0B', 'transactionType': 'expense', 'icon': 'gameController'},
      {'name': 'Investment', 'color': '#10B981', 'transactionType': 'expense', 'icon': 'chartLineUp'},
      {'name': 'Shopping', 'color': '#EC4899', 'transactionType': 'expense', 'icon': 'bag'},
      {'name': 'Healthcare', 'color': '#EF4444', 'transactionType': 'expense', 'icon': 'heart'},
      {'name': 'Transport', 'color': '#3B82F6', 'transactionType': 'expense', 'icon': 'car'},
      
      // Goals
      {'name': 'Personal', 'color': '#6366F1', 'transactionType': 'goal', 'icon': 'user'},
      {'name': 'Financial', 'color': '#10B981', 'transactionType': 'goal', 'icon': 'chartLineUp'},
      {'name': 'Savings', 'color': '#3B82F6', 'transactionType': 'goal', 'icon': 'piggyBank'},
      {'name': 'Emergency', 'color': '#EF4444', 'transactionType': 'goal', 'icon': 'heart'},
      
      // Scheduled
      {'name': 'Rent', 'color': '#F59E0B', 'transactionType': 'scheduled', 'icon': 'house'},
      {'name': 'Internet Bill', 'color': '#3B82F6', 'transactionType': 'scheduled', 'icon': 'lightning'},
      {'name': 'Electricity Bill', 'color': '#F59E0B', 'transactionType': 'scheduled', 'icon': 'lightning'},
      {'name': 'Subscription', 'color': '#8B5CF6', 'transactionType': 'scheduled', 'icon': 'repeat'},
      
      // Loans
      {'name': 'Personal Loan', 'color': '#6366F1', 'transactionType': 'loan', 'icon': 'money'},
      {'name': 'Home Loan', 'color': '#3B82F6', 'transactionType': 'loan', 'icon': 'house'},
      {'name': 'Vehicle Loan', 'color': '#10B981', 'transactionType': 'loan', 'icon': 'car'},
      {'name': 'Education Loan', 'color': '#8B5CF6', 'transactionType': 'loan', 'icon': 'graduationCap'},
    ];

    // GET EXISTING CATEGORIES TO PREVENT DUPLICATES
    // Standardize query to workspaceId
    final existingSnap = await categoryTypes.where('workspaceId', isEqualTo: userId).get();
    final existingNames = existingSnap.docs
        .map((d) => ((d.data() as Map<String, dynamic>?)?['name'] ?? '').toString().toLowerCase())
        .toSet();

    final batch = _db.batch();
    bool hasNew = false;
    for (final cat in defaults) {
      final catName = (cat['name'] ?? '').toString();
      if (!existingNames.contains(catName.toLowerCase())) {
        final docRef = categoryTypes.doc();
        batch.set(docRef, {
          ...cat,
          'workspaceId': userId, // This is the workspace ID passed as param
          'createdAt': DateTime.now().millisecondsSinceEpoch,
        });
        hasNew = true;
      }
    }
    if (hasNew) {
      try {
        await batch.commit();
      } catch (e) {
        debugPrint('Category Initialization Error: $e');
        // If it's a permission error, we might be hitting a propagation delay
        // for the new workspace. We'll try one more time if it was a create operation.
        rethrow; 
      }
    }
  }

  cf.DocumentReference<Map<String, dynamic>> userDoc(String uid) {
    return _db.collection(FirebaseConstants.usersCollection).doc(uid);
  }

  // Transactions
  cf.CollectionReference get transactions =>
      _db.collection(FirebaseConstants.transactionsCollection);

  // Simplified query to avoid index requirements
  cf.Query userTransactions(String workspaceId) {
    return transactions.where('workspaceId', isEqualTo: workspaceId);
  }

  // Category Types
  cf.CollectionReference get categoryTypes =>
      _db.collection(FirebaseConstants.categoryTypesCollection);

  cf.Query userCategoryTypes(String workspaceId) {
    return categoryTypes.where('workspaceId', isEqualTo: workspaceId);
  }

  // Goals
  cf.CollectionReference get goals =>
      _db.collection(FirebaseConstants.goalsCollection);

  cf.Query userGoals(String workspaceId) {
    return goals.where('workspaceId', isEqualTo: workspaceId);
  }

  // Loans
  cf.CollectionReference get loans =>
      _db.collection(FirebaseConstants.loansCollection);

  cf.Query userLoans(String workspaceId) {
    return loans.where('workspaceId', isEqualTo: workspaceId);
  }

  // Recurring
  cf.CollectionReference get recurring =>
      _db.collection(FirebaseConstants.recurringCollection);

  cf.Query userRecurring(String workspaceId) {
    return recurring.where('workspaceId', isEqualTo: workspaceId);
  }

  Future<void> migrateLegacyData(String userId) async {
    try {
      final collections = [
        FirebaseConstants.transactionsCollection,
        FirebaseConstants.goalsCollection,
        FirebaseConstants.loansCollection,
        FirebaseConstants.recurringCollection,
        FirebaseConstants.categoryTypesCollection,
      ];

      for (final col in collections) {
        final snap = await _db.collection(col).where('userId', isEqualTo: userId).get();
        if (snap.docs.isEmpty) continue;

        final batch = _db.batch();
        bool hasChanges = false;
        for (final doc in snap.docs) {
          final data = doc.data();
          if (data['workspaceId'] == null) {
            batch.update(doc.reference, {'workspaceId': userId});
            hasChanges = true;
          }
        }
        if (hasChanges) await batch.commit();
      }
    } catch (e) {
      debugPrint('Legacy Migration Error (Non-fatal): $e');
    }
  }

  // Workspaces
  cf.CollectionReference get workspaces =>
      _db.collection(FirebaseConstants.workspacesCollection);

  // Notifications
  cf.CollectionReference get notifications =>
      _db.collection(FirebaseConstants.notificationsCollection);

  cf.Query userNotifications(String userId) {
    // This query requires a composite index [userId asc, createdAt desc].
    // If missing, Firestore throws. Callers should handle the error.
    return notifications
        .where('userId', isEqualTo: userId)
        .orderBy('createdAt', descending: true);
  }

  // Logs
  cf.CollectionReference get logs => _db.collection('activity_logs');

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
    return _db.collection(collection).doc(id).set(data, cf.SetOptions(merge: true));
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
    
    // 1. Update user profile - Use set with merge to be safe if doc missing
    batch.set(userDoc(uid), {
      'displayName': newName,
      'lastNameChangeAt': DateTime.now().millisecondsSinceEpoch,
    }, cf.SetOptions(merge: true));

    // 2. Fetch user's workspaces and update member map
    final userSnapshot = await userDoc(uid).get();
    final userData = userSnapshot.data() ?? {};
    final workspaceIds = <String>{};
    workspaceIds.add(uid); // Personal workspace

    final workspacesList = userData['workspaces'];
    if (workspacesList is List) {
      for (final id in workspacesList) {
        if (id is String) workspaceIds.add(id);
      }
    }
    final invitesList = userData['acceptedWorkspaceInvites'];
    if (invitesList is List) {
      for (final id in invitesList) {
        if (id is String) workspaceIds.add(id);
      }
    }

    for (final wsId in workspaceIds) {
      batch.update(workspaces.doc(wsId), {
        'members.$uid.displayName': newName,
      });
    }

    // REMOVED: Activity Log updates (Rules prohibit updates to logs for audit integrity)

    await batch.commit();
  }

  Future<void> upgradeUserTier(String uid, String tierId) async {
    final now = DateTime.now();
    final Map<String, dynamic> updates = {
      'tier': tierId,
      'lastUpgradeAt': now.millisecondsSinceEpoch,
    };
    
    // Set specific capabilities based on tier
    if (tierId == 'premium' || tierId == 'pro') {
      updates['aiDailyLimit'] = tierId == 'pro' ? 999 : 50;
      updates['smartAdvisor'] = true;
      
      // Calculate expiry date (30 days for monthly)
      // Note: If you add yearly plans, you'd check tier/cycle here
      final expiryDate = now.add(const Duration(days: 30));
      updates['planExpiresAt'] = expiryDate.millisecondsSinceEpoch;
    } else {
      // If downgraded to free
      updates['planExpiresAt'] = null;
    }

    await userDoc(uid).set(updates, cf.SetOptions(merge: true));
  }

  // ── Backend-Driven Notification System ───────────────────────────────────
  //
  // All rules live in Firestore at  notification_rules/{ruleId}
  // Edit titles, bodies, thresholds, and on/off switches in Firebase console
  // — no app update needed.
  //
  // Rule schema (every field is optional; shown with defaults):
  //
  //   isActive      bool   true          — flip false to silence a rule instantly
  //   title         string ""            — notification title  ({{name}} supported)
  //   body          string ""            — body text
  //                                         {{name}} {{amount}} {{count}} supported
  //   trigger       map
  //     .type       string "balance_gte" — balance_gte | tx_count_eq | tx_count_gte
  //                                         scheduled_daily | scheduled_inactivity
  //                                         manual (Firebase Functions only)
  //     .value      number 50000         — threshold for balance/count triggers
  //     .txType     string "any"         — income | expense | any
  //   targetTier    list   ["all"]       — ["free"] ["premium"] ["pro"] ["all"]
  //   dedupeKey     string ""            — stored in user.notifiedMilestones;
  //                                         empty = fire every time (no dedup)
  //                                         supports {{level}} and {{band}}
  //
  // Firebase Functions integration (future):
  //   Write to  users/{uid}/pending_push/{anyDocId}:
  //     { "title": "...", "body": "...", "createdAt": serverTimestamp,
  //       "expiresAt": <optional Timestamp> }
  //   The app's pending_push listener picks it up, shows it, and deletes it.
  //   The Firestore rule blocks client writes to pending_push — only Admin SDK.

  /// Seeds notification_rules with app defaults on first run.
  /// Existing docs are never overwritten — admin edits in Firebase console persist.
  Future<void> _seedNotificationRules() async {
    final rulesRef = _db.collection('notification_rules');
    final batch = _db.batch();
    bool hasWrites = false;

    final defaults = <String, Map<String, dynamic>>{
      'engagement_master': {
        'isActive': true,
        'title': '',
        'body': '',
        'trigger': {'type': 'master_control'},
        'targetTier': ['all'],
        'dedupeKey': '',
      },
      'savings_milestone': {
        'isActive': true,
        'title': 'Savings Milestone 🎉',
        'body': "Hey {{name}}, your balance crossed ₹{{amount}}! Great job, keep saving.",
        'trigger': {'type': 'balance_gte', 'value': 50000, 'txType': 'income'},
        'targetTier': ['free'],
        'dedupeKey': 'milestone_{{level}}',
      },
      'conversion_pitch': {
        'isActive': true,
        'title': 'Upgrade Unlock 🔓',
        'body': "Hey {{name}}, you've logged {{count}} transactions! Premium users save 20% more with AI insights.",
        'trigger': {'type': 'tx_count_eq', 'value': 5, 'txType': 'any'},
        'targetTier': ['free'],
        'dedupeKey': 'conversion_5tx',
      },
      'daily_motivation': {
        'isActive': true,
        'title': 'Morning Motivation ☀️',
        'body': 'Good morning {{name}}! Ready to take one step closer to your financial freedom today? ☀️',
        'trigger': {'type': 'scheduled_daily', 'hour': 9},
        'targetTier': ['all'],
        'dedupeKey': '',
      },
      'we_miss_you': {
        'isActive': true,
        'title': 'We Miss You! 👋',
        'body': "It's been 2 days since your last entry. Log your expenses to keep your reports accurate!",
        'trigger': {'type': 'scheduled_inactivity', 'hours': 48},
        'targetTier': ['all'],
        'dedupeKey': '',
      },
    };

    for (final entry in defaults.entries) {
      final doc = await rulesRef.doc(entry.key).get();
      if (!doc.exists) {
        batch.set(rulesRef.doc(entry.key), {
          ...entry.value,
          'updatedAt': cf.FieldValue.serverTimestamp(),
        });
        hasWrites = true;
      }
    }
    if (hasWrites) await batch.commit();
  }

  /// Evaluates all active notification_rules against the current transaction context.
  /// No rule names are hardcoded — all logic is driven by trigger.type from Firestore.
  Future<void> evaluateNotificationRules(
    String userId,
    Map<String, dynamic> txData,
    Function(String title, String body) showNotification,
  ) async {
    try {
      debugPrint('[Notifications] Evaluating rules for user: $userId');

      // Seed defaults on first run (no-op if already seeded)
      await _seedNotificationRules();

      // Master on/off switch
      final masterDoc = await _db.collection('notification_rules').doc('engagement_master').get();
      if (masterDoc.exists && masterDoc.data()?['isActive'] == false) {
        debugPrint('[Notifications] Master switch OFF — skipping.');
        return;
      }

      // User data
      final userSnapshot = await userDoc(userId).get();
      final userData = userSnapshot.data() ?? {};
      final userName = userData['displayName'] as String? ?? 'there';
      final userTier = userData['tier'] as String? ?? 'free';
      final notified = List<String>.from(userData['notifiedMilestones'] ?? []);

      // Cache tx docs — multiple rules may need them
      List<cf.QueryDocumentSnapshot>? cachedTxDocs;
      Future<List<cf.QueryDocumentSnapshot>> getTxDocs() async {
        cachedTxDocs ??= (await userTransactions(userId).limit(50).get()).docs;
        return cachedTxDocs!;
      }

      final rulesSnapshot = await _db.collection('notification_rules').get();

      for (final ruleDoc in rulesSnapshot.docs) {
        final rule = ruleDoc.data();
        final ruleId = ruleDoc.id;

        if (ruleId == 'engagement_master') continue;
        if (rule['isActive'] != true) continue;

        // Tier check
        final targetTier = List<String>.from(rule['targetTier'] ?? ['all']);
        if (!targetTier.contains('all') && !targetTier.contains(userTier)) continue;

        final trigger = (rule['trigger'] as Map<String, dynamic>?) ?? {};
        final triggerType = trigger['type'] as String? ?? '';
        final txType = trigger['txType'] as String? ?? 'any';

        if (txType != 'any' && txData['type'] != txType) continue;

        String title = rule['title'] as String? ?? '';
        String body = rule['body'] as String? ?? '';
        body = body.replaceAll('{{name}}', userName);
        title = title.replaceAll('{{name}}', userName);

        final dedupeTemplate = rule['dedupeKey'] as String? ?? '';

        // ── balance >= threshold ─────────────────────────────────────────
        if (triggerType == 'balance_gte') {
          final threshold = (trigger['value'] as num?)?.toDouble() ?? 50000.0;

          final txDocs = await getTxDocs();
          double balance = 0;
          for (final t in txDocs) {
            final d = t.data() as Map<String, dynamic>;
            final amt = (d['amount'] as num?)?.toDouble() ?? 0.0;
            balance += (d['type'] == 'income' ? amt : -amt);
          }

          if (balance >= threshold && threshold > 0) {
            final level = ((balance / threshold).floor() * threshold).toInt();
            final dedupeKey = dedupeTemplate.replaceAll('{{level}}', level.toString());

            if (dedupeKey.isNotEmpty && notified.contains(dedupeKey)) continue;

            body = body.replaceAll('{{amount}}', balance.toStringAsFixed(0));
            showNotification(title, body);

            if (dedupeKey.isNotEmpty) {
              await userDoc(userId).update({'notifiedMilestones': cf.FieldValue.arrayUnion([dedupeKey])});
              notified.add(dedupeKey);
            }
          }

        // ── tx count exactly equals threshold ────────────────────────────
        } else if (triggerType == 'tx_count_eq') {
          final threshold = (trigger['value'] as num?)?.toInt() ?? 5;
          final count = (await getTxDocs()).length;

          if (count == threshold) {
            final dedupeKey = dedupeTemplate.replaceAll('{{count}}', count.toString());
            if (dedupeKey.isNotEmpty && notified.contains(dedupeKey)) continue;

            body = body.replaceAll('{{count}}', count.toString());
            showNotification(title, body);

            if (dedupeKey.isNotEmpty) {
              await userDoc(userId).update({'notifiedMilestones': cf.FieldValue.arrayUnion([dedupeKey])});
              notified.add(dedupeKey);
            }
          }

        // ── tx count >= threshold (fires once per band) ──────────────────
        } else if (triggerType == 'tx_count_gte') {
          final threshold = (trigger['value'] as num?)?.toInt() ?? 10;
          final count = (await getTxDocs()).length;

          if (count >= threshold && threshold > 0) {
            final band = ((count / threshold).floor() * threshold).toInt();
            final dedupeKey = dedupeTemplate.replaceAll('{{band}}', band.toString());
            if (dedupeKey.isNotEmpty && notified.contains(dedupeKey)) continue;

            body = body.replaceAll('{{count}}', count.toString());
            showNotification(title, body);

            if (dedupeKey.isNotEmpty) {
              await userDoc(userId).update({'notifiedMilestones': cf.FieldValue.arrayUnion([dedupeKey])});
              notified.add(dedupeKey);
            }
          }
        }
        // scheduled_daily / scheduled_inactivity → handled by LocalNotificationService
        // manual → handled by pending_push listener (Firebase Functions)
      }
    } catch (e) {
      debugPrint('[Notifications] Error: $e');
    }
  }

  // --- FRESH START & BALANCE RESET ---

  /// Fetches transactions eligible for Fresh Start (clearing).
  /// Strictly protects goals and loans (never returns transactions linked to goals/loans).
  Future<List<app.Transaction>> getEligibleFreshStartTransactions(
    String workspaceId, {
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final snap = await transactions
        .where('workspaceId', isEqualTo: workspaceId)
        .get();

    final startMs = startDate?.millisecondsSinceEpoch;
    final endMs = endDate?.millisecondsSinceEpoch;

    final results = <app.Transaction>[];
    for (final doc in snap.docs) {
      final data = doc.data() as Map<String, dynamic>;
      final date = data['date'] as int? ?? 0;

      if (startMs != null && date < startMs) continue;
      if (endMs != null && date > endMs) continue;

      // DO NOT delete goals and loans!
      final cat = (data['category'] as String? ?? '').toLowerCase();
      final isGoal = data['goalId'] != null || cat.contains('goal');
      final isLoan = data['loanId'] != null || cat.contains('loan') || cat.contains('debt');
      if (isGoal || isLoan) continue;

      results.add(app.Transaction.fromMap(data, doc.id));
    }

    results.sort((a, b) => b.date.compareTo(a.date));
    return results;
  }

  /// Executes Fresh Start:
  /// 1. Deletes eligible transactions in batches.
  /// 2. Deletes linked receipt images in Firebase Storage if any.
  /// 3. Updates Workspace totalBalance:
  ///    - If [targetBalance] is provided: sets totalBalance to targetBalance (or creates adjustment).
  ///    - Otherwise: recalculates by subtracting net difference of deleted transactions.
  /// 4. Logs activity in activity_logs.
  Future<void> executeFreshStart({
    required String workspaceId,
    required String userId,
    required String userName,
    required List<app.Transaction> transactionsToDelete,
    double? targetBalance,
    bool createAdjustmentTxn = false,
    bool deleteReceiptImages = true,
  }) async {
    // 1. Storage receipts deletion
    if (deleteReceiptImages && transactionsToDelete.isNotEmpty) {
      for (final tx in transactionsToDelete) {
        if (tx.id == null) continue;
        try {
          final doc = await transactions.doc(tx.id).get();
          final data = doc.data() as Map<String, dynamic>?;
          final receiptUrl = data?['receiptUrl'] as String? ?? data?['imageUrl'] as String? ?? '';
          if (receiptUrl.isNotEmpty && receiptUrl.contains('firebasestorage')) {
            await FirebaseStorage.instance.refFromURL(receiptUrl).delete();
          }
        } catch (e) {
          debugPrint('Receipt storage delete non-fatal error: $e');
        }
      }
    }

    // 2. Batch delete transactions
    final txCollection = transactions;
    for (var i = 0; i < transactionsToDelete.length; i += 400) {
      final end = (i + 400 < transactionsToDelete.length) ? i + 400 : transactionsToDelete.length;
      final chunk = transactionsToDelete.sublist(i, end);
      final batch = _db.batch();
      for (final tx in chunk) {
        if (tx.id != null) {
          batch.delete(txCollection.doc(tx.id));
        }
      }
      await batch.commit();
    }

    // 3. Balance adjustment / reset
    final wsRef = workspaces.doc(workspaceId);
    if (targetBalance != null) {
      if (createAdjustmentTxn) {
        final wsSnap = await wsRef.get();
        final currentBal = ((wsSnap.data() as Map<String, dynamic>?)?['totalBalance'] as num?)?.toDouble() ?? 0.0;
        final diff = targetBalance - currentBal;
        if (diff.abs() > 0.001) {
          final adjTxn = app.Transaction(
            amount: diff.abs(),
            category: 'Adjustment',
            categoryType: 'want',
            date: DateTime.now().millisecondsSinceEpoch,
            note: 'Balance Adjustment (Fresh Start)',
            type: diff > 0 ? 'income' : 'expense',
            userId: userId,
            workspaceId: workspaceId,
            createdBy: userId,
            createdByName: userName,
          );
          await addTransaction(adjTxn);
        }
      } else {
        await wsRef.update({
          'totalBalance': targetBalance,
          'lastTransactionAt': DateTime.now().millisecondsSinceEpoch,
        });
      }
    } else if (transactionsToDelete.isNotEmpty) {
      // Recalculate net impact of deleted transactions
      double netIncome = 0;
      double netExpense = 0;
      for (final tx in transactionsToDelete) {
        if (tx.type == 'income') {
          netIncome += tx.amount;
        } else {
          netExpense += tx.amount;
        }
      }
      final delta = netExpense - netIncome; // Deleting expense restores funds, deleting income removes
      if (delta != 0) {
        await wsRef.update({
          'totalBalance': cf.FieldValue.increment(delta),
          'lastTransactionAt': DateTime.now().millisecondsSinceEpoch,
        });
      }
    }

    // 4. Log activity
    await recordLog(
      workspaceId: workspaceId,
      userId: userId,
      userName: userName,
      action: 'fresh_start',
      entityType: 'workspace',
      entityName: 'Transactions & Balance',
      details: {
        'deletedCount': transactionsToDelete.length,
        'targetBalance': targetBalance,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      },
    );
  }
}
