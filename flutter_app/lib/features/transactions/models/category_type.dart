class CategoryType {
  final String id;
  final String name;
  final String color;
  final String transactionType; // 'income' or 'expense'
  final String? icon;
  final double budgetLimit;

  CategoryType({
    required this.id,
    required this.name,
    required this.color,
    required this.transactionType,
    this.icon,
    this.budgetLimit = 0.0,
  });

  factory CategoryType.fromMap(Map<String, dynamic> map, String id) {
    return CategoryType(
      id: id,
      name: map['name'] as String? ?? '',
      color: map['color'] as String? ?? '#3B82F6',
      transactionType: map['transactionType'] as String? ?? 'expense',
      icon: map['icon'] as String?,
      budgetLimit: (map['budgetLimit'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'color': color,
      'transactionType': transactionType,
      'icon': icon,
      'budgetLimit': budgetLimit,
    };
  }
}
