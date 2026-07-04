class Loan {
  final String? id;
  final String userId; // Creator's UID
  final String workspaceId; // Belonging Workspace ID
  final String name;
  final String category;
  final double totalAmount;
  final double remainingAmount;
  final double emiAmount;
  final double interestRate;
  final int startDate;
  final int endDate;
  final int nextPaymentDay; // Day of month (1-28)
  final String? bankName;
  final String? notes;
  final int createdAt;

  Loan({
    this.id,
    required this.userId,
    required this.workspaceId,
    required this.name,
    this.category = 'Personal',
    required this.totalAmount,
    required this.remainingAmount,
    required this.emiAmount,
    required this.interestRate,
    required this.startDate,
    required this.endDate,
    this.nextPaymentDay = 1,
    this.bankName,
    this.notes,
    required this.createdAt,
  });

  factory Loan.fromMap(Map<String, dynamic> map, String docId) {
    return Loan(
      id: docId,
      userId: map['userId'] as String? ?? '',
      workspaceId: map['workspaceId'] as String? ?? map['userId'] as String? ?? '',
      name: map['name'] as String? ?? '',
      category: map['category'] as String? ?? 'Personal',
      totalAmount: (map['totalAmount'] as num?)?.toDouble() ?? 0,
      remainingAmount: (map['remainingAmount'] as num?)?.toDouble() ?? 0,
      emiAmount: (map['emiAmount'] as num?)?.toDouble() ?? 0,
      interestRate: (map['interestRate'] as num?)?.toDouble() ?? 0,
      startDate: map['startDate'] as int? ?? 0,
      endDate: map['endDate'] as int? ?? 0,
      nextPaymentDay: map['nextPaymentDay'] as int? ?? 1,
      bankName: map['bankName'] as String?,
      notes: map['notes'] as String?,
      createdAt: map['createdAt'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'workspaceId': workspaceId,
      'name': name,
      'category': category,
      'totalAmount': totalAmount,
      'remainingAmount': remainingAmount,
      'emiAmount': emiAmount,
      'interestRate': interestRate,
      'startDate': startDate,
      'endDate': endDate,
      'nextPaymentDay': nextPaymentDay,
      if (bankName != null) 'bankName': bankName,
      if (notes != null) 'notes': notes,
      'createdAt': createdAt,
    };
  }

  double get progress => totalAmount > 0 ? ((totalAmount - remainingAmount) / totalAmount).clamp(0, 1) : 0;

  // --- LATE PAYMENT LOGIC ---
  
  /// Calculates the estimated late fee for a single missed EMI (2% of EMI).
  double get estimatedLateFee => emiAmount * 0.02;

  /// Calculates the monthly penalty interest (approx 2% per month on remaining balance).
  double get monthlyPenaltyInterest => remainingAmount * (0.24 / 12);

  /// Total financial impact of missing ONE payment.
  double get singleMissedPaymentImpact => estimatedLateFee + monthlyPenaltyInterest;

  /// Projected new remaining amount if the next payment is missed.
  double get projectedBalanceAfterMiss => remainingAmount + singleMissedPaymentImpact;
}
