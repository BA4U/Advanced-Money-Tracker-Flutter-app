import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A member's live profile picture + name, read straight from their
/// `users/{uid}` document.
class MemberProfile {
  final String? photoURL;
  final String? displayName;
  const MemberProfile({this.photoURL, this.displayName});
}

/// Resolves a member's CURRENT photo/name by uid.
///
/// The `photoURL` snapshot stored on a workspace member is only captured at
/// join time and only for Google sign-in (it comes from the auth token's
/// `picture` claim) — so email/password members, custom-uploaded photos, and
/// anyone who changed their picture later would otherwise show a stale image or
/// just their initial. Reading the user doc directly (allowed for any signed-in
/// user by the Firestore rules) keeps every member avatar current. Cached per
/// uid while watched, so the same person across workspaces is fetched once.
final memberProfileProvider =
    FutureProvider.family<MemberProfile, String>((ref, uid) async {
  if (uid.isEmpty) return const MemberProfile();
  try {
    final doc =
        await FirebaseFirestore.instance.collection('users').doc(uid).get();
    final data = doc.data();
    return MemberProfile(
      photoURL: data?['photoURL'] as String?,
      displayName: data?['displayName'] as String?,
    );
  } catch (_) {
    return const MemberProfile();
  }
});
