class FirebaseConstants {
  FirebaseConstants._();

  static const firebaseConfig = _FirebaseConfig(
    apiKey: 'AIzaSyD-ryKAmrdtq-CCpwliWqTJqY4TRmo-R3M',
    authDomain: 'advanced-money-tracker.firebaseapp.com',
    projectId: 'advanced-money-tracker',
    storageBucket: 'advanced-money-tracker.firebasestorage.app',
    messagingSenderId: '707018305287',
    appId: '1:707018305287:web:edcc96148ce31c1adadfa2',
    measurementId: 'G-PD82LNM0FP',
  );

  static const String usersCollection = 'users';
  static const String transactionsCollection = 'transactions';
  static const String categoriesCollection = 'categories';
  static const String categoryTypesCollection = 'categoryTypes';
  static const String goalsCollection = 'goals';
  static const String loansCollection = 'loans';
  static const String tripsCollection = 'trips';
  static const String recurringCollection = 'recurring_transactions';
  static const String workspacesCollection = 'workspaces';
  static const String workspaceInvitesCollection = 'workspace_invites';
  static const String notificationsCollection = 'notifications';
  static const String waitlistCollection = 'premium_waitlist';
}

class _FirebaseConfig {
  final String apiKey;
  final String authDomain;
  final String projectId;
  final String storageBucket;
  final String messagingSenderId;
  final String appId;
  final String measurementId;

  const _FirebaseConfig({
    required this.apiKey,
    required this.authDomain,
    required this.projectId,
    required this.storageBucket,
    required this.messagingSenderId,
    required this.appId,
    required this.measurementId,
  });
}
