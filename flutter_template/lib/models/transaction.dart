class AppTransaction {
  final String id;
  final String workspaceId; // Scopes transaction to workspace
  final double amount;
  final String category;
  final String type; // 'income' or 'expense'
  final DateTime date;
  final String note;

  AppTransaction({
    required this.id,
    required this.workspaceId,
    required this.amount,
    required this.category,
    required this.type,
    required this.date,
    this.note = '',
  });

  factory AppTransaction.fromMap(Map<String, dynamic> data, String id) {
    return AppTransaction(
      id: id,
      workspaceId: data['workspaceId'] ?? '',
      amount: (data['amount'] ?? 0.0).toDouble(),
      category: data['category'] ?? '',
      type: data['type'] ?? 'expense',
      date: data['date'] != null 
          ? (data['date'] as dynamic).toDate() 
          : DateTime.now(),
      note: data['note'] ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'workspaceId': workspaceId,
      'amount': amount,
      'category': category,
      'type': type,
      'date': date,
      'note': note,
    };
  }
}
