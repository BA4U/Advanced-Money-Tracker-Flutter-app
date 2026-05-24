import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyD-ryKAmrdtq-CCpwliWqTJqY4TRmo-R3M',
    appId: '1:707018305287:web:edcc96148ce31c1adadfa2',
    messagingSenderId: '707018305287',
    projectId: 'advanced-money-tracker',
    authDomain: 'advanced-money-tracker.firebaseapp.com',
    storageBucket: 'advanced-money-tracker.firebasestorage.app',
    measurementId: 'G-PD82LNM0FP',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBLuowqjfzxaJyhbouIE3ColtUwUm36ofU',
    appId: '1:707018305287:android:2396e471257c982ddadfa2',
    messagingSenderId: '707018305287',
    projectId: 'advanced-money-tracker',
    storageBucket: 'advanced-money-tracker.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyD-ryKAmrdtq-CCpwliWqTJqY4TRmo-R3M',
    appId: '1:707018305287:ios:edcc96148ce31c1adadfa2', // Guessed appId for ios
    messagingSenderId: '707018305287',
    projectId: 'advanced-money-tracker',
    storageBucket: 'advanced-money-tracker.firebasestorage.app',
    iosBundleId: 'com.advancedmoneytracker.advanced_money_tracker',
  );
}
