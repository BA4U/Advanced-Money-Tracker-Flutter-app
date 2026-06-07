class Transaction {
  final String? id;
  final double amount;
  final String category;
  final String categoryType;
  final int date;
  final String note;
  final String type;
  final String userId;
  final String? icon;
  final String? createdBy;
  final String? createdByName;
  final String? createdByRole;
  final bool isBusinessExpense;

  Transaction({
    this.id,
    required this.amount,
    required this.category,
    required this.categoryType,
    required this.date,
    required this.note,
    required this.type,
    required this.userId,
    this.icon,
    this.createdBy,
    this.createdByName,
    this.createdByRole,
    this.isBusinessExpense = false,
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
      icon: map['icon'] as String?,
      createdBy: map['createdBy'] as String?,
      createdByName: map['createdByName'] as String?,
      createdByRole: map['createdByRole'] as String?,
      isBusinessExpense: map['isBusinessExpense'] as bool? ?? false,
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
      'isBusinessExpense': isBusinessExpense,
      if (icon != null) 'icon': icon,
      if (createdBy != null) 'createdBy': createdBy,
      if (createdByName != null) 'createdByName': createdByName,
      if (createdByRole != null) 'createdByRole': createdByRole,
    };
  }

  Transaction copyWith({
    String? id,
    double? amount,
    String? category,
    String? categoryType,
    int? date,
    String? note,
    String? type,
    String? userId,
    String? icon,
    String? createdBy,
    String? createdByName,
    String? createdByRole,
    bool? isBusinessExpense,
  }) {
    return Transaction(
      id: id ?? this.id,
      amount: amount ?? this.amount,
      category: category ?? this.category,
      categoryType: categoryType ?? this.categoryType,
      date: date ?? this.date,
      note: note ?? this.note,
      type: type ?? this.type,
      userId: userId ?? this.userId,
      icon: icon ?? this.icon,
      createdBy: createdBy ?? this.createdBy,
      createdByName: createdByName ?? this.createdByName,
      createdByRole: createdByRole ?? this.createdByRole,
      isBusinessExpense: isBusinessExpense ?? this.isBusinessExpense,
    );
  }
}
