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
import '../providers/common_providers.dart';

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

  // First sign-in on this device: wait so profile + categories exist
  // before data providers start querying (prevents permission errors).
  final ok = await firestore.syncUserProfile(user);
  if (ok) {
    try {
      await prefs?.setBool(syncedKey, true);
    } catch (e) {
      debugPrint('Sync key save error: $e');
    }
  }
  _checkAndDowngradeExpiredPlan(firestore, user.uid);
  return ok;
});

/// Checks if the user's paid plan has expired and downgrades to free if so.
/// This runs on every login as a safety net — catches cases where the
/// RevenueCat webhook was missed or a manually-granted plan expired.
///
/// The downgrade itself is done by the `downgradeMyExpiredPlan` function,
/// not written from here. `tier`, `aiDailyLimit`, `planExpiresAt` and
/// `paymentStatus` are protected in firestore.rules, so the client write
/// this used to do was always denied — and the denial was swallowed, so the
/// "safety net" had never downgraded a single plan. The function re-checks
/// the expiry against the stored document, so this call cannot be used to
/// change a tier that is still valid.
Future<void> _checkAndDowngradeExpiredPlan(
    FirestoreService firestore, String uid) async {
  try {
    final doc = await firestore.userDoc(uid).get();
    final data = doc.data();
    if (data == null) return;

    final tier = data['tier'] as String? ?? 'free';
    final planExpiresAt = data['planExpiresAt'] as int?;

    if (tier != 'free' &&
        planExpiresAt != null &&
        planExpiresAt < DateTime.now().millisecondsSinceEpoch) {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('downgradeMyExpiredPlan')
          .call();
      debugPrint('[Auth] Plan expired for user $uid — downgraded to free');
    }
  } catch (e) {
    debugPrint('[Auth] Error checking plan expiry: $e');
  }
}

class AuthService {
  final Ref _ref;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn();

  AuthService(this._ref);

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  Future<UserCredential> signInWithEmail(String email, String password) async {
    final result = await _auth.signInWithEmailAndPassword(email: email, password: password);
    if (result.user != null) {
      await Purchases.logIn(result.user!.uid);
    }
    return result;
  }

  Future<UserCredential> signUpWithEmail(String email, String password) async {
    final result = await _auth.createUserWithEmailAndPassword(email: email, password: password);
    if (result.user != null) {
      await Purchases.logIn(result.user!.uid);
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
    // registered under their uid) needs to still be known.
    // Each cleanup step is strictly isolated in its own try/catch block so a
    // failure/hang in any peripheral service (FCM, RevenueCat, Google Sign-In)
    // can NEVER prevent _auth.signOut() from executing.
    try {
      await _removeFcmToken().timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('[FCM] Token removal on sign-out failed: $e');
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
    try {
      await _auth.signOut();
    } catch (e) {
      debugPrint('[FirebaseAuth] signOut failed: $e');
      rethrow;
    }
    // So the next visitor to this device (or this same user next time) sees
    // the Welcome screen again instead of skipping straight to Login forever.
    try {
      await _ref.read(hasSeenWelcomeProvider.notifier).markUnseen();
    } catch (e) {
      debugPrint('[Welcome] Resetting has_seen_welcome failed: $e');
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
        const Duration(seconds: 5),
        onTimeout: () => null,
      );
      if (token == null) return;
      // A Firestore write only completes once the server acknowledges it, so
      // offline (or a slow backend) it never completes — cap it so sign-out
      // can't be held hostage by a token cleanup.
      await FirestoreService().userDoc(uid).set({
        'fcmTokens': FieldValue.arrayRemove([token]),
      }, SetOptions(merge: true)).timeout(const Duration(seconds: 4));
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
        final googleUser = await _googleSignIn.signIn();
        if (googleUser == null) {
          debugPrint('Google Sign In cancelled by user');
          throw Exception('Google sign-in cancelled');
        }

        debugPrint('Google Sign In: User selected account: ${googleUser.email}');
        final googleAuth = await googleUser.authentication;
        debugPrint('Google Sign In: Authentication obtained');
        
        final credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );

        final result = await _auth.signInWithCredential(credential);
        debugPrint('Google Sign In: Firebase sign-in successful');
        if (result.user != null) {
          await Purchases.logIn(result.user!.uid);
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

  Future<void> deleteAccount(WidgetRef ref) async {
    final user = _auth.currentUser;
    if (user == null) return;

    final uid = user.uid; // Capture UID before deletion
    final firestore = ref.read(firestoreServiceProvider);

    // 1. Delete the Auth account first.
    // This will throw 'requires-recent-login' if the session is too old.
    try {
      await user.delete();
    } catch (e) {
      debugPrint('Auth delete error: $e');
      rethrow;
    }

    // 2. If we reach here, Auth is gone. Now clean up Firestore.
    // We don't need to be "logged in" for the service to call deleteUserAccount(uid)
    // because the service uses the Admin-like logic on the client side (batch deletes).
    try {
      await firestore.deleteUserAccount(uid);
    } catch (e) {
      // If Firestore cleanup fails after Auth is already deleted,
      // we log it, but the user is already successfully signed out/deleted.
      debugPrint('Firestore cleanup failed after auth deletion: $e');
    }

    // 3. Force sign out locally just to clear any cached tokens
    await Purchases.logOut();
    await _auth.signOut();
  }
}
