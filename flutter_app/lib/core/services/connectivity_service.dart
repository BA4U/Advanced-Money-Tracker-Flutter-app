import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider that monitors internet connectivity.
/// Replaces the old Firestore-based check which was unreliable.
final isOfflineProvider = StreamProvider<bool>((ref) {
  return Connectivity().onConnectivityChanged.map((results) {
    // connectivity_plus 6.0.0+ returns List<ConnectivityResult>
    if (results.isEmpty) return true;
    return results.every((result) => result == ConnectivityResult.none);
  });
});
