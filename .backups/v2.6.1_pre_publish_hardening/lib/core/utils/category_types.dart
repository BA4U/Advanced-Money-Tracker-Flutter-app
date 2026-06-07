import '../constants/app_constants.dart';

class CategoryTypes {
  static bool isExpenseType(String type) {
    return ['need', 'want', 'investment', 'savings'].contains(type);
  }

  static bool isIncomeType(String type) {
    return ['salary', 'freelance', 'investment_income', 'gift', 'other_income'].contains(type);
  }

  static String getLabel(String type) {
    const labels = {
      'need': 'Need', 'want': 'Want', 'investment': 'Investment',
      'savings': 'Savings', 'salary': 'Salary', 'freelance': 'Freelance',
      'investment_income': 'Investment Returns', 'gift': 'Gift',
      'other_income': 'Other Income',
    };
    return labels[type] ?? type;
  }

  static String getIcon(String type) {
    return AppConstants.categoryIcons[type] ?? '📌';
  }

  static String getColor(String type) {
    return _colorMap[type] ?? '#64748B';
  }

  static const _colorMap = {
    'need': '#EF4444', 'want': '#F59E0B', 'investment': '#10B981',
    'savings': '#3B82F6', 'salary': '#10B981', 'freelance': '#8B5CF6',
    'investment_income': '#06B6D4', 'gift': '#EC4899', 'other_income': '#64748B',
  };

  static List<Map<String, dynamic>> getExpenseTypes() {
    return AppConstants.builtInExpenseTypes;
  }

  static List<Map<String, dynamic>> getIncomeTypes() {
    return AppConstants.builtInIncomeTypes;
  }
}
