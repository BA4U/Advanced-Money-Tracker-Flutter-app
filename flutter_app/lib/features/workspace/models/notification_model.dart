class AppNotification {
  final String? id;
  final String userId;
  final String type;
  final String title;
  final String message;
  final String? link;
  final bool read;
  final int createdAt;

  AppNotification({
    this.id,
    required this.userId,
    required this.type,
    required this.title,
    required this.message,
    this.link,
    this.read = false,
    required this.createdAt,
  });

  factory AppNotification.fromMap(Map<String, dynamic> map, String docId) {
    return AppNotification(
      id: docId,
      userId: map['userId'] as String? ?? '',
      type: map['type'] as String? ?? '',
      title: map['title'] as String? ?? '',
      message: map['message'] as String? ?? '',
      link: map['link'] as String?,
      read: map['read'] as bool? ?? false,
      createdAt: map['createdAt'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'type': type,
      'title': title,
      'message': message,
      if (link != null) 'link': link,
      'read': read,
      'createdAt': createdAt,
    };
  }
}
