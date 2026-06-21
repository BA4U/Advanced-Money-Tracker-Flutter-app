import 'dart:async';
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
        await initializeDefaultCategories(user.uid);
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
        
        // Patch categories if none exist (for older users)
        final cats = await categoryTypes.where('userId', isEqualTo: user.uid).limit(1).get();
        if (cats.docs.isEmpty) {
          await initializeDefaultCategories(user.uid);
        } else {
          // CLEANUP EXISTING DUPLICATES — non-critical housekeeping,
          // run in the background so startup doesn't wait on it.
          unawaited(cleanupDuplicateCategories(user.uid));
        }
      }
      return true;
    } catch (e) {
      debugPrint('Sync Error: $e');
      return false;
    }
  }

  Future<void> cleanupDuplicateCategories(String userId) async {
    try {
      final snapshot = await categoryTypes.where('userId', isEqualTo: userId).get();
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
      final userDocs = await _db.collection(collection).where('userId', isEqualTo: uid).get();
      for (var doc in userDocs.docs) {
        // Double check: if it has a different workspaceId, don't delete!
        final data = doc.data() as Map<String, dynamic>;
        final wsId = data['workspaceId'] as String?;
        if (wsId == null || wsId == uid) {
          batch.delete(doc.reference);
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

    await batch.commit();
  }

  Future<void> initializeDefaultCategories(String userId) async {
    final defaults = [
      {'name': 'Salary', 'color': '#10B981', 'transactionType': 'income', 'icon': 'money'},
      {'name': 'Freelance', 'color': '#8B5CF6', 'transactionType': 'income', 'icon': 'briefcase'},
      {'name': 'Other', 'color': '#64748B', 'transactionType': 'income', 'icon': 'tag'},
      {'name': 'Food', 'color': '#EF4444', 'transactionType': 'expense', 'icon': 'pizza'},
      {'name': 'Need', 'color': '#EF4444', 'transactionType': 'expense', 'icon': 'bag'},
      {'name': 'Want', 'color': '#F59E0B', 'transactionType': 'expense', 'icon': 'gameController'},
      {'name': 'Savings', 'color': '#3B82F6', 'transactionType': 'expense', 'icon': 'piggyBank'},
      {'name': 'Investment', 'color': '#10B981', 'transactionType': 'expense', 'icon': 'chartLineUp'},
      {'name': 'Emergency', 'color': '#EF4444', 'transactionType': 'goal', 'icon': 'heart'},
      {'name': 'Retirement', 'color': '#8B5CF6', 'transactionType': 'goal', 'icon': 'piggyBank'},
      {'name': 'Home', 'color': '#3B82F6', 'transactionType': 'goal', 'icon': 'house'},
      {'name': 'Rent', 'color': '#F59E0B', 'transactionType': 'scheduled', 'icon': 'house'},
      {'name': 'Internet', 'color': '#F59E0B', 'transactionType': 'scheduled', 'icon': 'lightning'},
      {'name': 'Home Loan', 'color': '#6366F1', 'transactionType': 'loan', 'icon': 'house'},
      {'name': 'Personal Loan', 'color': '#6366F1', 'transactionType': 'loan', 'icon': 'money'},
    ];

    // GET EXISTING CATEGORIES TO PREVENT DUPLICATES
    final existingSnap = await categoryTypes.where('userId', isEqualTo: userId).get();
    final existingNames = existingSnap.docs
        .map((d) => (d.data() as Map<String, dynamic>)['name']?.toString().toLowerCase())
        .toSet();

    final batch = _db.batch();
    bool hasNew = false;
    for (final cat in defaults) {
      if (!existingNames.contains(cat['name']!.toLowerCase())) {
        final docRef = categoryTypes.doc();
        batch.set(docRef, {
          ...cat,
          'userId': userId,
          'createdAt': DateTime.now().millisecondsSinceEpoch,
        });
        hasNew = true;
      }
    }
    if (hasNew) await batch.commit();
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

    await userDoc(uid).update(updates);
  }

  // --- MARKETING NOTIFICATION LOGIC (SPARK PLAN FRIENDLY) ---

  Future<void> initializeNotificationConfigs() async {
    final configRef = _db.collection('notification_configs');
    
    // Use a batch to initialize all if they don't exist
    final batch = _db.batch();
    
    final configs = {
      'budget_alert': {
        'isActive': true,
        'message': "Hey {{name}}, you are about to overspend in {{category}}. Please purchase our plan so that you can stay on track!",
      },
      'savings_milestone': {
        'isActive': true,
        'threshold': 50000,
        'message': "Hey {{name}}, you achieved a great total balance of ₹{{amount}}! Now, for next month, would you actually want to achieve your goals? Purchase this plan.",
      },
      'conversion_pitch': {
        'isActive': true,
        'threshold': 5,
        'message': "Hey {{name}}, you've logged {{count}} transactions! 🚀 Our Premium users save 20% more on average by using AI insights. Ready to level up?",
      },
      'engagement_config': {
        'isActive': true,
        'message': "Master control for all background background activities.",
      },
      'daily_motivation': {
        'isActive': true,
        'message': "Good morning {{name}}! Ready to take one step closer to your financial freedom today? ☀️",
      },
      'report_reminder': {
        'isActive': true,
        'message': "Happy Sunday {{name}}! 📊 Your weekly financial summary is ready. Check your trends to plan a better week ahead!",
      }
    };

    for (var entry in configs.entries) {
      final doc = await configRef.doc(entry.key).get();
      if (!doc.exists) {
        batch.set(configRef.doc(entry.key), {
          ...entry.value,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    }
    
    await batch.commit();
  }

  Future<void> processMarketingRules(String userId, Map<String, dynamic> txData, Function(String title, String body) showNotification) async {
    try {
      debugPrint('[Marketing] Processing rules for user: $userId');
      // 1. Ensure configs exist (Auto-Setup)
      await initializeNotificationConfigs();

      // 2. Get User Info for Name
      final userSnapshot = await userDoc(userId).get();
      final userData = userSnapshot.data();
      final userName = userData?['displayName'] ?? 'there';
      final isPremium = userData?['tier'] != 'free';

      if (isPremium) {
        debugPrint('[Marketing] User is already premium. Skipping marketing rules.');
        return;
      }

      // 3. Get Rules
      final configs = await _db.collection('notification_configs').get();
      
      for (var doc in configs.docs) {
        final data = doc.data();
        if (data['isActive'] != true) continue;

        String message = data['message'] ?? '';
        message = message.replaceAll('{{name}}', userName);

        // ... (keep budget_alert and savings_milestone logic)
        
        // RULE: Conversion Pitch (Usage-based)
        if (doc.id == 'conversion_pitch') {
          final allTx = await userTransactions(userId).get();
          final count = allTx.docs.length;
          final threshold = data['threshold'] ?? 5;

          if (count == threshold) {
            message = message.replaceAll('{{count}}', count.toString());
            showNotification("Upgrade Unlock 🔓", message);
          }
        }

        // RULE: Savings Milestone
        // Guard: only fire once per threshold level — store notified milestones
        // on the user doc so duplicate calls (from multiple tx screens) never
        // re-send the same notification.
        if (doc.id == 'savings_milestone' && txData['type'] == 'income') {
          final threshold = (data['threshold'] as num?)?.toDouble() ?? 50000.0;

          final allTx = await userTransactions(userId).get();
          double totalBalance = 0;
          for (var t in allTx.docs) {
            final d = t.data() as Map<String, dynamic>;
            final amt = (d['amount'] as num?)?.toDouble() ?? 0.0;
            totalBalance += (d['type'] == 'income' ? amt : -amt);
          }

          if (totalBalance >= threshold) {
            // Determine which milestone band we're in (e.g. 50k, 100k, 150k…)
            // so the notification fires once per band, not once per transaction.
            final milestoneLevel = (totalBalance / threshold).floor() * threshold.toInt();
            final milestoneKey = 'milestone_$milestoneLevel';

            final notified = List<String>.from(userData?['notifiedMilestones'] ?? []);
            if (!notified.contains(milestoneKey)) {
              message = message.replaceAll('{{amount}}', totalBalance.toStringAsFixed(0));
              showNotification("Savings Milestone 🎉", message);
              // Record this milestone so it never fires again
              await userDoc(userId).update({
                'notifiedMilestones': FieldValue.arrayUnion([milestoneKey]),
              });
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[Marketing] Error: $e');
    }
  }
}
