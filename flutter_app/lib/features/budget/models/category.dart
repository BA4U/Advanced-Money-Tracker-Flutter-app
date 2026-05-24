class Category {
  final String? id;
  final String name;
  final double budgetLimit;
  final String color;
  final String? categoryType;
  final String? transactionType;
  final String userId;

  Category({
    this.id,
    required this.name,
    this.budgetLimit = 0,
    this.color = '#3B82F6',
    this.categoryType,
    this.transactionType,
    required this.userId,
  });

  factory Category.fromMap(Map<String, dynamic> map, String docId) {
    return Category(
      id: docId,
      name: map['name'] as String? ?? '',
      budgetLimit: (map['budgetLimit'] as num?)?.toDouble() ?? 0,
      color: map['color'] as String? ?? '#3B82F6',
      categoryType: map['categoryType'] as String?,
      transactionType: map['transactionType'] as String?,
      userId: map['userId'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'budgetLimit': budgetLimit,
      'color': color,
      if (categoryType != null) 'categoryType': categoryType,
      if (transactionType != null) 'transactionType': transactionType,
      'userId': userId,
    };
  }
}
