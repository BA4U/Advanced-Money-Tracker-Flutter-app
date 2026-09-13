/// Strips the telecom routing noise off a sender header, leaving just the
/// sender's own code: "AX-ICICIT-S" -> "ICICIT", "JX-JIOPAY-S" -> "JIOPAY".
///
/// The 2–3 letter prefix and single-letter suffix are assigned by whichever
/// operator carried the message and change between messages from the same
/// bank, so they carry no meaning for the reader — they just cost the width
/// that made this field truncate in the detection card's one-line metadata
/// row. Unlike [prettyBankName] this stays a code rather than expanding to a
/// full name, because it sits next to the counterparty name and shouldn't
/// compete with it.
String shortSenderCode(String sender) {
  var cleaned = sender.toUpperCase().trim();
  cleaned = cleaned.replaceAll(RegExp(r'^[A-Z]{2,3}-'), '');
  cleaned = cleaned.replaceAll(RegExp(r'-[A-Z]$'), '');
  cleaned = cleaned.trim();
  return cleaned.isEmpty ? sender : cleaned;
}

/// Turns a raw SMS sender ID (e.g. "BV-INDBNK-S", "AD-HDFCBK") into a clean,
/// human-readable bank/service name — used whenever the SMS body itself
/// didn't contain a clear merchant name, so the user sees "Indian Bank"
/// instead of a cryptic sender code or a bare "Unknown merchant".
String prettyBankName(String sender) {
  final upper = sender.toUpperCase();

  const known = <String, String>{
    'HDFCBK': 'HDFC Bank',
    'HDFC': 'HDFC Bank',
    'ICICIB': 'ICICI Bank',
    'ICICI': 'ICICI Bank',
    'SBIINB': 'State Bank of India',
    'SBIPSG': 'State Bank of India',
    'SBICRD': 'State Bank of India',
    'SBI': 'State Bank of India',
    'AXISBK': 'Axis Bank',
    'AXIS': 'Axis Bank',
    'KOTAKB': 'Kotak Bank',
    'KOTAK': 'Kotak Bank',
    'INDBNK': 'Indian Bank',
    'INDBK': 'Indian Bank',
    'PNBSMS': 'Punjab National Bank',
    'PNB': 'Punjab National Bank',
    'BOBTXN': 'Bank of Baroda',
    'BARODA': 'Bank of Baroda',
    'BOB': 'Bank of Baroda',
    'CANBNK': 'Canara Bank',
    'CANARA': 'Canara Bank',
    'UNIONB': 'Union Bank',
    'UBOI': 'Union Bank',
    'YESBNK': 'Yes Bank',
    'IDFCFB': 'IDFC First Bank',
    'IDFC': 'IDFC First Bank',
    'INDUSB': 'IndusInd Bank',
    'PAYTM': 'Paytm',
    'PHONPE': 'PhonePe',
    'PHONEPE': 'PhonePe',
    'GPAY': 'Google Pay',
    'GOOGLEPAY': 'Google Pay',
  };

  for (final entry in known.entries) {
    if (upper.contains(entry.key)) return entry.value;
  }

  // Fallback: strip common Indian telecom SMS header noise (2-3 letter
  // operator prefix + dash, and single-letter suffix + dash, e.g.
  // "BV-INDBNK-S" -> "INDBNK") and title-case what's left rather than
  // showing a raw shortcode.
  var cleaned = upper.replaceAll(RegExp(r'^[A-Z]{2,3}-'), '');
  cleaned = cleaned.replaceAll(RegExp(r'-[A-Z]$'), '');
  cleaned = cleaned.replaceAll('-', ' ').trim();
  if (cleaned.isEmpty) return sender;

  return cleaned
      .split(' ')
      .map((w) => w.isEmpty
          ? w
          : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
      .join(' ');
}
