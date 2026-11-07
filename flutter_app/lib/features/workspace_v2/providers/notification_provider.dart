import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/constants/firebase_constants.dart';
import '../../workspace/models/notification_model.dart';

final notificationsStreamProvider =
    StreamProvider.autoDispose<List<AppNotification>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return const Stream.empty();

  final firestore = ref.read(firestoreServiceProvider);
  final stream = firestore.db
      .collection(FirebaseConstants.notificationsCollection)
      .where('userId', isEqualTo: user.uid)
      .orderBy('createdAt', descending: true)
      .snapshots();

  return stream.map((snap) => snap.docs
      .map((doc) => AppNotification.fromMap(doc.data(), doc.id))
      .toList()).handleError((e) {
    debugPrint('Notifications stream error (handled): $e');
    return <AppNotification>[];
  });
});

final unreadNotificationCountProvider = Provider.autoDispose<int>((ref) {
  final async = ref.watch(notificationsStreamProvider);
  return async.when(
    data: (notes) => notes.where((n) => !n.read).length,
    loading: () => 0,
    error: (_, __) => 0,
  );
});

final markNotificationAsReadProvider =
    Provider.autoDispose<Future<void> Function(String notificationId)>((ref) {
  return (String notificationId) async {
    final firestore = ref.read(firestoreServiceProvider);
    await firestore.db
        .collection(FirebaseConstants.notificationsCollection)
        .doc(notificationId)
        .update({'read': true});
  };
});

final markAllNotificationsAsReadProvider =
    Provider.autoDispose<Future<void> Function()>((ref) {
  return () async {
    final user = ref.watch(currentUserProvider);
    if (user == null) return;
    final firestore = ref.read(firestoreServiceProvider);
    final batch = firestore.db.batch();
    final snap = await firestore.db
        .collection(FirebaseConstants.notificationsCollection)
        .where('userId', isEqualTo: user.uid)
        .where('read', isEqualTo: false)
        .get();
    for (final doc in snap.docs) {
      batch.set(doc.reference, {'read': true}, SetOptions(merge: true));
    }
    await batch.commit();
  };
});

final createNotificationProvider = Provider.autoDispose<
    Future<void> Function({
      required String userId,
      required String type,
      required String title,
      required String message,
      String? link,
      bool silent,
    })>((ref) {
  return (
      {required String userId,
      required String type,
      required String title,
      required String message,
      String? link,
      bool silent = false}) async {
    final firestore = ref.read(firestoreServiceProvider);
    await firestore.db
        .collection(FirebaseConstants.notificationsCollection)
        .add({
      'userId': userId,
      'type': type,
      'title': title,
      'message': message,
      'link': link,
      'read': false,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      // Set by callers that already deliver their own push locally, so the
      // onNotificationCreated Cloud Function records this for the in-app
      // Notification Center without ALSO firing a second FCM push a few
      // seconds later — see that function's comment for the duplicate-
      // banner bug this avoids.
      'silent': silent,
    });
  };
});
