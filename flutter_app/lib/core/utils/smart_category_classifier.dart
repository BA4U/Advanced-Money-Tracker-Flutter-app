import '../../features/transactions/models/category_type.dart';

class ClassificationResult {
  final CategoryType? matchedCategory;
  final String categoryType; // 'need', 'want', 'investment', 'savings', or income types
  final String suggestedCategoryName;
  final double confidence;

  const ClassificationResult({
    this.matchedCategory,
    required this.categoryType,
    required this.suggestedCategoryName,
    this.confidence = 0.0,
  });
}

class SmartCategoryClassifier {
  SmartCategoryClassifier._();

  // --- Keyword Dictionaries ---

  static const _investmentKeywords = [
    'mutual fund', 'sip', 'stock', 'stocks', 'share', 'shares', 'index fund',
    'etf', 'etfs', 'nse', 'bse', 'equity', 'demat', 'zerodha', 'groww', 'upstox',
    'smallcase', 'indmoney', 'kuvera', 'angelone', 'angel one', 'crypto', 'bitcoin',
    'btc', 'eth', 'ethereum', 'solana', 'gold', 'digital gold', 'sgb', 'silver',
    'sovereign gold', 'ppf', 'nps', 'fixed deposit', 'fd', 'recurring deposit',
    'rd', 'treasury', 'bonds', 'real estate', 'property investment', 'trading',
    'crypto buy', 'angel', 'venture', 'coinbase', 'binance', 'wazirx', 'bullion',
  ];

  static const _needKeywords = [
    // Housing / Rent
    'rent', 'house rent', 'flat rent', 'room rent', 'maintenance', 'society maintenance',
    // Groceries & Food staples
    'grocery', 'groceries', 'supermarket', 'mart', 'kirana', 'provisions', 'ration',
    'vegetable', 'vegetables', 'fruit', 'fruits', 'milk', 'dairy', 'bread', 'eggs',
    'rice', 'dal', 'flour', 'atta', 'oil', 'cooking oil', 'spices', 'water can',
    // Utilities & Bills
    'electricity', 'electricity bill', 'power bill', 'water bill', 'gas bill', 'lpg',
    'gas cylinder', 'piped gas', 'internet', 'wifi', 'broadband', 'fiber', 'phone bill',
    'mobile recharge', 'postpaid', 'prepaid', 'dth', 'utility', 'utilities',
    // Healthcare & Medical
    'medicine', 'medicines', 'pharmacy', 'chemist', 'medical', 'hospital', 'clinic',
    'doctor', 'dentist', 'dental', 'eye checkup', 'physician', 'lab test', 'blood test',
    'diagnostic', 'health checkup', 'surgery', 'ambulance', 'meds', 'tablet', 'apollo',
    // Education
    'school', 'school fee', 'college', 'college fee', 'tuition', 'coaching', 'course',
    'exam fee', 'books', 'textbook', 'stationery', 'uniform',
    // Transport & Commute
    'petrol', 'diesel', 'fuel', 'cng', 'gas station', 'metro', 'metro card', 'subway',
    'train', 'train ticket', 'bus', 'bus pass', 'bus ticket', 'railway', 'toll',
    'fastag', 'parking', 'auto', 'rickshaw', 'commute', 'vehicle service',
    'vehicle repair', 'car service', 'bike service', 'mechanic',
    // Insurance & EMIs
    'insurance', 'life insurance', 'term insurance', 'health insurance', 'mediclaim',
    'vehicle insurance', 'bike insurance', 'car insurance', 'emi', 'loan emi',
    'home loan', 'car loan', 'education loan', 'personal loan',
  ];

  static const _wantKeywords = [
    // Dining & Food Delivery
    'dining', 'restaurant', 'cafe', 'coffee', 'starbucks', 'bar', 'pub', 'brewery',
    'beer', 'wine', 'liquor', 'alcohol', 'club', 'lounge', 'night out', 'cocktail',
    'zomato', 'swiggy', 'uber eats', 'doordash', 'fast food', 'mcdonalds', 'burger king',
    'kfc', 'domino', 'dominos', 'pizza', 'burger', 'biryani', 'snack', 'chaat',
    'ice cream', 'dessert', 'bakery', 'cake', 'bistro', 'diner',
    // Entertainment & Leisure
    'movie', 'cinema', 'multiplex', 'pvr', 'inox', 'theatre', 'concert', 'event',
    'show', 'comedy', 'standup', 'bowling', 'arcade', 'game', 'gaming', 'steam',
    'playstation', 'ps5', 'xbox', 'nintendo', 'in-game', 'battle pass',
    // OTT & Digital Subscriptions
    'netflix', 'amazon prime', 'hotstar', 'disney', 'hbo', 'hulu', 'spotify',
    'apple music', 'youtube premium', 'crunchyroll', 'audible', 'patreon', 'discord nitro',
    // Shopping & Fashion
    'shopping', 'clothes', 'clothing', 'apparel', 'fashion', 'dress', 'shirt', 'tshirt',
    'jeans', 'shoes', 'sneakers', 'footwear', 'watch', 'sunglasses', 'zara', 'h&m',
    'uniqlo', 'myntra', 'ajio', 'amazon shopping', 'flipkart', 'meesho', 'nykaa',
    'cosmetics', 'makeup', 'perfume', 'fragrance', 'skincare', 'salon', 'parlour',
    'haircut', 'hair spa', 'spa', 'massage', 'tattoo',
    // Luxury & Electronics
    'electronics', 'gadget', 'iphone', 'ipad', 'macbook', 'laptop', 'headphones',
    'airpods', 'smartwatch', 'camera', 'tv', 'monitor', 'gaming chair', 'jewelry',
    // Vacations & Outings
    'vacation', 'holiday', 'trip', 'resort', 'hotel', 'airbnb', 'flight', 'airline',
    'flight ticket', 'tour', 'sightseeing', 'amusement park', 'water park', 'travel booking',
  ];

  static const _savingsKeywords = [
    'savings', 'saving', 'emergency fund', 'rainy day', 'piggy bank', 'sinking fund',
    'reserve fund', 'stash', 'savings deposit',
  ];

  static const _salaryKeywords = [
    'salary', 'payroll', 'paycheck', 'wage', 'wages', 'stipend', 'employer',
    'monthly pay', 'salary credit', 'credited salary',
  ];

  static const _freelanceKeywords = [
    'freelance', 'freelancing', 'client', 'upwork', 'fiverr', 'contract', 'consulting',
    'gig', 'project payment', 'invoice', 'advisory',
  ];

  static const _investmentIncomeKeywords = [
    'dividend', 'dividends', 'interest', 'fd interest', 'savings interest',
    'capital gain', 'capital gains', 'returns', 'stock profit', 'rental income',
    'rent received', 'royalty', 'crypto profit', 'staking',
  ];

  static const _giftIncomeKeywords = [
    'gift', 'cash gift', 'birthday', 'festival', 'bonus', 'diwali bonus', 'cashback',
    'reward', 'scratch card', 'prize', 'lottery', 'refund',
  ];

  /// Classifies a transaction by its note/name and matches against user's categories.
  static ClassificationResult classify({
    required String text,
    required String transactionType, // 'expense' or 'income'
    required List<CategoryType> availableCategories,
  }) {
    final clean = text.trim().toLowerCase();
    if (clean.isEmpty) {
      final defaultCat = _findDefaultCategory(availableCategories, transactionType);
      return ClassificationResult(
        matchedCategory: defaultCat,
        categoryType: transactionType == 'income' ? 'salary' : 'need',
        suggestedCategoryName: defaultCat?.name ?? (transactionType == 'income' ? 'Salary' : 'Need'),
      );
    }

    if (transactionType == 'income') {
      return _classifyIncome(clean, availableCategories);
    } else {
      return _classifyExpense(clean, availableCategories);
    }
  }

  static ClassificationResult _classifyExpense(
    String text,
    List<CategoryType> categories,
  ) {
    // 1. Direct or partial match against existing user category names first!
    // If the user created a category named "Gym" or "Groceries" or "Mutual Funds",
    // give it top priority.
    for (final cat in categories) {
      if (cat.transactionType != 'expense') continue;
      final cName = cat.name.toLowerCase();
      if (text == cName || text.startsWith('$cName ') || text.endsWith(' $cName')) {
        return ClassificationResult(
          matchedCategory: cat,
          categoryType: _inferCategoryTypeFromName(cName, 'need'),
          suggestedCategoryName: cat.name,
          confidence: 0.95,
        );
      }
    }

    // 2. Keyword detection for high-level bucket: Investment, Need, Want, Savings
    int invScore = _countKeywordMatches(text, _investmentKeywords);
    int needScore = _countKeywordMatches(text, _needKeywords);
    int wantScore = _countKeywordMatches(text, _wantKeywords);
    int saveScore = _countKeywordMatches(text, _savingsKeywords);

    String detectedType = 'need';
    int maxScore = needScore;

    if (invScore > maxScore) {
      detectedType = 'investment';
      maxScore = invScore;
    }
    if (wantScore > maxScore) {
      detectedType = 'want';
      maxScore = wantScore;
    }
    if (saveScore > maxScore) {
      detectedType = 'savings';
      maxScore = saveScore;
    }

    // 3. Find the best matching CategoryType in user's workspace categories
    CategoryType? bestCat = _findBestCategoryForExpense(
      text: text,
      detectedType: detectedType,
      categories: categories,
    );

    return ClassificationResult(
      matchedCategory: bestCat,
      categoryType: detectedType,
      suggestedCategoryName: bestCat?.name ?? _capitalized(detectedType),
      confidence: maxScore > 0 ? 0.85 : 0.40,
    );
  }

  static ClassificationResult _classifyIncome(
    String text,
    List<CategoryType> categories,
  ) {
    int salScore = _countKeywordMatches(text, _salaryKeywords);
    int freeScore = _countKeywordMatches(text, _freelanceKeywords);
    int invIncScore = _countKeywordMatches(text, _investmentIncomeKeywords);
    int giftScore = _countKeywordMatches(text, _giftIncomeKeywords);

    String detectedType = 'salary';
    int maxScore = salScore;

    if (freeScore > maxScore) {
      detectedType = 'freelance';
      maxScore = freeScore;
    }
    if (invIncScore > maxScore) {
      detectedType = 'investment_income';
      maxScore = invIncScore;
    }
    if (giftScore > maxScore) {
      detectedType = 'gift';
      maxScore = giftScore;
    }

    // Match with user categories for income
    CategoryType? matched;
    for (final cat in categories) {
      if (cat.transactionType != 'income') continue;
      final cName = cat.name.toLowerCase();
      if (text.contains(cName) || cName.contains(text)) {
        matched = cat;
        break;
      }
    }

    // Fallback based on detected type
    matched ??= categories.firstWhere(
      (c) => c.transactionType == 'income' && c.name.toLowerCase().contains(detectedType.split('_')[0]),
      orElse: () => categories.firstWhere(
        (c) => c.transactionType == 'income',
        orElse: () => CategoryType(
          id: 'temp_income',
          name: _capitalized(detectedType),
          color: '#10B981',
          transactionType: 'income',
          icon: 'money',
        ),
      ),
    );

    return ClassificationResult(
      matchedCategory: matched,
      categoryType: detectedType,
      suggestedCategoryName: matched.name,
      confidence: maxScore > 0 ? 0.85 : 0.40,
    );
  }

  static int _countKeywordMatches(String text, List<String> keywords) {
    int score = 0;
    for (final kw in keywords) {
      if (text == kw) {
        score += 20;
      } else if (text.contains(kw)) {
        // Multi-word keywords (e.g. "mutual fund", "fixed deposit") get higher weight
        score += kw.contains(' ') ? 15 : 10;
      }
    }
    return score;
  }

  static String _inferCategoryTypeFromName(String name, String fallback) {
    final lower = name.toLowerCase();
    if (_investmentKeywords.any((k) => lower.contains(k))) return 'investment';
    if (_wantKeywords.any((k) => lower.contains(k))) return 'want';
    if (_needKeywords.any((k) => lower.contains(k))) return 'need';
    if (_savingsKeywords.any((k) => lower.contains(k))) return 'savings';
    return fallback;
  }

  static CategoryType? _findBestCategoryForExpense({
    required String text,
    required String detectedType,
    required List<CategoryType> categories,
  }) {
    final expenseCats = categories.where((c) => c.transactionType == 'expense').toList();
    if (expenseCats.isEmpty) return null;

    // A. Check if any category name is directly inside the text
    for (final cat in expenseCats) {
      final nameLower = cat.name.toLowerCase();
      if (text.contains(nameLower)) return cat;
    }

    // B. If detected is 'investment', look for Investment category or related
    if (detectedType == 'investment') {
      final invCat = expenseCats.firstWhere(
        (c) => c.name.toLowerCase().contains('invest') ||
               c.name.toLowerCase().contains('stock') ||
               c.name.toLowerCase().contains('mutual') ||
               c.name.toLowerCase().contains('fund'),
        orElse: () => expenseCats.firstWhere(
          (c) => c.name.toLowerCase() == 'investment',
          orElse: () => expenseCats.first,
        ),
      );
      return invCat;
    }

    // C. If detected is 'want', look for Dining / Entertainment / Shopping / Want
    if (detectedType == 'want') {
      final wantKeywords = ['want', 'dining', 'food', 'restaurant', 'shopping', 'entertainment', 'leisure'];
      for (final kw in wantKeywords) {
        final match = expenseCats.where((c) => c.name.toLowerCase().contains(kw)).firstOrNull;
        if (match != null) return match;
      }
    }

    // D. If detected is 'need', look for Need / Food / Grocery / Bills / Rent / Transport / Healthcare
    if (detectedType == 'need') {
      final needKeywords = ['need', 'grocer', 'food', 'bill', 'rent', 'transport', 'health'];
      for (final kw in needKeywords) {
        final match = expenseCats.where((c) => c.name.toLowerCase().contains(kw)).firstOrNull;
        if (match != null) return match;
      }
    }

    // E. Look for category named same as detectedType
    final directTypeMatch = expenseCats.where((c) => c.name.toLowerCase() == detectedType).firstOrNull;
    if (directTypeMatch != null) return directTypeMatch;

    return expenseCats.first;
  }

  static CategoryType? _findDefaultCategory(List<CategoryType> categories, String type) {
    return categories.where((c) => c.transactionType == type).firstOrNull;
  }

  static String _capitalized(String s) {
    if (s.isEmpty) return s;
    return s[0].toUpperCase() + s.substring(1);
  }
}
