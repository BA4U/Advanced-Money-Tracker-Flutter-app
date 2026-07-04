import 'package:flutter/material.dart';
import '../theme/colors.dart';

class AppConstants {
  AppConstants._();

  // Keep in sync with the `version:` in pubspec.yaml on every release.
  static const appVersion = '3.1.4';

  static const String supportEmail = 'support@moneytracker.app';

  static const List<String> currencies = [
    'USD', 'EUR', 'GBP', 'INR', 'JPY', 'AUD', 'CAD', 'CNY',
  ];

  static const Map<String, String> currencySymbols = {
    'USD': '\$', 'EUR': '€', 'GBP': '£', 'INR': '₹',
    'JPY': '¥', 'AUD': 'A\$', 'CAD': 'C\$', 'CNY': '¥',
  };

  static const List<String> languages = ['en', 'hi', 'es', 'fr', 'de', 'pt'];
  static const Map<String, String> languageNames = {
    'en': 'English',
    'hi': 'हिन्दी',
    'es': 'Español',
    'fr': 'Français',
    'de': 'Deutsch',
    'pt': 'Português',
  };

  static const Map<String, Color> categoryColors = {
    'need': AppColors.expense,
    'want': AppColors.warning,
    'investment': AppColors.success,
    'savings': AppColors.info,
    'salary': AppColors.success,
    'freelance': AppColors.purple,
    'investment_income': AppColors.cyan,
    'gift': AppColors.pink,
    'other_income': AppColors.slate,
  };

  static const Map<String, String> categoryIcons = {
    'need': '🏠',
    'want': '🎮',
    'investment': '📈',
    'savings': '💰',
    'salary': '💼',
    'freelance': '💻',
    'investment_income': '📊',
    'gift': '🎁',
    'other_income': '💵',
  };

  static const List<Map<String, dynamic>> builtInExpenseTypes = [
    {'name': 'need', 'label': 'Need', 'color': '#EF4444'},
    {'name': 'want', 'label': 'Want', 'color': '#F59E0B'},
    {'name': 'investment', 'label': 'Investment', 'color': '#10B981'},
    {'name': 'savings', 'label': 'Savings', 'color': '#3B82F6'},
  ];

  static const List<Map<String, dynamic>> builtInIncomeTypes = [
    {'name': 'salary', 'label': 'Salary', 'color': '#10B981'},
    {'name': 'freelance', 'label': 'Freelance', 'color': '#8B5CF6'},
    {'name': 'investment_income', 'label': 'Investment Returns', 'color': '#06B6D4'},
    {'name': 'gift', 'label': 'Gift', 'color': '#EC4899'},
    {'name': 'other_income', 'label': 'Other Income', 'color': '#64748B'},
  ];

  static const List<String> loanCategories = [
    'Housing', 'Vehicle', 'Education', 'Personal', 'Business', 'Other',
  ];

  static const List<String> goalCategories = [
    'general', 'trip', 'emergency', 'purchase',
  ];
}
