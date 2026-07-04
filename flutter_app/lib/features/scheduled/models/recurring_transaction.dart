class RecurringTransaction {
  final String? id;
  final String userId; // Creator's UID
  final String workspaceId; // Belonging Workspace ID
  final double amount;
  final String category;
  final String description;
  final String type;
  final String frequency;
  final int startDate;
  final int nextDueDate;
  final bool active;
  final int lastProcessed;

  RecurringTransaction({
    this.id,
    required this.userId,
    required this.workspaceId,
    required this.amount,
    required this.category,
    required this.description,
    required this.type,
    required this.frequency,
    required this.startDate,
    required this.nextDueDate,
    this.active = true,
    this.lastProcessed = 0,
  });

  factory RecurringTransaction.fromMap(Map<String, dynamic> map, String docId) {
    return RecurringTransaction(
      id: docId,
      userId: map['userId'] as String? ?? '',
      workspaceId: map['workspaceId'] as String? ?? map['userId'] as String? ?? '',
      amount: (map['amount'] as num?)?.toDouble() ?? 0,
      category: map['category'] as String? ?? '',
      description: map['description'] as String? ?? '',
      type: map['type'] as String? ?? 'expense',
      frequency: map['frequency'] as String? ?? 'monthly',
      startDate: map['startDate'] as int? ?? 0,
      nextDueDate: map['nextDueDate'] as int? ?? 0,
      active: map['active'] as bool? ?? true,
      lastProcessed: map['lastProcessed'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'workspaceId': workspaceId,
      'amount': amount,
      'category': category,
      'description': description,
      'type': type,
      'frequency': frequency,
      'startDate': startDate,
      'nextDueDate': nextDueDate,
      'active': active,
      'lastProcessed': lastProcessed,
    };
  }

  bool get isProcessingDue {
    final now = DateTime.now().millisecondsSinceEpoch;
    return active && nextDueDate <= now;
  }
}
