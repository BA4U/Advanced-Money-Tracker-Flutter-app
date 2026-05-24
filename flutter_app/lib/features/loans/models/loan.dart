class Loan {
  final String? id;
  final String userId;
  final String name;
  final String category;
  final double totalAmount;
  final double remainingAmount;
  final double emiAmount;
  final double interestRate;
  final int startDate;
  final int endDate;
  final String? bankName;
  final String? notes;
  final int createdAt;

  Loan({
    this.id,
    required this.userId,
    required this.name,
    this.category = 'Personal',
    required this.totalAmount,
    required this.remainingAmount,
    required this.emiAmount,
    required this.interestRate,
    required this.startDate,
    required this.endDate,
    this.bankName,
    this.notes,
    required this.createdAt,
  });

  factory Loan.fromMap(Map<String, dynamic> map, String docId) {
    return Loan(
      id: docId,
      userId: map['userId'] as String? ?? '',
      name: map['name'] as String? ?? '',
      category: map['category'] as String? ?? 'Personal',
      totalAmount: (map['totalAmount'] as num?)?.toDouble() ?? 0,
      remainingAmount: (map['remainingAmount'] as num?)?.toDouble() ?? 0,
      emiAmount: (map['emiAmount'] as num?)?.toDouble() ?? 0,
      interestRate: (map['interestRate'] as num?)?.toDouble() ?? 0,
      startDate: map['startDate'] as int? ?? 0,
      endDate: map['endDate'] as int? ?? 0,
      bankName: map['bankName'] as String?,
      notes: map['notes'] as String?,
      createdAt: map['createdAt'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'name': name,
      'category': category,
      'totalAmount': totalAmount,
      'remainingAmount': remainingAmount,
      'emiAmount': emiAmount,
      'interestRate': interestRate,
      'startDate': startDate,
      'endDate': endDate,
      if (bankName != null) 'bankName': bankName,
      if (notes != null) 'notes': notes,
      'createdAt': createdAt,
    };
  }

  double get progress => totalAmount > 0 ? ((totalAmount - remainingAmount) / totalAmount).clamp(0, 1) : 0;
}
