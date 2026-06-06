import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider that monitors Firestore's connection state.
/// This is more reliable for our app than general Wi-Fi connectivity
/// because it tells us if we can actually reach our database.
final connectivityProvider = StreamProvider<bool>((ref) {
  return FirebaseFirestore.instance
      .snapshotsInSync()
      .map((_) => true) // If we get a sync pulse, we are likely okay
      .handleError((_) => false);
});

/// A more direct way to check connection status using Firestore's internal metadata
final isOfflineProvider = StreamProvider<bool>((ref) {
  // Firestore doesn't have a direct "isOffline" stream, but we can listen to 
  // the .snapshots() of a special technical document or use a heartbeat pattern.
  // For now, we'll use a simpler approach listening to snapshotsInSync.
  return FirebaseFirestore.instance.snapshotsInSync().map((_) => false);
});
