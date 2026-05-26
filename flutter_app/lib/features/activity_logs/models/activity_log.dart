class ActivityLog {
  final String? id;
  final String workspaceId;
  final String userId;
  final String userName;
  final String? userEmail;
  final String action; // e.g., 'created', 'updated', 'deleted'
  final String entityType; // e.g., 'transaction', 'goal', 'workspace'
  final String entityName;
  final Map<String, dynamic>? details;
  final int timestamp;

  ActivityLog({
    this.id,
    required this.workspaceId,
    required this.userId,
    required this.userName,
    this.userEmail,
    required this.action,
    required this.entityType,
    required this.entityName,
    this.details,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() {
    return {
      'workspaceId': workspaceId,
      'userId': userId,
      'userName': userName,
      'userEmail': userEmail,
      'action': action,
      'entityType': entityType,
      'entityName': entityName,
      'details': details,
      'timestamp': timestamp,
    };
  }

  factory ActivityLog.fromMap(Map<String, dynamic> map, String id) {
    return ActivityLog(
      id: id,
      workspaceId: map['workspaceId'] ?? '',
      userId: map['userId'] ?? '',
      userName: map['userName'] ?? 'Unknown User',
      userEmail: map['userEmail'],
      action: map['action'] ?? '',
      entityType: map['entityType'] ?? '',
      entityName: map['entityName'] ?? '',
      details: map['details'] as Map<String, dynamic>?,
      timestamp: map['timestamp'] ?? 0,
    );
  }
}
