class Goal {
  final String? id;
  final String userId; // Creator's UID
  final String workspaceId; // Belonging Workspace ID
  final String name;
  final double targetAmount;
  final int targetDate;
  final int createdAt;
  final double currentSaved;
  final String? notes;
  final String? category;

  Goal({
    this.id,
    required this.userId,
    required this.workspaceId,
    required this.name,
    required this.targetAmount,
    required this.targetDate,
    required this.createdAt,
    this.currentSaved = 0,
    this.notes,
    this.category,
  });

  factory Goal.fromMap(Map<String, dynamic> map, String docId) {
    return Goal(
      id: docId,
      userId: map['userId'] as String? ?? '',
      workspaceId: map['workspaceId'] as String? ?? map['userId'] as String? ?? '',
      name: map['name'] as String? ?? '',
      targetAmount: (map['targetAmount'] as num?)?.toDouble() ?? 0,
      targetDate: map['targetDate'] as int? ?? 0,
      createdAt: map['createdAt'] as int? ?? 0,
      currentSaved: (map['currentSaved'] as num?)?.toDouble() ?? 0,
      notes: map['notes'] as String?,
      category: map['category'] as String? ?? 'general',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'workspaceId': workspaceId,
      'name': name,
      'targetAmount': targetAmount,
      'targetDate': targetDate,
      'createdAt': createdAt,
      'currentSaved': currentSaved,
      if (notes != null) 'notes': notes,
      if (category != null) 'category': category,
    };
  }

  double get progress => targetAmount > 0 ? (currentSaved / targetAmount).clamp(0, 1) : 0;

  int get daysRemaining {
    final now = DateTime.now();
    final target = DateTime.fromMillisecondsSinceEpoch(targetDate);
    return target.difference(now).inDays;
  }

  // --- GOAL TARGET LOGIC ---

  /// Calculates how much needs to be saved monthly to reach the target by the target date.
  double get monthlyRequired {
    final months = (daysRemaining / 30).clamp(1, 1200); // Minimum 1 month
    return (targetAmount - currentSaved).clamp(0, double.infinity) / months;
  }

  /// Calculates how much the monthly requirement INCREASES if you miss saving this month.
  double get missImpact {
    if (daysRemaining <= 30) return 0; // Too close to end
    final currentReq = monthlyRequired;
    final monthsNext = ((daysRemaining - 30) / 30).clamp(1, 1200);
    final nextReq = (targetAmount - currentSaved).clamp(0, double.infinity) / monthsNext;
    return nextReq - currentReq;
  }
}
