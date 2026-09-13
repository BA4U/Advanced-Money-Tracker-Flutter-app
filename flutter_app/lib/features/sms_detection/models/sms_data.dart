class SmsData {
  final String sender;
  final String body;
  final int timestampMillis;

  SmsData({
    required this.sender,
    required this.body,
    required this.timestampMillis,
  });

  Map<String, dynamic> toJson() => {
        'sender': sender,
        'body': body,
        'timestampMillis': timestampMillis,
      };

  factory SmsData.fromJson(Map<String, dynamic> json) => SmsData(
        sender: json['sender'] as String? ?? '',
        body: json['body'] as String? ?? '',
        timestampMillis: json['timestampMillis'] as int? ?? 0,
      );
}
