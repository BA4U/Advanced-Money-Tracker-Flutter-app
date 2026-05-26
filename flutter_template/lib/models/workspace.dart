class Workspace {
  final String workspaceId;
  final String name;
  final String ownerId;
  final Map<String, String> members; // userId -> role
  final List<String> memberIds; // array for easier querying
  final DateTime createdAt;

  Workspace({
    required this.workspaceId,
    required this.name,
    required this.ownerId,
    required this.members,
    required this.memberIds,
    required this.createdAt,
  });

  factory Workspace.fromMap(Map<String, dynamic> data, String id) {
    return Workspace(
      workspaceId: id,
      name: data['name'] ?? '',
      ownerId: data['ownerId'] ?? '',
      members: Map<String, String>.from(data['members'] ?? {}),
      memberIds: List<String>.from(data['memberIds'] ?? []),
      createdAt: data['createdAt'] != null 
          ? (data['createdAt'] as dynamic).toDate() // Assuming Firestore Timestamp
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'ownerId': ownerId,
      'members': members,
      'memberIds': memberIds,
      'createdAt': createdAt,
    };
  }

  // Helper method to check role
  String? getRole(String userId) {
    return members[userId];
  }
}
