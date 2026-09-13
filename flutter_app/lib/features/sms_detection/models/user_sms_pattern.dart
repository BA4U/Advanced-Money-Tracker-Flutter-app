import 'dart:convert';

/// A user-taught SMS format: derived from a specific message the built-in
/// parser couldn't recognize, scoped to the sender that sent it. The user
/// never writes a regex — they just confirm the amount and its type; the
/// words immediately around that amount become the matcher, so any future
/// message from the same sender following the same template auto-matches.
class UserSmsPattern {
  final String id;
  final String sender;
  final String textBefore;
  final String textAfter;
  final String transactionType; // 'expense' | 'income'
  final String? categoryHint;
  final int createdAt;

  UserSmsPattern({
    required this.id,
    required this.sender,
    required this.textBefore,
    required this.textAfter,
    required this.transactionType,
    this.categoryHint,
    int? createdAt,
  }) : createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {
        'id': id,
        'sender': sender,
        'textBefore': textBefore,
        'textAfter': textAfter,
        'transactionType': transactionType,
        'categoryHint': categoryHint,
        'createdAt': createdAt,
      };

  factory UserSmsPattern.fromJson(Map<String, dynamic> json) =>
      UserSmsPattern(
        id: json['id'] as String,
        sender: json['sender'] as String? ?? '',
        textBefore: json['textBefore'] as String? ?? '',
        textAfter: json['textAfter'] as String? ?? '',
        transactionType: json['transactionType'] as String? ?? 'expense',
        categoryHint: json['categoryHint'] as String?,
        createdAt: json['createdAt'] as int?,
      );

  String toJsonString() => jsonEncode(toJson());

  factory UserSmsPattern.fromJsonString(String jsonStr) =>
      UserSmsPattern.fromJson(jsonDecode(jsonStr) as Map<String, dynamic>);
}
