import 'dart:convert';

class DetectedSmsTransaction {
  final String id;
  final String smsSnippet;
  final String sender;
  final int receivedAt;
  final double? parsedAmount;
  final String? parsedMerchant;
  final String? parsedDate;
  final String? currency;
  final String status;
  final double confidence;
  final String? matchedPattern;
  final int createdAt;
  final DateTime? confirmedAt;
  final String? userNote;
  final String? confirmedTransactionId;
  /// All real transaction ids created for this detection — populated when
  /// auto-add is configured to fan out to more than one workspace.
  /// [confirmedTransactionId] always holds the first of these, kept for
  /// code that only ever dealt with a single target workspace (e.g. Edit).
  final List<String>? confirmedTransactionIds;
  final String smsHash;
  /// Best-effort category name guessed from the merchant text (e.g.
  /// "Groceries"). Matched against the workspace's REAL categories when
  /// confirming — never written to a transaction as-is, since it may not
  /// correspond to a category the user actually has.
  final String? suggestedCategory;

  /// 'expense' or 'income', taken straight from the parser.
  ///
  /// Direction used to be re-derived at every display site with
  /// `matchedPattern.contains('credit')`, which quietly got it wrong for
  /// every pattern typed as income whose NAME doesn't contain "credit" —
  /// `upi_collect_request` and `user_taught` among them — so money received
  /// was recorded and shown as money spent. Carrying the parser's own answer
  /// removes the guess entirely.
  ///
  /// Records written before this field existed fall back to the old
  /// derivation on read, so existing history keeps its current behaviour
  /// instead of silently flipping to expense.
  final String transactionType;

  bool get isIncome => transactionType == 'income';

  DetectedSmsTransaction({
    required this.id,
    required this.smsSnippet,
    required this.sender,
    required this.receivedAt,
    this.parsedAmount,
    this.parsedMerchant,
    this.parsedDate,
    this.currency,
    this.status = 'pending',
    this.confidence = 0.0,
    this.matchedPattern,
    int? createdAt,
    this.confirmedAt,
    this.userNote,
    this.confirmedTransactionId,
    this.confirmedTransactionIds,
    required this.smsHash,
    this.suggestedCategory,
    this.transactionType = 'expense',
  }) : createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {
        'id': id,
        'smsSnippet': smsSnippet,
        'sender': sender,
        'receivedAt': receivedAt,
        'parsedAmount': parsedAmount,
        'parsedMerchant': parsedMerchant,
        'parsedDate': parsedDate,
        'currency': currency,
        'status': status,
        'confidence': confidence,
        'matchedPattern': matchedPattern,
        'createdAt': createdAt,
        'confirmedAt': confirmedAt?.millisecondsSinceEpoch,
        'userNote': userNote,
        'confirmedTransactionId': confirmedTransactionId,
        'confirmedTransactionIds': confirmedTransactionIds,
        'smsHash': smsHash,
        'suggestedCategory': suggestedCategory,
        'transactionType': transactionType,
      };

  factory DetectedSmsTransaction.fromJson(Map<String, dynamic> json) =>
      DetectedSmsTransaction(
        id: json['id'] as String,
        smsSnippet: json['smsSnippet'] as String? ?? '',
        sender: json['sender'] as String? ?? '',
        receivedAt: json['receivedAt'] as int? ?? 0,
        parsedAmount: (json['parsedAmount'] as num?)?.toDouble(),
        parsedMerchant: json['parsedMerchant'] as String?,
        parsedDate: json['parsedDate'] as String?,
        currency: json['currency'] as String?,
        status: json['status'] as String? ?? 'pending',
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
        matchedPattern: json['matchedPattern'] as String?,
        createdAt: json['createdAt'] as int?,
        confirmedAt: json['confirmedAt'] != null
            ? DateTime.fromMillisecondsSinceEpoch(json['confirmedAt'] as int)
            : null,
        userNote: json['userNote'] as String?,
        confirmedTransactionId: json['confirmedTransactionId'] as String?,
        confirmedTransactionIds: (json['confirmedTransactionIds'] as List?)
            ?.map((e) => e as String)
            .toList(),
        smsHash: json['smsHash'] as String? ?? '',
        suggestedCategory: json['suggestedCategory'] as String?,
        // Absent on records written before this field existed — fall back to
        // the old name-sniffing rule so existing history reads the same as
        // it did yesterday rather than all flipping to expense.
        transactionType: json['transactionType'] as String? ??
            ((json['matchedPattern'] as String?)?.contains('credit') == true
                ? 'income'
                : 'expense'),
      );

  String toJsonString() => jsonEncode(toJson());

  factory DetectedSmsTransaction.fromJsonString(String jsonStr) =>
      DetectedSmsTransaction.fromJson(
          jsonDecode(jsonStr) as Map<String, dynamic>);

  DetectedSmsTransaction copyWith({
    String? status,
    DateTime? confirmedAt,
    String? userNote,
    String? confirmedTransactionId,
    List<String>? confirmedTransactionIds,
    double? parsedAmount,
    double? confidence,
    String? matchedPattern,
    String? suggestedCategory,
    String? transactionType,
  }) =>
      DetectedSmsTransaction(
        id: id,
        smsSnippet: smsSnippet,
        sender: sender,
        receivedAt: receivedAt,
        parsedAmount: parsedAmount ?? this.parsedAmount,
        parsedMerchant: parsedMerchant,
        parsedDate: parsedDate,
        currency: currency,
        status: status ?? this.status,
        confidence: confidence ?? this.confidence,
        matchedPattern: matchedPattern ?? this.matchedPattern,
        createdAt: createdAt,
        confirmedAt: confirmedAt ?? this.confirmedAt,
        userNote: userNote ?? this.userNote,
        confirmedTransactionId:
            confirmedTransactionId ?? this.confirmedTransactionId,
        confirmedTransactionIds:
            confirmedTransactionIds ?? this.confirmedTransactionIds,
        smsHash: smsHash,
        suggestedCategory: suggestedCategory ?? this.suggestedCategory,
        transactionType: transactionType ?? this.transactionType,
      );
}
