import '../models/detected_sms_transaction.dart';
import '../models/user_sms_pattern.dart';
import '../utils/counterparty_extractor.dart';

class ParsedTransaction {
  final double? amount;
  final String? merchant;
  final DateTime? date;
  final String? sender;
  final String? currency;
  final double confidence;
  final String type;
  final String? matchedPattern;
  final String? suggestedCategory;

  ParsedTransaction({
    this.amount,
    this.merchant,
    this.date,
    this.sender,
    this.currency,
    this.confidence = 0.0,
    this.type = 'unknown',
    this.matchedPattern,
    this.suggestedCategory,
  });
}

class SmsTransactionParser {
  final List<_SmsPattern> _patterns;
  final Map<String, String> _merchantCategoryMap;
  final List<UserSmsPattern> _userPatterns = [];

  SmsTransactionParser()
      : _patterns = _buildPatterns(),
        _merchantCategoryMap = _buildMerchantCategories();

  /// Replaces the in-memory user-taught pattern list — called once at app
  /// start with whatever's persisted in [SmsDetectionRepository].
  void loadUserPatterns(List<UserSmsPattern> patterns) {
    _userPatterns
      ..clear()
      ..addAll(patterns);
  }

  /// Makes a freshly-taught pattern effective immediately, without waiting
  /// for the next app restart to reload from storage.
  void addUserPattern(UserSmsPattern pattern) {
    _userPatterns.add(pattern);
  }

  ParsedTransaction parse(String body, String sender) {
    if (_isOtp(body)) {
      return ParsedTransaction(type: 'otp');
    }
    if (_isBalanceInquiry(body)) {
      return ParsedTransaction(type: 'balance_inquiry');
    }
    if (_isFutureIntent(body)) {
      return ParsedTransaction(type: 'future_notice');
    }

    for (final pattern in _patterns) {
      final match = pattern.regex.firstMatch(body);
      if (match != null) {
        final amount = pattern.extractAmount(match, body);
        // The pattern's own capture group is the most precise source, but
        // many bank templates have no merchant group at all — rather than
        // falling all the way back to the bank's name, dig the counterparty
        // out of the narration so the user sees who they actually paid.
        final merchant =
            pattern.extractMerchant(match, body) ?? extractCounterparty(body);
        final date = pattern.extractDate(match, body);
        final confidence = pattern.calculateConfidence(match, amount, merchant);

        final suggestedCategory = merchant != null
            ? _suggestCategory(merchant)
            : null;

        return ParsedTransaction(
          amount: amount,
          merchant: merchant,
          date: date,
          sender: sender,
          currency: pattern.currency,
          confidence: confidence,
          type: pattern.transactionType,
          matchedPattern: pattern.name,
          suggestedCategory: suggestedCategory,
        );
      }
    }

    final userMatch = _tryUserPatterns(body, sender);
    if (userMatch != null) return userMatch;

    final heuristic = _heuristicParse(body, sender);
    if (heuristic != null) return heuristic;

    return ParsedTransaction(type: 'unmatched');
  }

  /// Last-resort scoring for messages no pattern recognized. Scores on
  /// transaction-shaped signals (an amount, a debit/credit verb, an account
  /// reference, a payment-rail keyword) and is hard-capped below the
  /// auto-add threshold — the best it can do is put the message in "Needs
  /// Review" with the amount pre-filled, so a real transaction in an
  /// unknown format is one tap away instead of needing to be taught.
  ParsedTransaction? _heuristicParse(String body, String sender) {
    final amountMatch = RegExp(
      r'(?:Rs\.?|INR|₹|\$|£|€)\s*([\d,]+(?:\.\d{1,2})?)|\b([\d,]+\.\d{2})\b',
      caseSensitive: false,
    ).firstMatch(body);
    if (amountMatch == null) return null;

    final amount = _parseAmount(amountMatch.group(1) ?? amountMatch.group(2));
    if (amount == null || amount <= 0) return null;

    final lower = body.toLowerCase();
    final isDebit = _debitWords.any(lower.contains) ||
        _debitWordsHi.any(body.contains);
    final isCredit = _creditWords.any(lower.contains) ||
        _creditWordsHi.any(body.contains);

    final hasCurrency =
        RegExp(r'(?:Rs\.?|INR|₹|\$|£|€)', caseSensitive: false).hasMatch(body);
    final hasAccountRef =
        RegExp(r'\b(?:a/c|ac|acct|account|card|wallet|bal)\b',
                caseSensitive: false)
            .hasMatch(body);
    final hasRail = RegExp(
            r'\b(?:upi|imps|neft|rtgs|txn|trf|ref|utr|vpa|order\s*id)\b',
            caseSensitive: false)
        .hasMatch(body);

    double score;
    if (isDebit || isCredit) {
      score = 0.40;
    } else if (hasCurrency && (hasAccountRef || hasRail)) {
      // No verb we recognise, but a currency-marked amount sitting next to
      // account or payment-rail context. Banks phrase these endlessly many
      // ways and we'll never enumerate them all — better to surface it for
      // one tap in "Needs Review" than bury it in Unrecognized, which is
      // where every unlisted wording used to disappear.
      score = 0.36;
    } else {
      return null;
    }

    if (hasAccountRef) score += 0.06;
    if (hasRail) score += 0.09;
    if (hasCurrency) score += 0.05;
    // A UPI handle (someone@okhdfcbank) appears in the message BODY. An
    // earlier version tested `sender`, which for SMS is a shortcode like
    // "AD-ICICIT-S" or a phone number and can never contain one, so that
    // signal never fired.
    if (RegExp(r'\b[\w.\-]+@[a-z]{3,}\b', caseSensitive: false)
        .hasMatch(body)) {
      score += 0.02;
    }

    // Marketing copy borrows transaction vocabulary constantly ("recharge
    // now and get ₹50 cashback"), and widening the verb list above makes
    // that worse. Push promotional wording back down so Needs Review stays
    // worth reading rather than becoming the new dumping ground.
    // 0.15 rather than 0.10: enough to drop a pure marketing message ("recharge
    // now, get cashback, limited time") below the review threshold entirely,
    // while a real alert — which also scores on account and rail context —
    // stays comfortably inside it even with a "T&C apply" tail.
    final hasPromo = _promoWords.any(lower.contains);
    if (hasPromo) score -= 0.15;

    if (score < 0.30) return null;

    // A genuine transaction-shaped message: a debit/credit verb + an amount
    // + at least one piece of account/rail context, with no promotional
    // wording. Such a message is indistinguishable from a confirmed bank
    // alert in a format we don't have a template for — so it should be
    // auto-added instead of sitting in "Needs Review" at 50-59% forever.
    //
    // Deliberately does NOT require `hasCurrency` here: a resolvable amount
    // is already guaranteed (parse() returns null above otherwise), and UPI/
    // person-to-person alerts routinely write the amount as a bare decimal
    // ("500.00 sent to Kirana Stores via 1234567") with no ₹/Rs/INR symbol.
    // Requiring the symbol quietly demoted exactly those clear transactions
    // to 55% and "Needs Review".
    final strongTransaction = (isDebit || isCredit) &&
        (hasAccountRef || hasRail) &&
        !hasPromo;

    double confidence = score;
    if (strongTransaction) {
      // These read exactly like a confirmed bank alert with no template,
      // so treat them as certain (>= the 0.85 badge line in
      // detected_transaction_tile.dart) rather than a noisy 65-70% that
      // makes the user second-guess an unambiguous UPI/SMS transaction.
      confidence = 0.90;
    } else if (score > 0.59) {
      // Existing guardrail: a weaker guess must never silently write a real
      // transaction, only ask for review.
      confidence = 0.59;
    }

    final treatAsCredit = isCredit && !isDebit;
    final merchant = extractCounterparty(body);

    return ParsedTransaction(
      amount: amount,
      merchant: merchant,
      sender: sender,
      currency: 'INR',
      confidence: confidence,
      type: treatAsCredit ? 'income' : 'expense',
      matchedPattern: treatAsCredit ? 'heuristic_credit' : 'heuristic_debit',
      suggestedCategory: merchant != null ? _suggestCategory(merchant) : null,
    );
  }

  /// Matches messages against user-taught patterns: scoped to the exact
  /// sender that sent the original teaching example, with the amount found
  /// between the confirmed surrounding words — no regex authoring required
  /// from the user, since every SMS from the same bank/sender shortcode
  /// follows the same fixed template.
  ParsedTransaction? _tryUserPatterns(String body, String sender) {
    final normalizedSender = _normalizeSender(sender);
    for (final p in _userPatterns) {
      final normalizedPatternSender = _normalizeSender(p.sender);
      if (normalizedPatternSender != normalizedSender) {
        continue;
      }
      final before = RegExp.escape(p.textBefore.trim());
      final after = RegExp.escape(p.textAfter.trim());
      final regex = RegExp(
        '$before\\s*([\\d,]+\\.?\\d*)\\s*$after',
        caseSensitive: false,
      );
      final match = regex.firstMatch(body);
      if (match == null) continue;

      final amount = _parseAmount(match.group(1));
      if (amount == null) continue;

      return ParsedTransaction(
        amount: amount,
        merchant: extractCounterparty(body),
        date: null,
        sender: sender,
        currency: 'INR',
        confidence: 0.9,
        type: p.transactionType,
        matchedPattern: 'user_taught',
        suggestedCategory: p.categoryHint,
      );
    }
    return null;
  }

  /// Normalizes a sender ID so a taught pattern still matches when the same
  /// bank arrives via a different telecom route. Indian SMS headers carry a
  /// 2–3 letter operator prefix and often a single-letter suffix around the
  /// real sender code, and these vary per message for the SAME bank —
  /// "AD-ICICIT-S" and "JD-ICICIT-S" both come from ICICI. Stripping those
  /// (same approach as [prettyBankName]) collapses both to "icicit"; without
  /// it a pattern taught from one header silently fails on the other.
  String _normalizeSender(String sender) {
    var cleaned = sender.toUpperCase().trim();
    cleaned = cleaned.replaceAll(RegExp(r'^[A-Z]{2,3}-'), '');
    cleaned = cleaned.replaceAll(RegExp(r'-[A-Z]$'), '');
    cleaned = cleaned.replaceAll(RegExp(r'[^A-Z0-9]'), '');
    // A header that was nothing but prefix/suffix noise (or a bare phone
    // number that got stripped to nothing) falls back to the raw value so
    // distinct senders never collapse into one empty key.
    if (cleaned.isEmpty) {
      return sender.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase();
    }
    return cleaned.toLowerCase();
  }

  DetectedSmsTransaction toDetectedTransaction(
      String body, String sender, int timestampMillis) {
    final parsed = parse(body, sender);
    final hash = _hashSms(sender, body);

    return DetectedSmsTransaction(
      id: '${DateTime.now().millisecondsSinceEpoch}_${hash.substring(0, 8)}',
      smsSnippet: body,
      sender: sender,
      receivedAt: timestampMillis,
      parsedAmount: parsed.amount,
      parsedMerchant: parsed.merchant,
      parsedDate: parsed.date?.toIso8601String(),
      currency: parsed.currency,
      confidence: parsed.confidence,
      matchedPattern: parsed.matchedPattern,
      smsHash: hash,
      suggestedCategory: parsed.suggestedCategory,
      transactionType: parsed.type == 'income' ? 'income' : 'expense',
    );
  }

  bool _isOtp(String body) {
    return RegExp(r'\bOTP\b', caseSensitive: false).hasMatch(body) &&
        RegExp(r'\b(?:valid|expires|expire|minute)\b',
                caseSensitive: false)
            .hasMatch(body);
  }

  /// True for messages that ANNOUNCE money that hasn't moved yet — an
  /// upcoming SIP, an EMI falling due, a mandate about to be presented.
  ///
  /// These read almost exactly like a real debit alert (bank sender, amount,
  /// account number, "debited") and used to sail through as transactions,
  /// double-counting the spend: once when the notice arrived and again when
  /// the money actually left. Nothing is recorded here — the real debit SMS
  /// arrives on the due date and is detected normally then.
  ///
  /// Deliberately conservative about the reverse mistake. A genuine alert
  /// often carries a forward-looking tail ("Rs.5000 debited... next EMI due
  /// on 05-09"), so the future clauses are stripped out first and the
  /// message only counts as a notice if nothing in what REMAINS reports a
  /// completed movement.
  bool _isFutureIntent(String body) {
    final hasFutureMarker = _futureModal.hasMatch(body) ||
        _dueMarkers.hasMatch(body) ||
        _maintainBalance.hasMatch(body) ||
        _paymentRequest.hasMatch(body);
    if (!hasFutureMarker) return false;

    final remainder = body
        .replaceAll(_futureModal, ' ')
        .replaceAll(_dueMarkers, ' ')
        .replaceAll(_maintainBalance, ' ')
        .replaceAll(_paymentRequest, ' ');
    return !_completedMarkers.hasMatch(remainder);
  }

  bool _isBalanceInquiry(String body) {
    return RegExp(
            r'\b(?:available\s+balance|avl\s+bal|current\s+balance|your\s+(?:account|a/c)\s+balance)\b',
            caseSensitive: false)
        .hasMatch(body);
  }

  String _suggestCategory(String merchant) {
    final lower = merchant.toLowerCase();
    for (final entry in _merchantCategoryMap.entries) {
      if (lower.contains(entry.key)) {
        return entry.value;
      }
    }
    return 'Other';
  }

  String _hashSms(String sender, String body) {
    final input = '$sender|$body';
    final bytes = input.codeUnits;
    int hash = 0;
    for (final byte in bytes) {
      hash = ((hash << 5) - hash) + byte;
      hash = hash & hash;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }
}

class _SmsPattern {
  final String name;
  final RegExp regex;
  final String currency;
  final String transactionType;
  final double Function(RegExpMatch match, double? amount, String? merchant)
      calculateConfidence;
  final double? Function(RegExpMatch match, String body) extractAmount;
  final String? Function(RegExpMatch match, String body) extractMerchant;
  final DateTime? Function(RegExpMatch match, String body) extractDate;

  const _SmsPattern({
    required this.name,
    required this.regex,
    this.currency = 'INR',
    this.transactionType = 'expense',
    required this.calculateConfidence,
    required this.extractAmount,
    required this.extractMerchant,
    required this.extractDate,
  });
}

/// "Rs X WILL BE debited" — the money hasn't moved. Covers the modal forms
/// Indian banks and fund houses actually use for SIP/EMI/mandate notices.
final _futureModal = RegExp(
  r'\b(?:will|shall|would|may|going\s+to|is\s+to|are\s+to|due\s+to|to)\s+be\s+'
  r'(?:auto[\s-]?)?(?:debited|deducted|charged|presented|withdrawn|processed|'
  r'collected|deducted)\b',
  caseSensitive: false,
);

/// Due-date language: the payment is scheduled, not made.
final _dueMarkers = RegExp(
  r'\b(?:due\s+on|due\s+date|payment\s+due|amount\s+due|is\s+due|becomes\s+due|'
  r'falls\s+due|scheduled\s+(?:on|for)|upcoming\s+\w+|'
  r'next\s+(?:emi|sip|installment|instalment|payment|due|debit))\b',
  caseSensitive: false,
);

/// Bills and insurers ASKING to be paid — "Pay LIC premium Rs.1680 before
/// 09/08/2026", "Clicknpay now to avoid policy lapsation". No money has
/// moved; the amount is what's owed. These carry a bank-ish sender, a
/// currency amount and a date, so without this they score as real spends.
final _paymentRequest = RegExp(
  r'\b(?:pay|clicknpay|click\s*n\s*pay)\s+'
  r'(?:now|online|before|your|via|at|through|premium|bill)\b'
  r'|\b(?:please|kindly|you\s+can|do)\s+pay\b'
  r'|\bpay\s+(?:\w+\s+){0,3}premium\b'
  r'|\b(?:lapsation|lapse|overdue|outstanding\s+(?:amount|due))\b'
  r'|\bbefore\s+\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4}\b'
  // "Pl ignore, if paid" / "if already paid" — a CONDITIONAL past tense that
  // would otherwise satisfy the completed-movement check below and drag the
  // whole reminder back in as a real spend.
  r'|\b(?:if|already)\s+(?:already\s+)?paid\b',
  caseSensitive: false,
);

/// "Please maintain sufficient balance" — only ever said BEFORE a debit.
final _maintainBalance = RegExp(
  r'\b(?:maintain|ensure|keep|have)\s+(?:sufficient|adequate|enough|required)\s+'
  r'(?:balance|funds|amount)\b',
  caseSensitive: false,
);

/// Past-tense money movement. Checked against the message with the future
/// clauses already removed, so "will be debited" can't satisfy it.
final _completedMarkers = RegExp(
  r'\b(?:debited|credited|withdrawn|deducted|spent|paid|transferred|received|'
  r'purchased|recharged|deposited|refunded|reversed|settled)\b',
  caseSensitive: false,
);

/// Money-movement vocabulary for the heuristic tier. Deliberately broad:
/// anything matched here only reaches "Needs Review", never auto-add, so the
/// cost of a false positive is one dismissal while the cost of a miss is a
/// transaction silently disappearing into the unrecognized list.
const _debitWords = [
  'debited', 'debit', 'spent', 'paid', 'payment', 'withdrawn', 'withdrawal',
  'purchase', 'purchased', 'sent', 'transferred', 'transfer', 'deducted',
  'charged', 'billed', 'recharge', 'recharged', 'autopay', 'auto-debit',
  'autodebit', 'emi', 'towards', 'towards your', 'towards a/c',
];
const _creditWords = [
  'credited', 'credit', 'received', 'deposited', 'deposit', 'refund',
  'refunded', 'reversed', 'reversal', 'cashback', 'settled', 'added to',
];

/// Hindi/Devanagari equivalents — matched case-sensitively against the raw
/// body since `toLowerCase()` is meaningless for this script. Indian banks
/// and telcos routinely send transaction confirmations in Hindi, and those
/// were previously invisible to every tier of the parser.
const _debitWordsHi = [
  'डेबिट', 'भुगतान', 'रिचार्ज', 'निकाला', 'निकासी', 'भेजा', 'भेजे', 'कटौती', 'काटे',
];
const _creditWordsHi = [
  'क्रेडिट', 'जमा', 'प्राप्त', 'मिला', 'वापस',
];

/// Promotional vocabulary. Presence of these pulls the score down rather
/// than excluding outright, since real bank alerts occasionally carry a
/// marketing tail after the transaction detail.
const _promoWords = [
  'offer', 'avail', 'hurry', 'discount', 'coupon', 'buy now', 'click here',
  'limited time', 'save up to', 'apply now', 'lowest price', 'sale ends',
  't&c apply', 'terms apply',
];

List<_SmsPattern> _buildPatterns() {
  return [
    _SmsPattern(
      name: 'hdfc_debit',
      regex: RegExp(
          r'Rs\.?\s*([\d,]+\.?\d*)\s*debited\s+from\s+A/c\s+\S+\s+on\s+([\d\-/]+)\s+at\s+(.+)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.92 : 0.85,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(3)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(2)),
    ),
    _SmsPattern(
      name: 'sbi_debit',
      regex: RegExp(
          r'INR\s*([\d,]+\.?\d*)\s*debited\s+from\s+A/c\s+\S+\s+on\s+([\d\-/]+)\s+at\s+(.+?)(?:\s+Avl|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.92 : 0.85,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(3)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(2)),
    ),
    _SmsPattern(
      name: 'icici_card',
      regex: RegExp(
          r'Rs\s*([\d,]+\.?\d*)\s*spent\s+on\s+ICICI.*?Card\s+\S+\s+at\s+(.+?)\s+on\s+([\d\s\w,]+?)(?:\s*\.\s*Avl|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.9 : 0.82,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'axis_debit',
      regex: RegExp(
          r'INR\s*([\d,]+\.?\d*)\s*debited\s+at\s+(.+?)\s+on\s+([\d\s\w,]+?)(?:\s*\.\s*(?:Avail|Card)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.88 : 0.8,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'upi_payment',
      regex: RegExp(
          r'Rs\.?\s*([\d,]+\.?\d*)\s*(?:paid|debited)\s+to\s+(.+?)\s+via\s+UPI',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.87 : 0.8,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'upi_credit',
      regex: RegExp(
          r'Rs\.?\s*([\d,]+\.?\d*)\s*(?:received|credited)\s+from\s+(.+?)\s+via\s+UPI',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.87 : 0.8,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'kotak_debit',
      regex: RegExp(
          r'Rs\.?\s*([\d,]+\.?\d*)\s*debited\s+from\s+Kotak\s+A/c\s+\S+\s+at\s+(.+?)(?:\s+on\s+([\d\-/]+))?',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.9 : 0.82,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'pnb_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹|INR)\s*([\d,]+\.?\d*)\s*(?:debited|withdrawn)\s+from\s+A/c\s+\S+\s+(?:at|on)\s+(.+?)(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'canara_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹|INR)\s*([\d,]+\.?\d*)\s*(?:debited|withdrawn)\s+from\s+A/c\s+\S+\s+(?:at|on)\s+(.+?)(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'union_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹|INR)\s*([\d,]+\.?\d*)\s*(?:debited|withdrawn)\s+from\s+A/c\s+\S+\s+(?:at|on)\s+(.+?)(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'bob_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹|INR)\s*([\d,]+\.?\d*)\s*(?:debited|withdrawn)\s+from\s+A/c\s+\S+\s+(?:at|on)\s+(.+?)(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'central_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹|INR)\s*([\d,]+\.?\d*)\s*(?:debited|withdrawn)\s+from\s+A/c\s+\S+\s+(?:at|on)\s+(.+?)(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'idfc_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:debited|spent)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'rbl_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:debited|spent)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'federal_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:debited|spent)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'southindian_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:debited|spent)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'karnataka_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:debited|spent)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'yesbank_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:debited|spent)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'indusind_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:debited|spent)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'bandhan_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:debited|spent)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'equitas_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:debited|spent)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'indianbank_debit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:debited|spent)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),

    _SmsPattern(
      name: 'idfc_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'rbl_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'federal_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'southindian_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'karnataka_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'indusind_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'yesbank_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'bandhan_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'indianbank_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'canara_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'unionbank_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'pnb_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'bob_credit',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+(?:from|at)\s+(.+?)(?:\s+on\s+([\d\s\w,]+?))?(?:\s*\.\s*(?:Avl|Bal|Available)|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'generic_indian_debit',
      regex: RegExp(
          r'(?:Rs\.?|INR|₹)\s*([\d,]+\.?\d*)\s*(?:debited|spent|paid|payment\s+of)',
          caseSensitive: false),
      currency: 'INR',
      // A matched "Rs X debited/spent/paid" phrase is itself strong evidence
      // of a real transaction — confidence shouldn't collapse just because a
      // merchant name couldn't be extracted from this bank's SMS wording.
      calculateConfidence: (m, amt, merchant) =>
          amt != null ? 0.85 : 0.3,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => extractCounterparty(body),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'generic_indian_credit',
      regex: RegExp(
          r'(?:Rs\.?|INR|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received|deposited)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null ? 0.85 : 0.3,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => extractCounterparty(body),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'us_spent',
      regex: RegExp(
          r'\$\s*([\d,]+\.\d{2})\s*(?:spent|purchase|charge|payment|paid|transaction)(?:\s+of)?\s+(?:at|to|from|with)\s+(.+?)(?:\s+on\s+(.+?))?(?:\s*\.\s*(?:Your|Card|Avail|\$|$))',
          caseSensitive: false),
      currency: 'USD',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.88 : 0.8,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'uk_spent',
      regex: RegExp(
          r'£\s*([\d,]+\.\d{2})\s*(?:spent?t|purchase|payment|paid|transaction)(?:\s+of)?\s+(?:at|to|from|with)\s+(.+?)(?:\s+on\s+(.+?))?(?:\s*\.\s*|$)',
          caseSensitive: false),
      currency: 'GBP',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.88 : 0.8,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'eu_spent',
      regex: RegExp(
          r'€\s*([\d,]+\.\d{2})\s*(?:spent|purchase|payment|paid|transaction|ausgegeben|bezahlt|zahlung)(?:\s+of)?\s+(?:at|to|from|with|bei|an)\s+(.+?)(?:\s+on\s+(.+?))?(?:\s*\.\s*|$)',
          caseSensitive: false),
      currency: 'EUR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.88 : 0.8,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'generic_usd',
      regex: RegExp(
          r'(?:PURCHASE|CHARGE|PAYMENT|SALE)\s+(?:of|for|at)?\s*\$?([\d,]+\.\d{2})\s+(?:at|to|from|with)\s+(.+?)(?:\s+on\s+(.+?))?(?:\s*\.|$)',
          caseSensitive: false),
      currency: 'USD',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.86 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'card_transaction',
      regex: RegExp(
          r'(?:Visa|Mastercard|Amex|Discover).*?(?:\$|€|£|₹)\s*([\d,]+\.?\d*)\s*(?:at|to|from|with)\s+(.+?)(?:\s+on\s+(.+?))?(?:\s*\.|$)',
          caseSensitive: false),
      currency: 'USD',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.75,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'paytm_payment',
      regex: RegExp(
          r'₹\s*([\d,]+\.?\d*)\s*(?:paid|sent)\s+to\s+(.+?)(?:\s+on\s+(.+?))?(?:\s*\.\s*(?:Ref|\s*$))',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.82 : 0.75,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'phonepe_payment',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:paid|debited)\s+(?:to|for)\s+(.+?)(?:\s+(?:on|via)\s+(?:PhonePe|UPI))',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.83 : 0.76,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'gpay_payment',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:paid|sent)\s+(?:to|for)\s+(.+?)(?:\s+(?:using|via)\s+(?:Google\s*Pay|GPay))',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.83 : 0.76,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'amazonpay_payment',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:paid|sent)\s+(?:to|for)\s+(.+?)(?:\s+(?:using|via)\s+Amazon\s*Pay)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.83 : 0.76,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'navi_upi_payment',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:paid|sent)\s+(?:to|for)\s+(.+?)(?:\s+(?:using|via)\s+Navi)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.83 : 0.76,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'bhim_upi_payment',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:paid|sent)\s+(?:to|for)\s+(.+?)(?:\s+(?:using|via)\s+BHIM)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.83 : 0.76,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'upi_generic_payment',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:paid|sent|transferred)\s+(?:to|for)\s+(.+?)(?:\s+(?:via|using|on)\s+UPI|\s+UPI\s+(?:Ref|UTR):\s*[\w\d]+)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.8 : 0.72,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'upi_collect_request',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:received|credited)\s+from\s+(.+?)(?:\s+(?:via|using|on)\s+UPI|\s+UPI\s+(?:Ref|UTR):\s*[\w\d]+)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.8 : 0.72,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'upi_ref_number',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:paid|sent|received|credited|debited)\s+(?:to|for|from)\s+(.+?)(?:\s+UPI\s+(?:Ref|UTR|RefNo)\s*:?\s*[\w\d]+)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.82 : 0.75,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'phonepe_payment_enhanced',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:paid|sent|debited)\s+(?:to|for)\s+(.+?)(?:\s+(?:on|via|using)\s+PhonePe|\s+PhonePe\s+(?:Ref|UTR)\s*:?\s*[\w\d]+)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'gpay_payment_enhanced',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:paid|sent|debited)\s+(?:to|for)\s+(.+?)(?:\s+(?:on|via|using)\s+(?:Google\s*Pay|GPay)|\s+GPAY\s+(?:Ref|UTR)\s*:?\s*[\w\d]+)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'paytm_payment_enhanced',
      regex: RegExp(
          r'(?:Rs\.?|₹)\s*([\d,]+\.?\d*)\s*(?:paid|sent|debited)\s+(?:to|for)\s+(.+?)(?:\s+(?:on|via|using)\s+Paytm|\s+Paytm\s+(?:Ref|UTR)\s*:?\s*[\w\d]+)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.85 : 0.78,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'generic_upi_debit_shortcode',
      regex: RegExp(
          r'(?:Rs\.?|₹|INR)\s*([\d,]+\.?\d*)\s*(?:debited|paid|sent)\s+(?:to|@)\s*([\w\.\-]+@[\w\.\-]+)',
          caseSensitive: false),
      currency: 'INR',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.82 : 0.75,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'generic_upi_credit_shortcode',
      regex: RegExp(
          r'(?:Rs\.?|₹|INR)\s*([\d,]+\.?\d*)\s*(?:credited|received)\s+from\s+(?:@)?\s*([\w\.\-]+@[\w\.\-]+)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.82 : 0.75,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),
    _SmsPattern(
      name: 'monzo_uk',
      regex: RegExp(
          r'(?:Card\s+payment|Paid|Payment)\s+of?\s*£\s*([\d,]+\.\d{2})\s+(?:at|to)\s+(.+?)(?:\s+on\s+(.+?))?(?:\s*\.\s*(?:Available|$))',
          caseSensitive: false),
      currency: 'GBP',
      calculateConfidence: (m, amt, merchant) =>
          amt != null && merchant != null ? 0.9 : 0.82,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => _parseDate(m.group(3)),
    ),
    _SmsPattern(
      name: 'generic_upi_credit',
      regex: RegExp(
          r'(?:Rs\.?|INR|₹)\s*([\d,]+\.?\d*)\s*(?:credited|received)(?:\s+from)?\s+(.+?)(?:\s+via\s+UPI|\s+from\s+UPI|\s*$)',
          caseSensitive: false),
      currency: 'INR',
      transactionType: 'income',
      calculateConfidence: (m, amt, merchant) => 0.8,
      extractAmount: (m, body) => _parseAmount(m.group(1)),
      extractMerchant: (m, body) => m.group(2)?.trim(),
      extractDate: (m, body) => null,
    ),

  ];
}

Map<String, String> _buildMerchantCategories() {
  return {
    'big bazaar': 'Groceries',
    'reliance fresh': 'Groceries',
    'reliance smart': 'Groceries',
    'dmart': 'Groceries',
    'd\'mart': 'Groceries',
    'more': 'Groceries',
    'nature\'s basket': 'Groceries',
    'grofers': 'Groceries',
    'blinkit': 'Groceries',
    'zepto': 'Groceries',
    'instamart': 'Groceries',
    'jj mart': 'Groceries',
    'zomato': 'Food & Dining',
    'swiggy': 'Food & Dining',
    'domino\'s': 'Food & Dining',
    'pizza hut': 'Food & Dining',
    'kfc': 'Food & Dining',
    'mcdonald\'s': 'Food & Dining',
    'mcdonalds': 'Food & Dining',
    'subway': 'Food & Dining',
    'dunkin': 'Food & Dining',
    'starbucks': 'Food & Dining',
    'dineout': 'Food & Dining',
    'eazydiner': 'Food & Dining',
    'amazon': 'Shopping',
    'flipkart': 'Shopping',
    'myntra': 'Shopping',
    'ajio': 'Shopping',
    'nykaa': 'Shopping',
    'meesho': 'Shopping',
    'tatacliq': 'Shopping',
    'croma': 'Shopping',
    'vijay sales': 'Shopping',
    'amazon pay': 'Shopping',
    'indian oil': 'Transport',
    'bpcl': 'Transport',
    'bharat petroleum': 'Transport',
    'hpcl': 'Transport',
    'hindustan petroleum': 'Transport',
    'shell': 'Transport',
    'uber': 'Transport',
    'ola': 'Transport',
    'rapido': 'Transport',
    'irctc': 'Transport',
    'redbus': 'Transport',
    'makemytrip': 'Travel',
    'goibibo': 'Travel',
    'ixigo': 'Travel',
    'mmt': 'Travel',
    'cleartrip': 'Travel',
    'oyo': 'Travel',
    'netflix': 'Entertainment',
    'amazon prime': 'Entertainment',
    'hotstar': 'Entertainment',
    'disney+': 'Entertainment',
    'jiohotstar': 'Entertainment',
    'sony liv': 'Entertainment',
    'ze5': 'Entertainment',
    'zee5': 'Entertainment',
    'spotify': 'Entertainment',
    'gaana': 'Entertainment',
    'wynk': 'Entertainment',
    'jiotv': 'Entertainment',
    'youtube premium': 'Entertainment',
    'youtube music': 'Entertainment',
    'bookmyshow': 'Entertainment',
    'book my show': 'Entertainment',
    'airtel': 'Bills & Utilities',
    'jio': 'Bills & Utilities',
    'vi': 'Bills & Utilities',
    'vodafone idea': 'Bills & Utilities',
    'bsnl': 'Bills & Utilities',
    'electricity': 'Bills & Utilities',
    'water bill': 'Bills & Utilities',
    'gas bill': 'Bills & Utilities',
    'broadband': 'Bills & Utilities',
    '1mg': 'Health & Medical',
    'practo': 'Health & Medical',
    'pharmeasy': 'Health & Medical',
    'netmeds': 'Health & Medical',
    'apollo pharmacy': 'Health & Medical',
    'cult.fit': 'Health & Medical',
    'cultfit': 'Health & Medical',
    'fitpass': 'Health & Medical',
    'byju\'s': 'Education',
    'unacademy': 'Education',
    'coursera': 'Education',
    'udemy': 'Education',
    'upgrad': 'Education',
  };
}

double? _parseAmount(String? raw) {
  if (raw == null) return null;
  String cleaned = raw.replaceAll(',', '');
  return double.tryParse(cleaned);
}

DateTime? _parseDate(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();

  try {
    return DateTime.parse(trimmed);
  } catch (_) {}

  final formats = [
    RegExp(r'(\d{2})[-/](\d{2})[-/](\d{4})'),
    RegExp(r'(\d{2})[-/](\d{2})[-/](\d{2})'),
    RegExp(r'(\d{2})\s+(\w{3})\s+(\d{4})'),
    RegExp(r'(\d{2})\s+(\w{3})\s+(\d{2})'),
  ];

  for (final format in formats) {
    final match = format.firstMatch(trimmed);
    if (match != null) {
      if (match.groupCount == 3) {
        final day = int.tryParse(match.group(1) ?? '');
        final monthStr = match.group(2) ?? '';
        final yearStr = match.group(3) ?? '';

        int month;
        final monthNum = int.tryParse(monthStr);
        if (monthNum != null) {
          month = monthNum;
        } else {
          month = _monthAbbr(monthStr.toLowerCase());
          if (month == 0) continue;
        }

        int year;
        if (yearStr.length == 2) {
          year = 2000 + (int.tryParse(yearStr) ?? 0);
        } else {
          year = int.tryParse(yearStr) ?? DateTime.now().year;
        }

        if (day != null && month >= 1 && month <= 12 && day >= 1 && day <= 31) {
          return DateTime(year, month, day);
        }
      }
    }
  }

  return null;
}

int _monthAbbr(String m) {
  const months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };
  return months[m] ?? 0;
}

