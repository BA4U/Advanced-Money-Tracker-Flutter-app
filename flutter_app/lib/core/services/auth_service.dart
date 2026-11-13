import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'firestore_service.dart';
import 'cache_service.dart';
import '../providers/common_providers.dart';
import '../../features/workspace/providers/workspace_provider.dart';

final authServiceProvider = Provider<AuthService>((ref) => AuthService(ref));

final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(authServiceProvider).authStateChanges;
});

final currentUserProvider = Provider<User?>((ref) {
  return ref.watch(authStateProvider).valueOrNull;
});

/// Provider that ensures the user profile is synced with Firestore
/// before other providers start querying data.
///
/// PERF: the blocking sync only happens the FIRST time a user signs in on a
/// device (when their profile/categories may not exist yet). After one
/// successful sync we remember it locally and refresh in the background, so
/// returning users go straight to the app with no "Initializing" screen.
///
/// SAFETY: Bound with a strict 5-second timeout. If Firestore is offline or
/// has a transient gRPC connection delay, the app will NEVER freeze on the
/// splash screen — it unlocks into the Dashboard and completes sync in the background.
final userSyncProvider = FutureProvider<bool>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return false;

  final firestore = ref.read(firestoreServiceProvider);

  SharedPreferences? prefs;
  try {
    prefs = await SharedPreferences.getInstance();
  } catch (e) {
    debugPrint('SharedPrefs init error: $e');
    prefs = null;
  }

  final syncedKey = 'profile_synced_${user.uid}';
  if (prefs?.getBool(syncedKey) == true) {
    // Already synced on this device before: don't block the UI.
    unawaited(firestore.syncUserProfile(user));
    _checkAndDowngradeExpiredPlan(firestore, user.uid);
    return true;
  }

  // First sign-in on this device: wait up to 5 seconds so profile + categories
  // exist before data providers start querying. If Firestore is transiently
  // unreachable, unblock immediately and let background sync complete.
  bool ok = false;
  try {
    ok = await firestore.syncUserProfile(user).timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        debugPrint('[userSyncProvider] Initial sync exceeded 5s — unblocking UI and continuing sync in background');
        unawaited(firestore.syncUserProfile(user));
        return true;
      },
    );
  } catch (e) {
    debugPrint('[userSyncProvider] sync error (non-fatal): $e');
    ok = true;
  }

  if (ok) {
    try {
      await prefs?.setBool(syncedKey, true);
    } catch (e) {
      debugPrint('Sync key save error: $e');
    }
  }
  _checkAndDowngradeExpiredPlan(firestore, user.uid);
  return true;
});

/// Checks if the user's paid plan has expired and downgrades to free if so.
/// This runs on every login as a safety net — catches cases where the
/// RevenueCat webhook was missed or a manually-granted plan expired.
Future<void> _checkAndDowngradeExpiredPlan(
    FirestoreService firestore, String uid) async {
  try {
    final doc = await firestore.userDoc(uid).get().timeout(const Duration(seconds: 4));
    final data = doc.data();
    if (data == null) return;

    final tier = data['tier'] as String? ?? 'free';
    final planExpiresAt = data['planExpiresAt'] as int?;

    if (tier != 'free' &&
        planExpiresAt != null &&
        planExpiresAt < DateTime.now().millisecondsSinceEpoch) {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('downgradeMyExpiredPlan')
          .call()
          .timeout(const Duration(seconds: 6));
      debugPrint('[Auth] Plan expired for user $uid — downgraded to free');
    }
  } catch (e) {
    debugPrint('[Auth] Error checking plan expiry: $e');
  }
}

class AuthService {
  final Ref _ref;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn(
    serverClientId: kIsWeb
        ? null
        : '707018305287-lr3plgu85urehdtt9kpmgm4c7vd9g3m3.apps.googleusercontent.com',
  );

  AuthService(this._ref);

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  Future<UserCredential> signInWithEmail(String email, String password) async {
    final result = await _auth
        .signInWithEmailAndPassword(email: email, password: password)
        .timeout(const Duration(seconds: 15));
    if (result.user != null) {
      try {
        await Purchases.logIn(result.user!.uid).timeout(const Duration(seconds: 5));
      } catch (e) {
        debugPrint('[Auth] RevenueCat logIn error (non-fatal): $e');
      }
    }
    return result;
  }

  Future<UserCredential> signUpWithEmail(String email, String password) async {
    final result = await _auth
        .createUserWithEmailAndPassword(email: email, password: password)
        .timeout(const Duration(seconds: 15));
    if (result.user != null) {
      try {
        await Purchases.logIn(result.user!.uid).timeout(const Duration(seconds: 5));
      } catch (e) {
        debugPrint('[Auth] RevenueCat logIn error (non-fatal): $e');
      }
    }
    return result;
  }

  Future<void> sendVerificationEmail() async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('No user logged in');
    await user.sendEmailVerification();
  }

  Future<void> signOut() async {
    // Must run before _auth.signOut() — currentUser (and the FCM token
    // registered under their uid) needs to still be known. Without this,
    // a signed-out device's token stayed in fcmTokens indefinitely, only
    // ever pruned reactively if a future send happened to fail against it.
    // Each cleanup step is isolated with a 3s timeout so a failure/hang in one
    // (e.g. FCM, RevenueCat or Google Sign-In) cannot prevent sign-out.
    try {
      await _removeFcmToken().timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('[FCM] Token cleanup failed/timed out on sign-out: $e');
    }
    try {
      await Purchases.logOut().timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('[RevenueCat] logOut on sign-out failed: $e');
    }
    if (!kIsWeb) {
      try {
        await _googleSignIn.signOut().timeout(const Duration(seconds: 3));
      } catch (e) {
        debugPrint('[GoogleSignIn] signOut failed: $e');
      }
    }
    // So the next visitor to this device (or this same user next time) sees
    // the Welcome screen again instead of skipping straight to Login forever
    try {
      await _ref.read(hasSeenWelcomeProvider.notifier).markUnseen();
    } catch (e) {
      debugPrint('[Welcome] Resetting has_seen_welcome failed: $e');
    }
    try {
      _ref.invalidate(workspaceProvider);
    } catch (_) {}
    try {
      await _auth.signOut();
    } catch (e) {
      debugPrint('[Auth] Firebase auth signOut failed: $e');
      rethrow;
    }
  }

  Future<void> _removeFcmToken() async {
    try {
      final uid = _auth.currentUser?.uid;
      if (uid == null) return;
      // getToken() has been observed to hang indefinitely (never throw) on
      // devices with denied notification permissions or missing Google Play
      // services — without a timeout that hang blocks sign-out forever.
      final token = await FirebaseMessaging.instance.getToken().timeout(
        const Duration(seconds: 3),
        onTimeout: () => null,
      );
      if (token == null) return;
      await FirestoreService().userDoc(uid).set({
        'fcmTokens': FieldValue.arrayRemove([token]),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('[FCM] Token removal on sign-out failed: $e');
    }
  }

  Future<UserCredential> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        final GoogleAuthProvider googleProvider = GoogleAuthProvider();
        return await _auth.signInWithPopup(googleProvider);
      } else {
        debugPrint('--- Starting Google Sign In ---');
        try {
          await _googleSignIn.signOut();
        } catch (_) {}

        final googleUser = await _googleSignIn.signIn();
        if (googleUser == null) {
          debugPrint('Google Sign In cancelled by user');
          throw Exception('Google sign-in cancelled');
        }

        debugPrint('Google Sign In: User selected account: ${googleUser.email}');
        final googleAuth = await googleUser.authentication;
        debugPrint(
            'Google Sign In: Auth tokens obtained -> idToken: ${googleAuth.idToken != null ? "PRESENT" : "NULL"}, accessToken: ${googleAuth.accessToken != null ? "PRESENT" : "NULL"}');
        
        final credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );

        UserCredential? result;
        Object? lastError;
        for (int attempt = 1; attempt <= 2; attempt++) {
          try {
            // Attempt 1: Full credential (idToken + accessToken)
            // Attempt 2: Pure ID-token credential (bypasses Google OAuth tokeninfo network calls)
            final cred = (attempt == 1)
                ? credential
                : GoogleAuthProvider.credential(idToken: googleAuth.idToken);

            result = await _auth
                .signInWithCredential(cred)
                .timeout(const Duration(seconds: 35));
            break;
          } catch (e) {
            lastError = e;
            debugPrint('[Auth] signInWithCredential attempt $attempt failed: $e');
            if (attempt < 2) {
              await Future.delayed(const Duration(milliseconds: 600));
            }
          }
        }
        if (result == null) {
          throw lastError ?? Exception('Authentication failed');
        }

        debugPrint('Google Sign In: Firebase sign-in successful: ${result.user?.email}');
        if (result.user != null) {
          try {
            await Purchases.logIn(result.user!.uid).timeout(const Duration(seconds: 5));
          } catch (e) {
            debugPrint('[Auth] RevenueCat logIn error (non-fatal): $e');
          }
        }
        return result;
      }
    } catch (e) {
      debugPrint('GOOGLE SIGN IN FAILED: $e');
      if (e.toString().contains('7:')) {
        throw Exception('Network error or Google Play Services not available. Please check your internet.');
      } else if (e.toString().contains('10:')) {
        throw Exception('Sign-in configuration mismatch (SHA-1). Please verify your Firebase console settings.');
      } else if (e.toString().contains('12500')) {
        throw Exception('Sign-in failed. Please ensure your device has a valid Google account.');
      }
      rethrow;
    }
  }

  Future<void> sendPasswordResetEmail(String email) {
    return _auth.sendPasswordResetEmail(email: email);
  }

  Future<void> updateProfile({String? displayName, String? photoURL}) async {
    await _auth.currentUser?.updateDisplayName(displayName);
    await _auth.currentUser?.updatePhotoURL(photoURL);
  }

  Future<bool> reauthenticate() async {
    final user = _auth.currentUser;
    if (user == null) return false;

    final isGoogle = user.providerData.any((p) => p.providerId == 'google.com');
    if (isGoogle) {
      try {
        final googleUser = await _googleSignIn.signIn();
        if (googleUser == null) return false;
        final googleAuth = await googleUser.authentication;
        final cred = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );
        await user.reauthenticateWithCredential(cred);
        return true;
      } catch (e) {
        debugPrint('[Auth] Re-auth Google error: $e');
        return false;
      }
    }
    return false;
  }

  Future<void> deleteAccount(WidgetRef ref) async {
    final user = _auth.currentUser;
    if (user == null) return;

    final uid = user.uid; // Capture UID before deletion
    final firestore = ref.read(firestoreServiceProvider);

    bool serverDeleted = false;
    // 1. First attempt: Server-Side Cloud Function with Admin SDK privileges.
    // This cleanly wipes Firestore data and Firebase Auth without client token expiry or platform channel deadlocks.
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('deleteUserAccount');
      final result = await callable.call().timeout(const Duration(seconds: 12));
      if (result.data is Map && result.data['success'] == true) {
        serverDeleted = true;
        debugPrint('[Auth] deleteUserAccount Cloud Function succeeded');
      }
    } catch (e) {
      debugPrint('[Auth] deleteUserAccount Cloud Function error: $e');
    }

    // Fallback: If cloud function wasn't reached, perform client-side deletion
    if (!serverDeleted) {
      // Wipe Firestore data first while user is authenticated
      try {
        await firestore.deleteUserAccount(uid);
      } catch (e) {
        debugPrint('[Auth] Firestore cleanup error during deleteAccount: $e');
      }

      // Re-authenticate Google if needed before delete
      final isGoogle = user.providerData.any((p) => p.providerId == 'google.com');
      if (isGoogle) {
        try {
          await reauthenticate();
        } catch (e) {
          debugPrint('[Auth] Pre-delete reauth error: $e');
        }
      }

      // Delete Auth account with timeout to prevent platform hang
      try {
        await user.delete().timeout(const Duration(seconds: 8));
      } on FirebaseAuthException catch (e) {
        if (e.code == 'requires-recent-login') {
          final reauthed = await reauthenticate();
          if (reauthed) {
            await user.delete().timeout(const Duration(seconds: 8));
          } else {
            rethrow;
          }
        } else {
          rethrow;
        }
      } catch (e) {
        debugPrint('Auth delete error: $e');
        rethrow;
      }
    }

    // So the product tour shows again if this person signs up afresh.
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('has_completed_walkthrough_$uid');
      await prefs.remove('has_completed_walkthrough');
      await prefs.remove('profile_synced_$uid');
    } catch (_) {}

    // 2. Clear local cache
    try {
      final cache = ref.read(cacheServiceProvider);
      await cache.remove('dash_tx_$uid');
      await cache.remove('dash_ws_$uid');
      await cache.remove('dash_profile_$uid');
      await cache.remove('dash_goals_$uid');
    } catch (_) {}

    // 3. Clear Google Sign-In completely (disconnect & signOut) so Play Services unbinds the account
    try {
      await _googleSignIn.disconnect();
    } catch (_) {}
    try {
      await _googleSignIn.signOut();
    } catch (_) {}

    // 4. Reset welcome state and workspace state
    try {
      await _ref.read(hasSeenWelcomeProvider.notifier).markUnseen();
    } catch (_) {}
    try {
      ref.invalidate(workspaceProvider);
    } catch (_) {}

    // 5. RevenueCat cleanup
    try {
      await Purchases.logOut().timeout(const Duration(seconds: 4));
    } catch (_) {}

    // 6. Force sign out locally to clear all cached tokens
    try {
      await _auth.signOut();
    } catch (_) {}
  }
}
