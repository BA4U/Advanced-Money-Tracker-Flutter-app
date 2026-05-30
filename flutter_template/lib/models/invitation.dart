class Invitation {
  final String inviteId;
  final String workspaceId;
  final String invitedEmail;
  final String roleAssigned;
  final String status; // 'pending', 'accepted', 'revoked'
  final String token;
  final DateTime createdAt;

  Invitation({
    required this.inviteId,
    required this.workspaceId,
    required this.invitedEmail,
    required this.roleAssigned,
    required this.status,
    required this.token,
    required this.createdAt,
  });

  factory Invitation.fromMap(Map<String, dynamic> data, String id) {
    return Invitation(
      inviteId: id,
      workspaceId: data['workspaceId'] ?? '',
      invitedEmail: data['invitedEmail'] ?? '',
      roleAssigned: data['roleAssigned'] ?? 'Viewer',
      status: data['status'] ?? 'pending',
      token: data['token'] ?? '',
      createdAt: data['createdAt'] != null 
          ? (data['createdAt'] as dynamic).toDate() 
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'workspaceId': workspaceId,
      'invitedEmail': invitedEmail,
      'roleAssigned': roleAssigned,
      'status': status,
      'token': token,
      'createdAt': createdAt,
    };
  }
}
