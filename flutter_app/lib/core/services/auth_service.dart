import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'firestore_service.dart';

final authServiceProvider = Provider<AuthService>((ref) => AuthService());

final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(authServiceProvider).authStateChanges;
});

final currentUserProvider = Provider<User?>((ref) {
  return ref.watch(authStateProvider).valueOrNull;
});

/// NEW: Provider that ensures the user profile is synced with Firestore
/// before other providers start querying data.
final userSyncProvider = FutureProvider<bool>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return false;
  
  // Call the sync service and wait for it to finish
  final firestore = ref.read(firestoreServiceProvider);
  return await firestore.syncUserProfile(user);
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
    await user.delete();

    // 2. If we reach here, Auth is gone. Now clean up Firestore.
    // We don't need to be "logged in" for the service to call deleteUserAccount(uid)
    // because the service uses the Admin-like logic on the client side (batch deletes).
    try {
      await firestore.deleteUserAccount(uid);
    } catch (e) {
      // If Firestore cleanup fails after Auth is already deleted, 
      // we log it, but the user is already successfully signed out/deleted.
      print('Firestore cleanup failed after auth deletion: $e');
    }

    // 3. Force sign out locally just to clear any cached tokens
    await _auth.signOut();
  }
}
