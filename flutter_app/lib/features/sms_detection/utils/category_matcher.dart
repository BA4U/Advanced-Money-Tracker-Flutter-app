import '../../transactions/models/category_type.dart';

/// Best-effort match of the parser's free-text category guess (e.g.
/// "Groceries") against the workspace's REAL categories, so a sensible
/// category is picked automatically without ever inventing one that doesn't
/// exist. Falls back to the first available category for the type.
CategoryType? matchSuggestedCategory(
  List<CategoryType> options,
  String? suggested,
) {
  if (options.isEmpty) return null;
  final s = suggested?.toLowerCase();
  if (s != null && s.isNotEmpty) {
    for (final c in options) {
      if (c.name.toLowerCase() == s) return c;
    }
    for (final c in options) {
      if (c.name.toLowerCase().contains(s) || s.contains(c.name.toLowerCase())) {
        return c;
      }
    }
  }
  return options.first;
}
