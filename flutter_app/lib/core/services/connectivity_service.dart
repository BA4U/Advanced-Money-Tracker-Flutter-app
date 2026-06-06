import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider that monitors Firestore's connection state.
/// This uses the official Firestore "connected" metadata.
final isOfflineProvider = StreamProvider<bool>((ref) {
  return FirebaseFirestore.instance
      .collection('.info')
      .doc('connected')
      .snapshots()
      .map((snapshot) => !(snapshot.data()?['connected'] ?? true));
});
