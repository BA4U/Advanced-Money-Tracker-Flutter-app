import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../constants/firebase_constants.dart';

final firebaseInitializedProvider = FutureProvider<bool>((ref) async {
  await Firebase.initializeApp(
    options: FirebaseOptions(
      apiKey: FirebaseConstants.firebaseConfig.apiKey,
      appId: FirebaseConstants.firebaseConfig.appId,
      messagingSenderId: FirebaseConstants.firebaseConfig.messagingSenderId,
      projectId: FirebaseConstants.firebaseConfig.projectId,
      authDomain: FirebaseConstants.firebaseConfig.authDomain,
      storageBucket: FirebaseConstants.firebaseConfig.storageBucket,
    ),
  );
  return true;
});
