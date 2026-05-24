class Trip {
  final String? id;
  final String userId;
  final String name;
  final double budget;
  final int startDate;
  final int endDate;
  final String status;
  final int createdAt;

  Trip({
    this.id,
    required this.userId,
    required this.name,
    required this.budget,
    required this.startDate,
    required this.endDate,
    this.status = 'active',
    required this.createdAt,
  });

  factory Trip.fromMap(Map<String, dynamic> map, String docId) {
    return Trip(
      id: docId,
      userId: map['userId'] as String? ?? '',
      name: map['name'] as String? ?? '',
      budget: (map['budget'] as num?)?.toDouble() ?? 0,
      startDate: map['startDate'] as int? ?? 0,
      endDate: map['endDate'] as int? ?? 0,
      status: map['status'] as String? ?? 'active',
      createdAt: map['createdAt'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'name': name,
      'budget': budget,
      'startDate': startDate,
      'endDate': endDate,
      'status': status,
      'createdAt': createdAt,
    };
  }
}
