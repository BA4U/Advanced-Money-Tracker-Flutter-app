class CategoryType {
  final String id;
  final String name;
  final String color;
  final String transactionType; // 'income' or 'expense'

  CategoryType({
    required this.id,
    required this.name,
    required this.color,
    required this.transactionType,
  });

  factory CategoryType.fromMap(Map<String, dynamic> map, String id) {
    return CategoryType(
      id: id,
      name: map['name'] as String? ?? '',
      color: map['color'] as String? ?? '#3B82F6',
      transactionType: map['transactionType'] as String? ?? 'expense',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'color': color,
      'transactionType': transactionType,
    };
  }
}
