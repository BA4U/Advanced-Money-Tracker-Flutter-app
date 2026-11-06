import 'package:flutter/material.dart';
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

  static const List<Color> _palette = [
    Color(0xFF3B82F6), // Blue
    Color(0xFF10B981), // Emerald
    Color(0xFFF59E0B), // Amber
    Color(0xFF8B5CF6), // Purple
    Color(0xFFEC4899), // Pink
    Color(0xFF06B6D4), // Cyan
    Color(0xFFF97316), // Orange
    Color(0xFF14B8A6), // Teal
    Color(0xFF6366F1), // Indigo
    Color(0xFFEF4444), // Red
  ];

  static const Map<String, Color> _knownCategoryColors = {
    // Standard budget buckets
    'need': Color(0xFFEF4444),
    'want': Color(0xFFF59E0B),
    'investment': Color(0xFF10B981),
    'savings': Color(0xFF3B82F6),

    // Incomes
    'salary': Color(0xFF10B981),
    'freelance': Color(0xFF8B5CF6),
    'investment_income': Color(0xFF06B6D4),
    'gift': Color(0xFFEC4899),
    'other_income': Color(0xFF64748B),

    // Common expense categories
    'food': Color(0xFFEF4444),
    'dining': Color(0xFFF97316),
    'groceries': Color(0xFF10B981),
    'transport': Color(0xFF3B82F6),
    'commute': Color(0xFF3B82F6),
    'travel': Color(0xFF06B6D4),
    'fuel': Color(0xFFF59E0B),
    'bills': Color(0xFFEF4444),
    'utilities': Color(0xFFF59E0B),
    'rent': Color(0xFFDC2626),
    'shopping': Color(0xFFEC4899),
    'entertainment': Color(0xFF8B5CF6),
    'health': Color(0xFF10B981),
    'medical': Color(0xFFEF4444),
    'education': Color(0xFF6366F1),
    'personal': Color(0xFF8B5CF6),
    'general': Color(0xFF3B82F6),
    'other': Color(0xFF64748B),
  };

  /// Resolves the visual display color for a transaction category consistently.
  /// 1. Checks matching category in `categories` (if provided) and parses its color hex.
  /// 2. Checks known category name mappings (case-insensitive).
  /// 3. Checks `categoryType` if known.
  /// 4. Generates a deterministic vibrant color from category string hash so
  ///    identical categories ALWAYS share the exact same color and never show gray/blank.
  static Color resolveColor(
    String category, {
    String? categoryType,
    dynamic categories,
  }) {
    final cleanCategory = category.trim().toLowerCase();

    // 1. Check workspace category list if provided
    if (categories is Iterable) {
      for (final cat in categories) {
        if (cat != null) {
          final name = (cat.name as String?)?.trim().toLowerCase();
          if (name != null && name == cleanCategory) {
            final colorStr = cat.color as String?;
            if (colorStr != null && colorStr.isNotEmpty) {
              final hex = colorStr.replaceAll('#', '').trim();
              if (hex.length == 6) {
                final val = int.tryParse('0xFF$hex');
                if (val != null) return Color(val);
              } else if (hex.length == 8) {
                final val = int.tryParse('0x$hex');
                if (val != null) return Color(val);
              }
            }
          }
        }
      }
    }

    // 2. Known category names
    if (_knownCategoryColors.containsKey(cleanCategory)) {
      return _knownCategoryColors[cleanCategory]!;
    }

    // 3. Known categoryType
    final cleanType = categoryType?.trim().toLowerCase();
    if (cleanType != null && _knownCategoryColors.containsKey(cleanType)) {
      return _knownCategoryColors[cleanType]!;
    }

    // 4. Deterministic hash palette so same category is always identical vibrant color
    if (cleanCategory.isNotEmpty) {
      int hash = 0;
      for (int i = 0; i < cleanCategory.length; i++) {
        hash = (hash * 31 + cleanCategory.codeUnitAt(i)) & 0x7FFFFFFF;
      }
      return _palette[hash % _palette.length];
    }

    return const Color(0xFF3B82F6);
  }

  static List<Map<String, dynamic>> getExpenseTypes() {
    return AppConstants.builtInExpenseTypes;
  }

  static List<Map<String, dynamic>> getIncomeTypes() {
    return AppConstants.builtInIncomeTypes;
  }
}
