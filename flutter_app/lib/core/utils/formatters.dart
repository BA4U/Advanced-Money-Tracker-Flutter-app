import 'package:intl/intl.dart';
import '../constants/app_constants.dart';

class Formatters {
  /// A bare number with thousands separators, carrying decimals only when
  /// they mean something: 50 -> "50", 50.25 -> "50.25", 50.2 -> "50.2".
  ///
  /// Most amounts in this app are whole rupees, and a screen full of ".00"
  /// is noise that makes the digits that matter harder to scan. Paise are
  /// still shown whenever they exist, so nothing is ever rounded away in
  /// front of the user.
  static String number(double amount) {
    final pattern = amount == amount.roundToDouble() ? '#,##0' : '#,##0.##';
    return NumberFormat(pattern, 'en_US').format(amount);
  }

  /// Same rule as [number], but with no grouping separators — for text
  /// fields whose contents get parsed back with `double.parse`, which
  /// chokes on a comma.
  static String amountInput(double amount) {
    if (amount == amount.roundToDouble()) return amount.toStringAsFixed(0);
    final fixed = amount.toStringAsFixed(2);
    return fixed.endsWith('0') ? fixed.substring(0, fixed.length - 1) : fixed;
  }

  static String currency(double amount, {String currencyCode = 'INR'}) {
    final rawSymbol = AppConstants.currencySymbols[currencyCode] ?? '₹';
    // Provide a subtle hair space (\u200A) for the Rupee symbol:
    // the absolute minimum optical spacing to prevent glyph collision
    // while keeping the symbol tightly integrated with the digits.
    final symbol = (rawSymbol == '₹') ? '₹\u200A' : rawSymbol;
    final formatted = number(amount.abs());
    return amount < 0 ? '-$symbol$formatted' : '$symbol$formatted';
  }

  static String compactCurrency(double amount, {String currencyCode = 'INR'}) {
    final rawSymbol = AppConstants.currencySymbols[currencyCode] ?? '₹';
    final symbol = (rawSymbol == '₹') ? '₹\u200A' : rawSymbol;
    final isNegative = amount < 0;
    final absAmount = amount.abs();
    
    String value;
    if (absAmount >= 10000000) {
      value = '${_unit(absAmount / 10000000)}Cr';
    } else if (absAmount >= 100000) {
      value = '${_unit(absAmount / 100000)}L';
    } else if (absAmount >= 1000) {
      value = '${_unit(absAmount / 1000)}K';
    } else {
      final formatted = number(absAmount);
      return isNegative ? '-$symbol$formatted' : '$symbol$formatted';
    }
    
    return isNegative ? '-$symbol$value' : '$symbol$value';
  }

  /// One decimal place for a compact unit, dropped when it is a zero:
  /// 1.5K stays, 1.0K becomes 1K.
  static String _unit(double value) {
    final fixed = value.toStringAsFixed(1);
    return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
  }

  static String date(int milliseconds) {
    final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
    return DateFormat('MMM dd, yyyy').format(date);
  }

  static String dateShort(int milliseconds) {
    final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
    return DateFormat('MMM dd').format(date);
  }

  static String dayOfMonth(int milliseconds) {
    final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
    return DateFormat('dd').format(date);
  }

  static String monthYear(int milliseconds) {
    final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
    return DateFormat('MMM yyyy').format(date);
  }

  static String timeAgo(int milliseconds) {
    final now = DateTime.now();
    final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
    final diff = now.difference(date);

    if (diff.inDays > 365) return '${(diff.inDays / 365).floor()}y ago';
    if (diff.inDays > 30) return '${(diff.inDays / 30).floor()}mo ago';
    if (diff.inDays > 7) return '${(diff.inDays / 7).floor()}w ago';
    if (diff.inDays > 0) return '${diff.inDays}d ago';
    if (diff.inHours > 0) return '${diff.inHours}h ago';
    if (diff.inMinutes > 0) return '${diff.inMinutes}m ago';
    return 'just now';
  }

  static String percent(double value) {
    return '${value.toStringAsFixed(1)}%';
  }

  static bool isIndexError(dynamic error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('index') || msg.contains('composite');
  }

  static String titleCase(String text) {
    if (text.trim().isEmpty) return text;
    return text.trim().split(' ').map((word) {
      if (word.isEmpty) return word;
      return word[0].toUpperCase() + word.substring(1);
    }).join(' ');
  }

  static String transactionTitle(String? note, String category) {
    final cleanNote = (note ?? '').trim();
    if (cleanNote.isEmpty) return category;
    return titleCase(cleanNote);
  }
}
