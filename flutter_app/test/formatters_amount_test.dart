import 'package:flutter_test/flutter_test.dart';
import 'package:advanced_money_tracker/core/utils/formatters.dart';

void main() {
  group('decimals appear only when they carry a value', () {
    test('whole amounts drop the .00', () {
      expect(Formatters.currency(50), '₹\u200A50');
      expect(Formatters.currency(349), '₹\u200A349');
      expect(Formatters.currency(0), '₹\u200A0');
      expect(Formatters.currency(1234), '₹\u200A1,234');
    });

    test('real paise survive', () {
      expect(Formatters.currency(50.25), '₹\u200A50.25');
      expect(Formatters.currency(50.5), '₹\u200A50.5');
      expect(Formatters.currency(1234.56), '₹\u200A1,234.56');
    });

    test('negatives keep the sign in front of the symbol', () {
      expect(Formatters.currency(-50), '-₹\u200A50');
      expect(Formatters.currency(-50.25), '-₹\u200A50.25');
    });

    test('currency code selects the symbol', () {
      expect(Formatters.currency(50, currencyCode: 'USD'), '\$50');
    });

    test('compact units drop a trailing .0 too', () {
      expect(Formatters.compactCurrency(1000), '₹\u200A1K');
      expect(Formatters.compactCurrency(1500), '₹\u200A1.5K');
      expect(Formatters.compactCurrency(100000), '₹\u200A1L');
      expect(Formatters.compactCurrency(150000), '₹\u200A1.5L');
      expect(Formatters.compactCurrency(12000000), '₹\u200A1.2Cr');
      expect(Formatters.compactCurrency(50), '₹\u200A50');
      expect(Formatters.compactCurrency(50.25), '₹\u200A50.25');
    });

    test('text-field values carry no grouping comma, since they are parsed back', () {
      expect(Formatters.amountInput(50), '50');
      expect(Formatters.amountInput(50.25), '50.25');
      expect(Formatters.amountInput(50.2), '50.2');
      expect(Formatters.amountInput(1234), '1234');
      expect(double.parse(Formatters.amountInput(1234.5)), 1234.5);
    });
  });
}
