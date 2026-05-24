class Transaction {
  final String? id;
  final double amount;
  final String category;
  final String categoryType;
  final int date;
  final String note;
  final String type;
  final String userId;
  final String? tripId;
  final String? createdBy;
  final String? createdByName;
  final String? createdByRole;

  Transaction({
    this.id,
    required this.amount,
    required this.category,
    required this.categoryType,
    required this.date,
    required this.note,
    required this.type,
    required this.userId,
    this.tripId,
    this.createdBy,
    this.createdByName,
    this.createdByRole,
  });

  factory Transaction.fromMap(Map<String, dynamic> map, String docId) {
    return Transaction(
      id: docId,
      amount: (map['amount'] as num?)?.toDouble() ?? 0,
      category: map['category'] as String? ?? '',
      categoryType: map['categoryType'] as String? ?? 'need',
      date: map['date'] as int? ?? 0,
      note: map['note'] as String? ?? '',
      type: map['type'] as String? ?? 'expense',
      userId: map['userId'] as String? ?? '',
      tripId: map['tripId'] as String?,
      createdBy: map['createdBy'] as String?,
      createdByName: map['createdByName'] as String?,
      createdByRole: map['createdByRole'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'amount': amount,
      'category': category,
      'categoryType': categoryType,
      'date': date,
      'note': note,
      'type': type,
      'userId': userId,
      if (tripId != null) 'tripId': tripId,
      if (createdBy != null) 'createdBy': createdBy,
      if (createdByName != null) 'createdByName': createdByName,
      if (createdByRole != null) 'createdByRole': createdByRole,
    };
  }
}
