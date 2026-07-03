import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'firestore_service.dart';

final authServiceProvider = Provider<AuthService>((ref) => AuthService());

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
  return ok;
});

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn();

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  Future<UserCredential> signInWithEmail(String email, String password) {
    return _auth.signInWithEmailAndPassword(email: email, password: password);
  }

  Future<UserCredential> signUpWithEmail(String email, String password) {
    return _auth.createUserWithEmailAndPassword(email: email, password: password);
  }

  Future<void> sendVerificationEmail() async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('No user logged in');
    await user.sendEmailVerification();
  }

  Future<void> signOut() async {
    if (!kIsWeb) await _googleSignIn.signOut();
    await _auth.signOut();
  }

  Future<UserCredential> signInWithGoogle() async {
    if (kIsWeb) {
      // Use Firebase's native popup for Web to avoid domain errors and package conflicts
      final GoogleAuthProvider googleProvider = GoogleAuthProvider();
      // You can add scopes if needed
      // googleProvider.addScope('https://www.googleapis.com/auth/contacts.readonly');
      return await _auth.signInWithPopup(googleProvider);
    } else {
      // Use google_sign_in package for Mobile
      final googleUser = await _googleSignIn.signIn();
      if (googleUser == null) throw Exception('Google sign-in cancelled');

      final googleAuth = await googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      return await _auth.signInWithCredential(credential);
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
    await _auth.signOut();
  }
}
