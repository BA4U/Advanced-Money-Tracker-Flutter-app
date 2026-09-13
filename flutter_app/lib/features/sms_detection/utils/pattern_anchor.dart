/// Derives the words immediately surrounding a confirmed amount inside an
/// SMS body, so a [UserSmsPattern] can be built without the user ever
/// writing a regex — the surrounding words act as the anchor.
class PatternAnchor {
  final String textBefore;
  final String textAfter;

  const PatternAnchor({required this.textBefore, required this.textAfter});
}

/// Best-effort detection of the transaction amount inside an SMS body, used
/// to pre-fill the "teach" sheet's amount field. Prefers a currency-prefixed
/// number; falls back to the first standalone number with a decimal point
/// or 3+ digits (so phone numbers / short codes are less likely to match).
RegExpMatch? detectAmountMatch(String body) {
  final currencyPrefixed = RegExp(
    r'(?:Rs\.?|INR|₹|\$|£|€)\s*([\d,]+\.?\d*)',
    caseSensitive: false,
  ).firstMatch(body);
  if (currencyPrefixed != null) return currencyPrefixed;

  return RegExp(r'\b(\d{1,3}(?:,\d{2,3})*\.\d{2}|\d{3,})\b').firstMatch(body);
}

/// Locates [confirmedAmount] (as typed/edited by the user) in [body] and
/// takes a few words immediately before/after it as the pattern anchor. If
/// the edited amount can't be found verbatim (user changed it from what was
/// auto-detected), falls back to anchoring on the originally detected
/// substring's position instead.
PatternAnchor buildPatternAnchor({
  required String body,
  required String confirmedAmount,
  RegExpMatch? originalMatch,
}) {
  int start = body.indexOf(confirmedAmount);
  int end = start + confirmedAmount.length;

  if (start < 0 && originalMatch != null) {
    start = originalMatch.start;
    end = originalMatch.end;
  }

  if (start < 0) {
    return const PatternAnchor(textBefore: '', textAfter: '');
  }

  final before = body.substring(0, start).trim();
  final after = body.substring(end).trim();

  final beforeWords = before.split(RegExp(r'\s+'));
  final afterWords = after.split(RegExp(r'\s+'));

  final textBefore =
      beforeWords.length <= 4 ? before : beforeWords.sublist(beforeWords.length - 4).join(' ');
  final textAfter =
      afterWords.length <= 3 ? after : afterWords.sublist(0, 3).join(' ');

  return PatternAnchor(textBefore: textBefore, textAfter: textAfter);
}
