class UserProfile {
  final String uid;
  final String? email;
  final String? displayName;
  final String? photoURL;
  final String currency;
  final bool notificationsEnabled;
  final bool budgetAlerts;
  final double? monthlySavingsGoal;
  final double? monthlyEarningGoal;
  final int monthlyCycleStart;
  final bool showProjections;
  final String language;
  final String? aboutMe;
  final int createdAt;
  final int? streakCount;
  final int? lastStreakUpdate;
  final UserSubscription? subscription;

  UserProfile({
    required this.uid,
    this.email,
    this.displayName,
    this.photoURL,
    this.aboutMe,
    this.currency = 'USD',
    this.notificationsEnabled = true,
    this.budgetAlerts = true,
    this.monthlySavingsGoal,
    this.monthlyEarningGoal,
    this.monthlyCycleStart = 1,
    this.showProjections = false,
    this.language = 'en',
    required this.createdAt,
    this.streakCount,
    this.lastStreakUpdate,
    this.subscription,
  });

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      uid: map['uid'] as String? ?? '',
      email: map['email'] as String?,
      displayName: map['displayName'] as String?,
      photoURL: map['photoURL'] as String?,
      aboutMe: map['aboutMe'] as String?,
      currency: map['currency'] as String? ?? 'USD',
      notificationsEnabled: map['notificationsEnabled'] as bool? ?? true,
      budgetAlerts: map['budgetAlerts'] as bool? ?? true,
      monthlySavingsGoal: (map['monthlySavingsGoal'] as num?)?.toDouble(),
      monthlyEarningGoal: (map['monthlyEarningGoal'] as num?)?.toDouble(),
      monthlyCycleStart: map['monthlyCycleStart'] as int? ?? 1,
      showProjections: map['showProjections'] as bool? ?? false,
      language: map['language'] as String? ?? 'en',
      createdAt: map['createdAt'] as int? ?? 0,
      streakCount: map['streakCount'] as int?,
      lastStreakUpdate: map['lastStreakUpdate'] as int?,
      subscription: map['subscription'] != null
          ? UserSubscription.fromMap(map['subscription'])
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'email': email,
      'displayName': displayName,
      'photoURL': photoURL,
      'aboutMe': aboutMe,
      'currency': currency,
      'notificationsEnabled': notificationsEnabled,
      'budgetAlerts': budgetAlerts,
      'monthlySavingsGoal': monthlySavingsGoal,
      'monthlyEarningGoal': monthlyEarningGoal,
      'monthlyCycleStart': monthlyCycleStart,
      'showProjections': showProjections,
      'language': language,
      'createdAt': createdAt,
      'streakCount': streakCount,
      'lastStreakUpdate': lastStreakUpdate,
      if (subscription != null) 'subscription': subscription!.toMap(),
    };
  }
}

class UserSubscription {
  final String plan;
  final String status;
  final String? provider;
  final String? providerCustomerId;
  final String? providerSubscriptionId;

  UserSubscription({
    this.plan = 'free',
    this.status = 'inactive',
    this.provider,
    this.providerCustomerId,
    this.providerSubscriptionId,
  });

  factory UserSubscription.fromMap(Map<String, dynamic> map) {
    return UserSubscription(
      plan: map['plan'] as String? ?? 'free',
      status: map['status'] as String? ?? 'inactive',
      provider: map['provider'] as String?,
      providerCustomerId: map['providerCustomerId'] as String?,
      providerSubscriptionId: map['providerSubscriptionId'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'plan': plan,
      'status': status,
      if (provider != null) 'provider': provider,
      if (providerCustomerId != null) 'providerCustomerId': providerCustomerId,
      if (providerSubscriptionId != null) 'providerSubscriptionId': providerSubscriptionId,
    };
  }

  bool get isPremium => plan != 'free' && (status == 'active' || status == 'trialing');
}
