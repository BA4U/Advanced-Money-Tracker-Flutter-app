class Transaction {
  final String? id;
  final double amount;
  final String category;
  final String? categoryId;
  final String categoryType;
  final int date;
  final String note;
  final String type;
  final String userId; // Creator's UID
  final String workspaceId; // Belonging Workspace ID
  final String? icon;
  final String? createdBy;
  final String? createdByName;
  final String? createdByRole;
  final bool detectedFromSms;

  Transaction({
    this.id,
    required this.amount,
    required this.category,
    this.categoryId,
    required this.categoryType,
    required this.date,
    required this.note,
    required this.type,
    required this.userId,
    required this.workspaceId,
    this.icon,
    this.createdBy,
    this.createdByName,
    this.createdByRole,
    this.detectedFromSms = false,
  });

  factory Transaction.fromMap(Map<String, dynamic> map, String docId) {
    return Transaction(
      id: docId,
      amount: (map['amount'] as num?)?.toDouble() ?? 0,
      category: map['category'] as String? ?? '',
      categoryId: map['categoryId'] as String?,
      categoryType: map['categoryType'] as String? ?? 'need',
      date: map['date'] as int? ?? 0,
      note: map['note'] as String? ?? '',
      type: map['type'] as String? ?? 'expense',
      userId: map['userId'] as String? ?? '',
      workspaceId: map['workspaceId'] as String? ?? map['userId'] as String? ?? '',
      icon: map['icon'] as String?,
      createdBy: map['createdBy'] as String?,
      createdByName: map['createdByName'] as String?,
      createdByRole: map['createdByRole'] as String?,
      detectedFromSms: map['detectedFromSms'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'amount': amount,
      'category': category,
      if (categoryId != null) 'categoryId': categoryId,
      'categoryType': categoryType,
      'date': date,
      'note': note,
      'type': type,
      'userId': userId,
      'workspaceId': workspaceId,
      if (icon != null) 'icon': icon,
      if (createdBy != null) 'createdBy': createdBy,
      if (createdByName != null) 'createdByName': createdByName,
      if (createdByRole != null) 'createdByRole': createdByRole,
      'detectedFromSms': detectedFromSms,
    };
  }
}
