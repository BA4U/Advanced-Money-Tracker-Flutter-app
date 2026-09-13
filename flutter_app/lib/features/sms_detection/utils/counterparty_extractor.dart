/// Pulls the OTHER PARTY out of a bank/UPI SMS — the shop you paid, the
/// person who sent you money, the biller that charged you — so the app can
/// say "₹500 spent at Swiggy" or "₹2,000 received from Rahul Kumar" instead
/// of the far less useful "₹500 from HDFC Bank".
///
/// The bank is almost never the interesting party: it's the same for every
/// transaction on that account. Falling back to the bank name is a last
/// resort, handled by the caller via `prettyBankName`.
library;

/// Words that can never be a counterparty on their own. These show up when a
/// greedy regex runs past the name into the rest of the sentence, or when a
/// bank uses the preposition for something structural ("debited from A/c").
const _stopWords = {
  'a', 'ac', 'acc', 'acct', 'account', 'ain', 'and', 'available', 'avl',
  'bal', 'balance', 'bank', 'card', 'cr', 'credit', 'date', 'db', 'debit',
  'dr', 'for', 'from', 'inr', 'is', 'no', 'not', 'on', 'ref', 'refno', 'rs',
  'the', 'to', 'txn', 'upi', 'utr', 'via', 'vpa', 'with', 'wallet', 'your',
  'you', 'xx', 'xxxx', 'info', 'imps', 'neft', 'rtgs', 'trf', 'transfer',
  'call', 'sms', 'dispute', 'if',
  // Belt-and-braces behind the URL stripper above.
  'http', 'https', 'www', 'click', 'visit', 'login', 'log',
  // Boilerplate that surrounds the useful part of a bank SMS. Without these
  // a preposition rule happily reads the sign-off as the merchant — the LIC
  // reminder's "...at <url>.Pl ignore,if paid" yielded "Ignore".
  'ignore', 'pl', 'please', 'kindly', 'report', 'track', 'note', 'thank',
  'thanks', 'dear', 'customer', 'update', 'reminder', 'avoid', 'know',
  'more', 'help', 'support', 'team', 'regards',
};

/// Trailing clauses that mark the end of a name. A bank SMS runs several
/// facts together with no punctuation ("paid to SWIGGY on 02-08-26 Ref
/// 5512"), so the name has to be cut at whichever of these comes first
/// rather than at a delimiter.
final _tailCut = RegExp(
  r'\s+(?:'
  r'on|via|using|ref(?:no|erence)?|utr|txn|through|at|to|from|for|with|'
  r'avl|avail(?:able)?|bal(?:ance)?|a/c|acct|account|card|upi|imps|neft|'
  r'rtgs|info|not\s+you|if\s+not|call|sms|dt|dated|date'
  r')\b.*$',
  caseSensitive: false,
);

/// Ordered most-specific first — the first rule that yields a usable name
/// wins. Earlier rules read structured narration fields (which are reliable);
/// later ones fall back to loose prepositional phrases (which are not).
final _rules = <RegExp>[
  // UPI narration blocks banks embed verbatim, e.g.
  // "UPI/P2A/551234567890/RAHUL KUMAR" or "UPI/DR/123456/SWIGGY/HDFC".
  // The person/merchant is the segment after the numeric reference.
  RegExp(r'UPI[/-](?:P2[AM]|CR|DR|MER)?[/-]?\d{6,}[/-]([A-Za-z][A-Za-z0-9 .&@_-]{1,40})',
      caseSensitive: false),

  // HDFC-style trailing narration: "Info: UPI/SWIGGY" or "Info:ACH-D-VODAFONE".
  RegExp(r'\bInfo\s*[:\-]\s*(?:UPI[/-]|ACH[\-/][A-Z][/-]?)?([A-Za-z][A-Za-z0-9 .&_-]{1,40})',
      caseSensitive: false),

  // NACH/ACH mandate debits — the utility, insurer or lender collecting by
  // standing instruction, e.g. "ACH-D-VODAFONE IDEA", "NACH/DR/HDFC LIFE".
  RegExp(r'\b(?:ACH|NACH|ECS)[\-/][A-Z]{1,2}[\-/]([A-Za-z][A-Za-z0-9 .&_-]{1,40})',
      caseSensitive: false),

  // Explicit outgoing: "paid to SWIGGY", "trf to Rahul", "sent to BigBasket".
  RegExp(
      r'\b(?:paid|sent|transferred|trf(?:d)?|debited|payment)\s+to\s+([A-Za-z0-9][A-Za-z0-9 .&@_-]{1,40})',
      caseSensitive: false),

  // Explicit incoming: "credited by RAHUL", "received from ACME PVT LTD".
  RegExp(
      r'\b(?:credited|received|deposited|refunded|transferred)\s+(?:by|from)\s+([A-Za-z0-9][A-Za-z0-9 .&@_-]{1,40})',
      caseSensitive: false),

  // Card-swipe / point-of-sale wording: "spent at DMART", "debited at AMAZON".
  RegExp(
      r'\b(?:spent|purchase(?:d)?|charged|swiped|txn|debited|paid|used)\s+(?:of\s+[\d,.]+\s+)?at\s+([A-Za-z][A-Za-z0-9 .&_-]{1,40})',
      caseSensitive: false),

  // Bare prepositions as a last structured attempt, e.g. "...to SWIGGY on...".
  RegExp(r'\bto\s+([A-Za-z0-9][A-Za-z0-9 .&@_-]{1,40})', caseSensitive: false),
  RegExp(r'\bfrom\s+([A-Za-z0-9][A-Za-z0-9 .&@_-]{1,40})', caseSensitive: false),
  RegExp(r'\bat\s+([A-Za-z][A-Za-z0-9 .&_-]{1,40})', caseSensitive: false),
];

/// A UPI handle — `rahul.kumar@okhdfcbank`, `9876543210@ybl`. Matched both as
/// a standalone last resort and against whatever the rules above captured,
/// since "transferred to rahul.kumar@okhdfcbank" hands back the whole handle.
final _vpa = RegExp(r'\b([\w.\-]{3,})@[a-z]{2,}\b', caseSensitive: false);

/// Links and bare domains, removed before any rule runs.
///
/// Bank and biller SMS end in a call to action — "You can pay online at
/// https://ebiz.licindia.in/spy" — and the prepositional rules below will
/// happily read the URL as the counterparty, which is how a LIC premium
/// reminder ended up displayed as a payment to "Https".
final _urls = RegExp(
  r'\b(?:https?://|www\.)\S+'
  r'|\b[\w\-]{3,}(?:\.[\w\-]{2,})*\.(?:com|in|org|net|co|io|gov)\b',
  caseSensitive: false,
);

/// Returns a human-readable counterparty, or null when the message doesn't
/// name one. Never returns the bank — the caller decides that fallback.
String? extractCounterparty(String rawBody) {
  final body = rawBody.replaceAll(_urls, ' ');

  for (final rule in _rules) {
    final match = rule.firstMatch(body);
    if (match == null) continue;
    final name = _clean(match.group(1));
    if (name != null) return name;
  }

  final vpaMatch = _vpa.firstMatch(body);
  if (vpaMatch != null) {
    final name = _prettyVpa(vpaMatch.group(1)!);
    if (name != null) return name;
  }

  return null;
}

/// Turns the local part of a UPI handle into something readable:
/// `rahul.kumar@okhdfcbank` -> "Rahul Kumar". A numeric handle is a phone
/// number — kept as-is, because that IS how the user recognises the person,
/// and it still beats falling back to the bank's own name.
String? _prettyVpa(String local) {
  if (RegExp(r'^\d{6,}$').hasMatch(local)) return local;
  final spaced = local.replaceAll(RegExp(r'[._\-]+'), ' ').trim();
  if (spaced.length < 3) return null;
  if (RegExp(r'^\d').hasMatch(spaced)) return spaced;
  return _clean(spaced);
}

/// Trims a raw capture down to something worth showing, or returns null if
/// what's left isn't a name at all.
String? _clean(String? raw) {
  if (raw == null) return null;

  var s = raw.replaceAll(_tailCut, '').trim();

  // Strip separators and leftover punctuation the captures pick up.
  s = s.replaceAll(RegExp(r'^[\s.,;:/\-_&]+|[\s.,;:/\-_&]+$'), '').trim();
  s = s.replaceAll(RegExp(r'\s{2,}'), ' ');

  if (s.length < 3) return null;

  // "transferred to rahul.kumar@okhdfcbank" hands the whole handle back —
  // show the person, not the payment address.
  final vpaMatch = RegExp(r'^([\w.\-]{3,})@[a-z]{2,}$', caseSensitive: false)
      .firstMatch(s);
  if (vpaMatch != null) return _prettyVpa(vpaMatch.group(1)!);

  // A masked account number ("XXXXXX1234") or a bare reference number is not
  // a counterparty — it's the thing the bank redacted.
  if (RegExp(r'^[Xx*]+\d*$').hasMatch(s)) return null;
  if (RegExp(r'^\d+$').hasMatch(s)) return null;

  // Reject captures that are nothing but structural vocabulary, which is what
  // the loose "to"/"from" rules produce when they fire on "debited from A/c".
  final words = s.toLowerCase().split(RegExp(r'[\s.&_-]+'))
    ..removeWhere((w) => w.isEmpty);
  if (words.isEmpty) return null;
  if (words.every(_stopWords.contains)) return null;

  // A leading stop word means the capture started mid-clause ("to your
  // account") — drop it rather than showing a fragment.
  if (_stopWords.contains(words.first) && words.length < 3) return null;

  return _titleCase(s);
}

/// Acronyms that contain vowels and so can't be detected structurally.
const _knownAcronyms = {
  'ICICI', 'IDBI', 'IRCTC', 'IDFC', 'LIC', 'NPS', 'EMI', 'ATM', 'POS',
  'IMPS', 'UPI', 'IOCL', 'BPCL', 'HPCL', 'NHAI', 'IIT', 'AMC', 'SIP',
};

/// Banks send merchant names in SCREAMING CAPS. Title-casing them reads far
/// better in a notification, but acronyms (HDFC, IRCTC, KFC) and names that
/// already carry deliberate casing (BigBasket, PhonePe) are left alone.
String _titleCase(String s) {
  return s
      .split(' ')
      .map((w) {
        if (w.isEmpty) return w;
        // Acronyms stay shouted, ordinary words don't. "HDFC"/"KFC" have no
        // vowels so they're safe to detect structurally; the handful that do
        // are listed, because the alternative (any short all-caps word) turns
        // "AMAZON PAY INDIA" into "Amazon PAY India".
        if (w == w.toUpperCase() &&
            w.length <= 6 &&
            (!RegExp(r'[AEIOU]').hasMatch(w) || _knownAcronyms.contains(w))) {
          return w;
        }
        if (w != w.toUpperCase() && w != w.toLowerCase()) return w; // BigBasket
        return '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}';
      })
      .join(' ');
}
