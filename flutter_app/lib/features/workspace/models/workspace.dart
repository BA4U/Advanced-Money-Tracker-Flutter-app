class WorkspacePermissions {
  final bool transactions;
  final bool goals;
  final bool loans;
  final Map<String, dynamic>? rawData;

  WorkspacePermissions({
    this.transactions = true,
    this.goals = true,
    this.loans = true,
    this.rawData,
  });

  factory WorkspacePermissions.fromMap(Map<String, dynamic> map) {
    bool _parse(dynamic value) {
      if (value is bool) return value;
      if (value is Map) return value['view'] as bool? ?? true;
      return true;
    }

    return WorkspacePermissions(
      transactions: _parse(map['transactions']),
      goals: _parse(map['goals']),
      loans: _parse(map['loans']),
      rawData: map,
    );
  }

  Map<String, dynamic> toMap() {
    if (rawData != null) return rawData!;
    return {
      'transactions': transactions,
      'goals': goals,
      'loans': loans,
    };
  }
}

class Workspace {
  final String? id;
  final String name;
  final String ownerId;
  final Map<String, WorkspaceMember> members;
  final int createdAt;
  final String? invitedByName;
  final String? icon;

  Workspace({
    this.id,
    required this.name,
    required this.ownerId,
    this.members = const {},
    required this.createdAt,
    this.invitedByName,
    this.icon,
  });

  factory Workspace.fromMap(Map<String, dynamic> map, String docId) {
    final membersMap = <String, WorkspaceMember>{};
    if (map['members'] != null) {
      (map['members'] as Map<String, dynamic>).forEach((key, value) {
        membersMap[key] = WorkspaceMember.fromMap(value as Map<String, dynamic>);
      });
    }
    return Workspace(
      id: docId,
      name: map['name'] as String? ?? '',
      ownerId: map['ownerId'] as String? ?? '',
      members: membersMap,
      createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
      invitedByName: map['invitedByName'] as String?,
      icon: map['icon'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'ownerId': ownerId,
      'members': members.map((key, value) => MapEntry(key, value.toMap())),
      'createdAt': createdAt,
      if (invitedByName != null) 'invitedByName': invitedByName,
      if (icon != null) 'icon': icon,
    };
  }

  bool get isPersonal => id == ownerId;
}

class WorkspaceMember {
  final String userId;
  final String email;
  final String? displayName;
  final String? photoURL;
  final String? invitedBy;
  final String? invitedByName;
  final String? inviteId;
  final String role;
  final int joinedAt;
  final String? status;
  final WorkspacePermissions? permissions;

  WorkspaceMember({
    required this.userId,
    required this.email,
    this.displayName,
    this.photoURL,
    this.invitedBy,
    this.invitedByName,
    this.inviteId,
    this.role = 'editor',
    required this.joinedAt,
    this.status,
    this.permissions,
  });

  factory WorkspaceMember.fromMap(Map<String, dynamic> map) {
    return WorkspaceMember(
      userId: map['userId'] as String? ?? '',
      email: map['email'] as String? ?? '',
      displayName: map['displayName'] as String?,
      photoURL: map['photoURL'] as String?,
      invitedBy: map['invitedBy'] as String?,
      invitedByName: map['invitedByName'] as String?,
      inviteId: map['inviteId'] as String?,
      role: map['role'] as String? ?? 'editor',
      joinedAt: (map['joinedAt'] as num?)?.toInt() ?? 0,
      status: map['status'] as String?,
      permissions: map['permissions'] != null
          ? WorkspacePermissions.fromMap(map['permissions'] as Map<String, dynamic>)
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'email': email,
      if (displayName != null) 'displayName': displayName,
      if (photoURL != null) 'photoURL': photoURL,
      if (invitedBy != null) 'invitedBy': invitedBy,
      if (invitedByName != null) 'invitedByName': invitedByName,
      if (inviteId != null) 'inviteId': inviteId,
      'role': role,
      'joinedAt': joinedAt,
      if (status != null) 'status': status,
      if (permissions != null) 'permissions': permissions!.toMap(),
    };
  }

  bool get canEdit => role == 'owner' || role == 'admin' || role == 'editor';
  bool get canInvite => role == 'owner' || role == 'admin' || role == 'editor';
  bool get isOwner => role == 'owner';
}

class WorkspaceInvite {
  final String? id;
  final String workspaceId;
  final String workspaceName;
  final String email;
  final String role;
  final WorkspacePermissions? permissions;
  final String invitedBy;
  final String invitedByName;
  final String status;
  final String? acceptedBy;
  final int? acceptedAt;
  final int createdAt;

  WorkspaceInvite({
    this.id,
    required this.workspaceId,
    required this.workspaceName,
    required this.email,
    required this.role,
    this.permissions,
    required this.invitedBy,
    required this.invitedByName,
    required this.status,
    this.acceptedBy,
    this.acceptedAt,
    required this.createdAt,
  });

  factory WorkspaceInvite.fromMap(Map<String, dynamic> map, String docId) {
    return WorkspaceInvite(
      id: docId,
      workspaceId: map['workspaceId'] as String? ?? '',
      workspaceName: map['workspaceName'] as String? ?? '',
      email: map['email'] as String? ?? '',
      role: map['role'] as String? ?? 'viewer',
      permissions: map['permissions'] != null
          ? WorkspacePermissions.fromMap(map['permissions'] as Map<String, dynamic>)
          : null,
      invitedBy: map['invitedBy'] as String? ?? '',
      invitedByName: map['invitedByName'] as String? ?? '',
      status: map['status'] as String? ?? 'pending',
      acceptedBy: map['acceptedBy'] as String?,
      acceptedAt: (map['acceptedAt'] as num?)?.toInt(),
      createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'workspaceId': workspaceId,
      'workspaceName': workspaceName,
      'email': email,
      'role': role,
      if (permissions != null) 'permissions': permissions!.toMap(),
      'invitedBy': invitedBy,
      'invitedByName': invitedByName,
      'status': status,
      if (acceptedBy != null) 'acceptedBy': acceptedBy,
      if (acceptedAt != null) 'acceptedAt': acceptedAt,
      'createdAt': createdAt,
    };
  }
}
