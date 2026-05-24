class Workspace {
  final String? id;
  final String name;
  final String ownerId;
  final Map<String, WorkspaceMember> members;
  final int createdAt;

  Workspace({
    this.id,
    required this.name,
    required this.ownerId,
    this.members = const {},
    required this.createdAt,
  });

  factory Workspace.fromMap(Map<String, dynamic> map, String docId) {
    final membersMap = <String, WorkspaceMember>{};
    if (map['members'] != null) {
      (map['members'] as Map<String, dynamic>).forEach((key, value) {
        membersMap[key] = WorkspaceMember.fromMap(value);
      });
    }
    return Workspace(
      id: docId,
      name: map['name'] as String? ?? '',
      ownerId: map['ownerId'] as String? ?? '',
      members: membersMap,
      createdAt: map['createdAt'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'ownerId': ownerId,
      'members': members.map((key, value) => MapEntry(key, value.toMap())),
      'createdAt': createdAt,
    };
  }

  bool get isPersonal => id == ownerId;
}

class WorkspaceMember {
  final String userId;
  final String email;
  final String? displayName;
  final String role;
  final int joinedAt;
  final String? status;

  WorkspaceMember({
    required this.userId,
    required this.email,
    this.displayName,
    this.role = 'editor',
    required this.joinedAt,
    this.status,
  });

  factory WorkspaceMember.fromMap(Map<String, dynamic> map) {
    return WorkspaceMember(
      userId: map['userId'] as String? ?? '',
      email: map['email'] as String? ?? '',
      displayName: map['displayName'] as String?,
      role: map['role'] as String? ?? 'editor',
      joinedAt: map['joinedAt'] as int? ?? 0,
      status: map['status'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'email': email,
      if (displayName != null) 'displayName': displayName,
      'role': role,
      'joinedAt': joinedAt,
      if (status != null) 'status': status,
    };
  }

  bool get canEdit => role == 'owner' || role == 'admin' || role == 'editor';
  bool get canInvite => role == 'owner' || role == 'admin';
  bool get isOwner => role == 'owner';
}
