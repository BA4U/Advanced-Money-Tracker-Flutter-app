import 'package:home_widget/home_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../utils/formatters.dart';

final widgetServiceProvider = Provider((ref) => WidgetService());

class WidgetService {
  static const String _appGroupId = 'group.com.advanced.money.tracker';
  static const String _androidWidgetName = 'AMTWidgetProvider';
  static const String _iosWidgetName = 'AMTWidget';

  Future<void> updateBalanceWidget({
    required double balance,
    required double monthlyIncome,
    required double monthlyExpense,
    String currency = 'INR',
  }) async {
    try {
      await HomeWidget.saveWidgetData<String>('total_balance', Formatters.compactCurrency(balance, currencyCode: currency));
      await HomeWidget.saveWidgetData<String>('monthly_income', Formatters.compactCurrency(monthlyIncome, currencyCode: currency));
      await HomeWidget.saveWidgetData<String>('monthly_expense', Formatters.compactCurrency(monthlyExpense, currencyCode: currency));
      
      await HomeWidget.updateWidget(
        androidName: _androidWidgetName,
        iOSName: _iosWidgetName,
      );
    } catch (e) {
      // Silent fail
    }
  }

  Future<void> updateQuickActionData() async {
    // Potentially update data for quick actions like "Scan" or "Add"
    await HomeWidget.saveWidgetData<bool>('can_scan', true);
  }
}
