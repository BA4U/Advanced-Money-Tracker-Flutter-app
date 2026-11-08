import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import '../../../core/services/in_app_review_service.dart';
import '../../../core/utils/haptics.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/local_notification_service.dart';
import '../../../core/services/budget_alert_service.dart';
import '../../../core/services/connectivity_service.dart';
import '../../../core/services/offline_sync_service.dart';
import '../../../core/utils/formatters.dart';
import '../../transactions/models/transaction.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../transactions/providers/category_provider.dart';
import '../../transactions/models/category_type.dart';

class SmartAiInput extends ConsumerStatefulWidget {
  final String currency;
  final GlobalKey? micKey;
  const SmartAiInput({super.key, required this.currency, this.micKey});

  @override
  ConsumerState<SmartAiInput> createState() => _SmartAiInputState();
}

/// Maps spoken keywords to likely transaction types so voice input
/// categorises intelligently without needing AI credits.
/// Works with user-created categories by matching individual words
/// and keyword relationships.
const _keywordCategoryMap = {
  'food': [
    'food', 'restaurant', 'pizza', 'burger', 'lunch', 'dinner', 'breakfast',
    'snack', 'meal', 'eat', 'dine', 'zomato', 'swiggy', 'groceries', 'grocery',
    'vegetable', 'fruit', 'milk', 'bread', 'tea', 'coffee', 'cafe', 'bakery',
    'khana', 'chai', 'nashta', 'doodh', 'sabzi', 'roti', 'biscuit', 'maggi'
  ],
  'rent': ['rent', 'house', 'apartment', 'flat', 'lease', 'tenancy', 'accommodation', 'kiraya'],
  'salary': ['salary', 'wage', 'paycheck', 'monthly salary', 'stipend'],
  'bills': [
    'bill', 'electricity', 'water', 'internet', 'phone', 'mobile', 'recharge',
    'utility', 'gas', 'wifi', 'broadband', 'maintenance', 'bijli', 'paani',
    'cylinder', 'lpg', 'dth'
  ],
  'transport': [
    'uber', 'ola', 'taxi', 'cab', 'auto', 'bus', 'train', 'metro', 'fuel',
    'petrol', 'diesel', 'cng', 'transport', 'fare', 'toll', 'parking', 'commute',
    'travel', 'bike', 'car', 'vehicle', 'activa', 'scooter', 'rapido', 'rickshaw'
  ],
  'shopping': [
    'shopping', 'amazon', 'flipkart', 'myntra', 'clothes', 'apparel', 'wear',
    'footwear', 'online', 'store', 'mall', 'clothing', 'shoes', 'dress', 'shirt',
    'pants', 'kapde'
  ],
  'healthcare': [
    'medicine', 'doctor', 'hospital', 'clinic', 'health', 'pharmacy', 'medical',
    'dentist', 'eye', 'checkup', 'lab', 'treatment', 'dawai', 'tablet', 'syrup'
  ],
  'entertainment': [
    'movie', 'netflix', 'prime', 'hotstar', 'entertainment', 'game', 'gaming',
    'music', 'concert', 'ticket', 'cinema', 'theatre', 'film'
  ],
  'freelance': [
    'freelance', 'freelancing', 'client project', 'contract work', 'gig work',
    'consulting fee', 'design fee'
  ],
  'investment': [
    'investment', 'invest', 'mutual fund', 'stock', 'share', 'fd',
    'fixed deposit', 'sip', 'trading', 'crypto', 'gold'
  ],
  'education': [
    'education', 'course', 'class', 'training', 'school', 'college',
    'university', 'book', 'library', 'fee', 'tuition', 'coaching', 'fees'
  ],
  'insurance': [
    'insurance', 'life insurance', 'health insurance', 'vehicle insurance',
    'bike insurance', 'car insurance', 'policy premium'
  ],
  'gift': ['gift', 'donation', 'charity', 'donate', 'present', 'shagun', 'chanda'],
  'travel': ['travel', 'trip', 'vacation', 'holiday', 'hotel', 'flight', 'airline', 'booking', 'tour'],
  'subscription': ['subscription', 'membership', 'premium', 'renew', 'renewal'],
  'groceries': ['supermarket', 'mart', 'store', 'market', 'provisions', 'kirana', 'rashan', 'ration'],
};

/// Scores a user category against spoken text by checking:
///  1. Full category name mentioned in text (highest confidence)
///  2. Individual words from category name appearing in text
///  3. Keyword group matches (e.g. "petrol" → transport group)
int _scoreCategory(String catLower, String lowerText, List<String> catWords) {
  int score = 0;

  // 1. Full category name appears in speech (e.g. "transport" matches "Transport")
  if (lowerText.contains(catLower)) {
    score += catLower.length * 4;
  }

  // 2. Any word from the category name appears in speech
  for (final word in catWords) {
    if (word.length >= 3 && lowerText.contains(word)) {
      score += word.length * 3;
    }
  }

  // 3. Keyword group matching — find which keyword groups relate to this category
  final matchedGroups = <String>{};
  for (final entry in _keywordCategoryMap.entries) {
    final groupKey = entry.key;
    final groupKeywords = entry.value;

    final relatesToGroup = catLower.contains(groupKey) ||
        groupKey.contains(catLower) ||
        catWords.any((w) => groupKeywords.any((kw) => w == kw || kw.contains(w) || w.contains(kw)));

    if (relatesToGroup) {
      matchedGroups.add(groupKey);
    }
  }

  // Score each matched group's keywords found in the text
  for (final group in matchedGroups) {
    for (final kw in _keywordCategoryMap[group]!) {
      if (RegExp(r'\b' + RegExp.escape(kw) + r'\b').hasMatch(lowerText) || lowerText.contains(kw)) {
        score += kw.length * 2;
      }
    }
  }

  return score;
}

String _matchCategoryByKeywords(String text, List<CategoryType> userCategories, String type) {
  final lower = text.toLowerCase();

  // STRICT RULE: Only consider categories that match the detected transaction type!
  // An expense MUST NEVER be assigned to an income category, and vice versa.
  final eligibleCategories = userCategories
      .where((c) => c.transactionType.toLowerCase() == type.toLowerCase())
      .toList();

  if (eligibleCategories.isEmpty) {
    return type == 'income' ? 'Salary' : 'General';
  }

  final scores = <String, int>{};
  for (final cat in eligibleCategories) {
    final catLower = cat.name.toLowerCase();
    final catWords = catLower.split(RegExp(r'[\s/&,()\-+]+')).where((w) => w.length >= 2).toList();

    int score = _scoreCategory(catLower, lower, catWords);

    // Direct high-confidence boost for common everyday transactions
    if (type == 'expense') {
      if ((catLower.contains('transport') || catLower.contains('fuel') || catLower.contains('travel') || catLower.contains('vehicle')) &&
          (lower.contains('petrol') || lower.contains('diesel') || lower.contains('fuel') || lower.contains('cng') || lower.contains('auto') || lower.contains('cab') || lower.contains('uber') || lower.contains('ola'))) {
        score += 30;
      }
      if ((catLower.contains('food') || catLower.contains('dine') || catLower.contains('restaurant')) &&
          (lower.contains('tea') || lower.contains('chai') || lower.contains('coffee') || lower.contains('lunch') || lower.contains('dinner') || lower.contains('pizza') || lower.contains('burger') || lower.contains('swiggy') || lower.contains('zomato'))) {
        score += 30;
      }
      if ((catLower.contains('bill') || catLower.contains('utility')) &&
          (lower.contains('bill') || lower.contains('electricity') || lower.contains('recharge') || lower.contains('bijli') || lower.contains('wifi') || lower.contains('water'))) {
        score += 30;
      }
      if ((catLower.contains('grocer') || catLower.contains('mart')) &&
          (lower.contains('grocery') || lower.contains('groceries') || lower.contains('milk') || lower.contains('doodh') || lower.contains('sabzi') || lower.contains('vegetables'))) {
        score += 30;
      }
    } else {
      // Income boosts
      if (catLower.contains('salary') && (lower.contains('salary') || lower.contains('paycheck') || lower.contains('credited'))) {
        score += 30;
      }
      if (catLower.contains('freelance') && (lower.contains('freelance') || lower.contains('client') || lower.contains('project'))) {
        score += 30;
      }
    }

    if (score > 0) scores[cat.name] = score;
  }

  if (scores.isNotEmpty) {
    return scores.entries.reduce((a, b) => a.value > b.value ? a : b).key;
  }

  // Fallback to logical default category within the same transaction type
  if (type == 'expense') {
    if (lower.contains('petrol') || lower.contains('diesel') || lower.contains('fuel') || lower.contains('auto') || lower.contains('cab')) {
      final transportCat = eligibleCategories.firstWhere(
        (c) => c.name.toLowerCase().contains('transport') || c.name.toLowerCase().contains('fuel') || c.name.toLowerCase().contains('travel'),
        orElse: () => eligibleCategories.first,
      );
      return transportCat.name;
    }
    if (lower.contains('food') || lower.contains('tea') || lower.contains('chai') || lower.contains('coffee') || lower.contains('lunch') || lower.contains('dinner')) {
      final foodCat = eligibleCategories.firstWhere(
        (c) => c.name.toLowerCase().contains('food') || c.name.toLowerCase().contains('dining'),
        orElse: () => eligibleCategories.first,
      );
      return foodCat.name;
    }
  }

  eligibleCategories.sort((a, b) => a.name.length.compareTo(b.name.length));
  return eligibleCategories.first.name;
}

String _detectType(String text) {
  final lower = text.toLowerCase();

  // Explicit income keywords: user specifically talking about earning, getting money, or receiving
  final incomeWords = [
    'salary', 'income', 'earned', 'earning', 'received', 'credited', 'bonus',
    'dividend', 'refund', 'cashback', 'profit', 'got paid', 'client paid',
    'he sent me', 'she sent me', 'sent me', 'received from', 'got from',
    'paisa aaya', 'paise aaye', 'mila', 'mile', 'aaya', 'aaye'
  ];

  // Explicit expense keywords
  final expenseWords = [
    'spent', 'paid', 'bought', 'gave', 'bill', 'purchase', 'debited', 'minus',
    'kharcha', 'kharch', 'petrol', 'diesel', 'fuel', 'cng', 'recharge', 'food',
    'coffee', 'tea', 'chai', 'lunch', 'dinner', 'auto', 'cab', 'uber', 'ola',
    'metro', 'bus', 'fare', 'toll', 'grocery', 'groceries', 'doodh', 'milk',
    'vegetables', 'sabzi', 'medicine', 'dawai', 'rent', 'kiraya', 'electricity',
    'bijli', 'water', 'paani', 'wifi', 'internet', 'movie', 'shopping'
  ];

  for (final w in incomeWords) {
    if (lower.contains(w)) return 'income';
  }
  for (final w in expenseWords) {
    if (lower.contains(w)) return 'expense';
  }
  // Default to expense because everyday voice logs ("100 rupees petrol", "50 coffee") are expenses
  return 'expense';
}

class _SmartAiInputState extends ConsumerState<SmartAiInput> {
  final _controller = TextEditingController();
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;
  bool _isProcessing = false;
  int _placeholderIndex = 0;
  Timer? _placeholderTimer;
  Timer? _silenceTimer;
  Transaction? _lastSavedTx;
  bool _showConfirmation = false;

  final List<String> _placeholders = [
    "Speak or type: 'Spent 200 on food'",
    "Try saying: 'Salary received 5000'",
    "Try: '15 for tea'",
    "Try: 'Paid electricity bill 1200'"
  ];

  @override
  void initState() {
    super.initState();
    _startPlaceholderTimer();
  }

  void _startPlaceholderTimer() {
    _placeholderTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (mounted) {
        setState(() => _placeholderIndex = (_placeholderIndex + 1) % _placeholders.length);
      }
    });
  }

  @override
  void dispose() {
    _placeholderTimer?.cancel();
    _silenceTimer?.cancel();
    _controller.dispose();
    _speech.stop();
    super.dispose();
  }

  String get _speechLocale {
    final lang = Localizations.localeOf(context).languageCode;
    switch (lang) {
      case 'hi': return 'hi-IN';
      case 'es': return 'es-ES';
      case 'fr': return 'fr-FR';
      case 'de': return 'de-DE';
      case 'pt': return 'pt-BR';
      default: return 'en-IN';
    }
  }

  void _stopListeningAndProcess(String recognizedText) {
    _silenceTimer?.cancel();
    _silenceTimer = null;
    if (!_isListening) return;
    _speech.stop();
    setState(() => _isListening = false);
    final text = recognizedText.trim();
    if (text.isNotEmpty) {
      _processInput(text);
    }
  }

  Future<void> _toggleListening() async {
    final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;

    if (isOffline) {
      _showOfflineVoiceWarning();
      return;
    }

    if (_isListening) {
      _silenceTimer?.cancel();
      _silenceTimer = null;
      await _speech.stop();
      setState(() => _isListening = false);
      if (_controller.text.trim().isNotEmpty) {
        _processInput(_controller.text.trim());
      }
    } else {
      bool available = await _speech.initialize(
        onError: (val) {
          debugPrint('Speech error: ${val.errorMsg}');
          _silenceTimer?.cancel();
          _silenceTimer = null;
          if (mounted) setState(() => _isListening = false);
        },
        onStatus: (status) {
          debugPrint('Speech status: $status');
          if (status == 'done' || status == 'notListening') {
            if (_isListening) {
              _silenceTimer?.cancel();
              _silenceTimer = null;
              if (mounted) {
                setState(() => _isListening = false);
                if (_controller.text.trim().isNotEmpty) {
                  _processInput(_controller.text.trim());
                }
              }
            }
          }
        },
      );
      if (available) {
        setState(() => _isListening = true);
        _speech.listen(
          localeId: _speechLocale,
          listenMode: stt.ListenMode.confirmation,
          pauseFor: const Duration(seconds: 2),
          listenFor: const Duration(seconds: 30),
          cancelOnError: false,
          onResult: (val) {
            _controller.text = val.recognizedWords;
            setState(() {});

            // Auto-stop after silence threshold (1.8s of no new speech)
            _silenceTimer?.cancel();
            if (val.recognizedWords.trim().isNotEmpty) {
              _silenceTimer = Timer(const Duration(milliseconds: 1800), () {
                _stopListeningAndProcess(_controller.text);
              });
            }

            // Also trigger if speech recognition reports final result
            if (val.finalResult && val.recognizedWords.trim().isNotEmpty) {
              _silenceTimer?.cancel();
              _stopListeningAndProcess(val.recognizedWords);
            }
          },
        );
      }
    }
  }

  void _showOfflineVoiceWarning() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.warning.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(PhosphorIcons.cloudSlash(PhosphorIconsStyle.fill), color: AppColors.warning, size: 32),
            ),
            const SizedBox(height: 20),
            const Text(
              'Internet Required',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w900, fontSize: 22),
            ),
          ],
        ),
        content: const Text(
          'Smart Voice input requires an internet connection for high-accuracy processing.\n\nDon\'t worry! You can still type your transaction manually and it will sync automatically when you\'re back online.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textMuted, fontSize: 15, fontWeight: FontWeight.w500, height: 1.5),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                elevation: 0,
              ),
              child: const Text('I\'ll Type It Instead', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _processInput(String text) async {
    text = text.trim();
    if (text.isEmpty) return;

    if (_isProcessing) return;
    setState(() => _isProcessing = true);

    try {
      final user = ref.read(currentUserProvider);
      if (user == null) return;

      final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
      final categories = ref.read(categoryTypesProvider).valueOrNull ?? [];

      final parsed = _parseLocally(text, categories);

      if (parsed['status'] == 'error' || parsed['amount'] == null || parsed['amount'] <= 0) {
        if (mounted) {
          _showErrorDialog(parsed['message'] ?? "I didn't catch an amount. Please try something like 'Spent 200 on food'.");
        }
        return;
      }

      final type = parsed['type'] as String;
      final categoryName = parsed['category'] as String;

      // STRICT TYPE ISOLATION: Expense categories must only come from expenses; Income from income.
      final eligibleCategories = categories
          .where((c) => c.transactionType.toLowerCase() == type.toLowerCase())
          .toList();

      final matchedCat = eligibleCategories.firstWhere(
        (c) => c.name.toLowerCase() == categoryName.toLowerCase(),
        orElse: () => eligibleCategories.isNotEmpty
            ? eligibleCategories.first
            : CategoryType(
                id: '',
                name: categoryName,
                color: type == 'income' ? '#10B981' : '#3B82F6',
                transactionType: type,
              ),
      );

      final tx = Transaction(
        userId: user.uid,
        workspaceId: workspaceId,
        amount: (parsed['amount'] as num).toDouble(),
        category: matchedCat.name,
        categoryId: matchedCat.id.isNotEmpty ? matchedCat.id : null,
        categoryType: type == 'income'
            ? 'salary'
            : (matchedCat.name.toLowerCase() == 'want'
                ? 'want'
                : (matchedCat.name.toLowerCase() == 'need' ? 'need' : 'need')),
        date: DateTime.now().millisecondsSinceEpoch,
        note: parsed['note'] as String? ?? text,
        type: type,
        icon: matchedCat.icon ?? _inferIcon(matchedCat.name),
      );

      final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;
      final saveFuture = ref.read(firestoreServiceProvider).addTransaction(tx);
      
      if (isOffline) {
        unawaited(ref.read(offlineSyncServiceProvider).markPending());
      } else {
        try {
          await saveFuture.timeout(const Duration(milliseconds: 1000));
        } on TimeoutException {
          debugPrint('SmartInput save: server ack pending, local write committed.');
        }
      }

      ref.read(firestoreServiceProvider).recordLog(
        workspaceId: workspaceId,
        userId: user.uid,
        userName: user.displayName ?? user.email?.split('@').first ?? 'User',
        action: 'added',
        entityType: 'transaction',
        entityName: tx.note.isNotEmpty ? tx.note : tx.category,
      );

      ref.read(firestoreServiceProvider).evaluateNotificationRules(
        user.uid,
        tx.toMap(),
        (title, body) => ref.read(localNotificationServiceProvider).showNotification(
          id: DateTime.now().millisecondsSinceEpoch.hashCode,
          title: title,
          body: body,
        ),
      );

      ref.read(budgetAlertServiceProvider).checkTransactionBudget(
        userId: user.uid,
        txData: tx.toMap(),
      );

      // Check milestone for Play Store in-app review (non-blocking, silent fallback)
      unawaited(() async {
        try {
          final prefs = await SharedPreferences.getInstance();
          final count = (prefs.getInt('user_logged_transactions_count') ?? 0) + 1;
          await prefs.setInt('user_logged_transactions_count', count);
          await InAppReviewService.checkAndRequestMilestoneReview(transactionCount: count);
        } catch (e) {
          debugPrint('[InAppReview] Milestone trigger error (handled): $e');
        }
      }());

      if (mounted) {
        Haptics.success();
        setState(() {
          _lastSavedTx = tx;
          _showConfirmation = true;
          _controller.clear();
        });
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('🎉 Transaction of ${Formatters.currency(tx.amount)} added!'),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );

        Future.delayed(const Duration(seconds: 4), () {
          if (mounted) setState(() => _showConfirmation = false);
        });
      }
    } catch (e) {
      debugPrint('SmartInput save error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save. Please try again.'), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Map<String, dynamic> _parseLocally(String input, List<CategoryType> userCategories) {
    final text = input.toLowerCase().trim();

    // 1. Extract Amount
    double? amount;
    String amountStr = '';
    final amountRegex = RegExp(r'(\d+[.,]?\d*)\s*([kK]?)');
    final match = amountRegex.firstMatch(text);

    if (match != null) {
      amountStr = match.group(0)!;
      final valuePart = match.group(1)!.replaceAll(',', '');
      amount = double.tryParse(valuePart);
      if (amount != null && match.group(2)!.toLowerCase() == 'k') {
        amount *= 1000;
      }
    }

    if (amount == null || amount <= 0) {
      return {'status': 'error', 'message': 'Could not find a valid amount.'};
    }

    // 2. Determine Type
    final type = _detectType(input);

    // 3. Match Category using smart keyword engine strictly within matching type
    final category = _matchCategoryByKeywords(input, userCategories, type);

    // 4. Extract Note — strip amount and known words
    String note = input;
    note = note.replaceFirst(RegExp(amountStr, caseSensitive: false), '');
    note = note.replaceFirst(RegExp(RegExp.escape(category), caseSensitive: false), '');
    final stripWords = ['spent', 'paid', 'bought', 'gave', 'purchase', 'received', 'got', 'credited', 'salary', 'on', 'for', 'at', 'to', 'from', 'bill', 'paid for', 'pay'];
    for (final w in stripWords) {
      note = note.replaceFirst(RegExp('\\b$w\\b', caseSensitive: false), '');
    }
    note = note.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (note.isEmpty) note = input;

    return {
      'status': 'success',
      'amount': amount,
      'type': type,
      'category': category,
      'note': note,
    };
  }

  String _inferIcon(String category) {
    final cat = category.toLowerCase();
    if (cat.contains('food') || cat.contains('restaurant') || cat.contains('grocery')) return 'pizza';
    if (cat.contains('salary') || cat.contains('income') || cat.contains('freelance')) return 'money';
    if (cat.contains('rent') || cat.contains('house') || cat.contains('home')) return 'house';
    if (cat.contains('bill') || cat.contains('electricity') || cat.contains('utility')) return 'lightning';
    if (cat.contains('transport') || cat.contains('car') || cat.contains('uber') || cat.contains('fuel')) return 'car';
    if (cat.contains('shopping') || cat.contains('clothes')) return 'bag';
    if (cat.contains('health') || cat.contains('medicine') || cat.contains('doctor')) return 'heart';
    if (cat.contains('entertainment') || cat.contains('movie') || cat.contains('game')) return 'game';
    if (cat.contains('education') || cat.contains('book') || cat.contains('course')) return 'book';
    if (cat.contains('investment') || cat.contains('stock') || cat.contains('fund')) return 'chart';
    if (cat.contains('travel') || cat.contains('hotel') || cat.contains('flight')) return 'airplane';
    if (cat.contains('subscription') || cat.contains('membership')) return 'repeat';
    return 'tag';
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Icon(PhosphorIcons.warningCircle(PhosphorIconsStyle.fill), color: AppColors.warning),
            const SizedBox(width: 12),
            const Text('Clarity Needed', style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w900)),
          ],
        ),
        content: Text(message, style: const TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w500)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Got it', style: TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: AppColors.surface.withOpacity(_isListening ? 0.8 : 0.6),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _isListening ? AppColors.primaryColor : AppColors.border.withOpacity(0.3),
              width: 1.5,
            ),
            boxShadow: [
              if (_isListening)
                BoxShadow(color: AppColors.primaryColor.withOpacity(0.2), blurRadius: 12, spreadRadius: 2),
            ],
          ),
          child: Row(
            children: [
              const SizedBox(width: 12),
              Icon(
                _isProcessing ? PhosphorIcons.circleNotch() : PhosphorIcons.sparkle(),
                color: AppColors.primaryColor,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _controller,
                  onSubmitted: _processInput,
                  style: const TextStyle(color: AppColors.textMain, fontSize: 14, fontWeight: FontWeight.w500),
                  decoration: InputDecoration(
                    hintText: _isListening ? 'Listening...' : _placeholders[_placeholderIndex],
                    hintStyle: TextStyle(color: AppColors.textMuted.withOpacity(0.4), fontSize: 13),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    isDense: true,
                    filled: false,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              if (_controller.text.isNotEmpty && !_isListening)
                IconButton(
                  icon: Icon(PhosphorIcons.paperPlaneRight(), color: AppColors.primaryColor, size: 20),
                  onPressed: () => _processInput(_controller.text),
                ),
              _ActionButton(
                key: widget.micKey,
                icon: _isListening ? PhosphorIcons.stop() : PhosphorIcons.microphone(),
                onTap: _toggleListening,
                isActive: _isListening,
                color: _isListening ? AppColors.danger : AppColors.primaryColor,
              ),
            ],
          ),
        ),
        if (_showConfirmation && _lastSavedTx != null)
          _buildConfirmationCard(),
      ],
    );
  }

  Widget _buildConfirmationCard() {
    final tx = _lastSavedTx!;
    final isIncome = tx.type == 'income';
    final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isOffline ? AppColors.warning.withOpacity(0.1) : AppColors.success.withOpacity(0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isOffline ? AppColors.warning.withOpacity(0.3) : AppColors.success.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(
            isOffline ? PhosphorIcons.cloudSlash() : PhosphorIcons.checkCircle(), 
            color: isOffline ? AppColors.warning : AppColors.success, 
            size: 20
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      isOffline ? 'Saved locally' : 'Saved!', 
                      style: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold, fontSize: 13)
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.primaryColor.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(tx.category, style: const TextStyle(color: AppColors.primaryColor, fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                Text(tx.note,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
              ],
            ),
          ),
          Text('${isIncome ? '+' : '-'}${Formatters.currency(tx.amount, currencyCode: widget.currency)}',
            style: TextStyle(
              color: isIncome ? AppColors.income : AppColors.expense,
              fontWeight: FontWeight.w900,
              fontSize: 14,
            )),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool isActive;
  final Color color;
  const _ActionButton({super.key, required this.icon, required this.onTap, this.isActive = false, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(4),
      child: Material(
        color: isActive ? color.withOpacity(0.1) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(10),
            child: Icon(icon, color: color, size: 22),
          ),
        ),
      ),
    );
  }
}