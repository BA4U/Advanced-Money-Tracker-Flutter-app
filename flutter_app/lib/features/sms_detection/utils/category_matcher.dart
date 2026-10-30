import '../../transactions/models/category_type.dart';
import '../../../core/utils/smart_category_classifier.dart';

/// Best-effort match of the parser's free-text category guess (e.g.
/// "Groceries") against the workspace's REAL categories, so a sensible
/// category is picked automatically without ever inventing one that doesn't
/// exist. Falls back to the first available category for the type.
CategoryType? matchSuggestedCategory(
  List<CategoryType> options,
  String? suggested, {
  String transactionType = 'expense',
}) {
  if (options.isEmpty) return null;
  final s = suggested?.toLowerCase().trim();
  if (s != null && s.isNotEmpty) {
    for (final c in options) {
      if (c.name.toLowerCase() == s) return c;
    }
    for (final c in options) {
      if (c.name.toLowerCase().contains(s) || s.contains(c.name.toLowerCase())) {
        return c;
      }
    }
    // Leverage smart classifier for semantic/keyword matching against user categories
    final classified = SmartCategoryClassifier.classify(
      text: s,
      transactionType: transactionType,
      availableCategories: options,
    );
    if (classified.matchedCategory != null) {
      return classified.matchedCategory;
    }
  }
  return options.first;
}
