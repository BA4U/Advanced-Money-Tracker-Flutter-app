import 'package:intl/intl.dart';
import '../constants/app_constants.dart';

class Formatters {
  static String currency(double amount, {String currencyCode = 'INR'}) {
    final symbol = AppConstants.currencySymbols[currencyCode] ?? '₹';
    final formatter = NumberFormat('#,##0.00', 'en_US');
    final formatted = formatter.format(amount.abs());
    return amount < 0 ? '-$symbol$formatted' : '$symbol$formatted';
  }

  static String compactCurrency(double amount, {String currencyCode = 'INR'}) {
    final symbol = AppConstants.currencySymbols[currencyCode] ?? '₹';
    final isNegative = amount < 0;
    final absAmount = amount.abs();
    
    String value;
    if (absAmount >= 10000000) {
      value = '${(absAmount / 10000000).toStringAsFixed(1)}Cr';
    } else if (absAmount >= 100000) {
      value = '${(absAmount / 100000).toStringAsFixed(1)}L';
    } else if (absAmount >= 1000) {
      value = '${(absAmount / 1000).toStringAsFixed(1)}K';
    } else {
      final hasDecimal = absAmount != absAmount.roundToDouble();
      final pattern = hasDecimal ? '#,##0.##' : '#,##0';
      final formatter = NumberFormat(pattern, 'en_US');
      final formatted = formatter.format(absAmount);
      return isNegative ? '-$symbol$formatted' : '$symbol$formatted';
    }
    
    return isNegative ? '-$symbol$value' : '$symbol$value';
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
}
