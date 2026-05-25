class Category {
  final String? id;
  final String name;
  final double budgetLimit;
  final String color;
  final String userId;
  final String? categoryType;
  final String? transactionType;

  Category({
    this.id,
    required this.name,
    required this.budgetLimit,
    required this.color,
    required this.userId,
    this.categoryType,
    this.transactionType,
  });

  factory Category.fromMap(Map<String, dynamic> map, String docId) {
    return Category(
      id: docId,
      name: map['name'] as String? ?? '',
      budgetLimit: (map['budgetLimit'] as num?)?.toDouble() ?? 0.0,
      color: map['color'] as String? ?? '#00A3FF',
      userId: map['userId'] as String? ?? '',
      categoryType: map['categoryType'] as String?,
      transactionType: map['transactionType'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'budgetLimit': budgetLimit,
      'color': color,
      'userId': userId,
      if (categoryType != null) 'categoryType': categoryType,
      if (transactionType != null) 'transactionType': transactionType,
    };
  }
}
