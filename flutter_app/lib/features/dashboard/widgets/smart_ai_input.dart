import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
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
  const SmartAiInput({super.key, required this.currency});

  @override
  ConsumerState<SmartAiInput> createState() => _SmartAiInputState();
}

/// Maps spoken keywords to likely transaction types so voice input
/// categorises intelligently without needing AI credits.
/// Works with user-created categories by matching individual words
/// and keyword relationships.
const _keywordCategoryMap = {
  'food': ['food', 'restaurant', 'pizza', 'burger', 'lunch', 'dinner', 'breakfast', 'snack', 'meal', 'eat', 'dine', 'zomato', 'swiggy', 'groceries', 'grocery', 'vegetable', 'fruit', 'milk', 'bread', 'tea', 'coffee', 'cafe', 'bakery'],
  'rent': ['rent', 'house', 'apartment', 'flat', 'lease', 'tenancy', 'accommodation'],
  'salary': ['salary', 'wage', 'paycheck', 'pay', 'income', 'credited', 'received', 'monthly pay'],
  'bills': ['bill', 'electricity', 'water', 'internet', 'phone', 'mobile', 'recharge', 'utility', 'gas', 'wifi', 'broadband', 'maintenance'],
  'transport': ['uber', 'ola', 'taxi', 'cab', 'auto', 'bus', 'train', 'metro', 'fuel', 'petrol', 'diesel', 'transport', 'fare', 'toll', 'parking', 'commute', 'travel'],
  'shopping': ['shopping', 'amazon', 'flipkart', 'myntra', 'clothes', 'apparel', 'wear', 'footwear', 'online', 'store', 'mall', 'clothing'],
  'healthcare': ['medicine', 'doctor', 'hospital', 'clinic', 'health', 'pharmacy', 'medical', 'dentist', 'eye', 'checkup', 'lab', 'treatment'],
  'entertainment': ['movie', 'netflix', 'prime', 'hotstar', 'entertainment', 'game', 'gaming', 'music', 'concert', 'ticket', 'cinema', 'theatre'],
  'freelance': ['freelance', 'freelancing', 'business', 'project', 'contract', 'gig', 'client', 'consulting'],
  'investment': ['investment', 'invest', 'mutual', 'fund', 'stock', 'share', 'fd', 'fixed deposit', 'sip', 'trading', 'dividend'],
  'education': ['education', 'course', 'class', 'training', 'school', 'college', 'university', 'book', 'library', 'fee', 'tuition', 'coaching'],
  'insurance': ['insurance', 'life', 'health', 'vehicle', 'bike', 'car insurance', 'premium'],
  'gift': ['gift', 'donation', 'charity', 'donate', 'present', 'give', 'offering'],
  'travel': ['travel', 'trip', 'vacation', 'holiday', 'hotel', 'flight', 'airline', 'booking', 'tour'],
  'subscription': ['subscription', 'membership', 'premium', 'renew', 'renewal', 'monthly', 'weekly subscription'],
  'groceries': ['supermarket', 'mart', 'store', 'market', 'provisions'],
};

/// Scores a user category against spoken text by checking:
///  1. Full category name mentioned in text (highest confidence)
///  2. Individual words from category name appearing in text
///  3. Keyword group matches (e.g. "groceries" → food group)
///  4. Income/expense type bonus
int _scoreCategory(String catLower, String lowerText, List<String> catWords) {
  int score = 0;

  // 1. Full category name appears in speech (e.g. "groceries" matches "Groceries & Household")
  if (lowerText.contains(catLower)) {
    score += catLower.length * 3;
  }

  // 2. Any word from the category name appears in speech
  //    (e.g. category "Eating Out" → speech mentions "eating" or "out")
  for (final word in catWords) {
    if (word.length >= 3 && lowerText.contains(word)) {
      score += word.length * 2;
    }
  }

  // 3. Keyword group matching — find which keyword groups relate to this category
  //    then check how many of those keywords appear in the speech
  final matchedGroups = <String>{};
  for (final entry in _keywordCategoryMap.entries) {
    final groupKey = entry.key;
    final groupKeywords = entry.value;

    // Does this category relate to this keyword group?
    final relatesToGroup = catLower.contains(groupKey) ||
        groupKey.contains(catLower) ||
        catWords.any((w) => groupKeywords.any((kw) => w.contains(kw) || kw.contains(w)));

    if (relatesToGroup) {
      matchedGroups.add(groupKey);
    }
  }

  // Score each matched group's keywords found in the text
  for (final group in matchedGroups) {
    for (final kw in _keywordCategoryMap[group]!) {
      if (lowerText.contains(kw)) {
        score += kw.length;
      }
    }
  }

  return score;
}

String _matchCategoryByKeywords(String text, List<CategoryType> userCategories) {
  final lower = text.toLowerCase();

  final scores = <String, int>{};
  for (final cat in userCategories) {
    final catLower = cat.name.toLowerCase();
    final catWords = catLower.split(RegExp(r'[\s/&,()\-+]+')).where((w) => w.length >= 2).toList();

    int score = _scoreCategory(catLower, lower, catWords);

    // Income/expense type bonus
    if (cat.transactionType == 'income') {
      final incomeWords = ['salary', 'received', 'got', 'credited', 'bonus', 'profit', 'dividend', 'refund', 'income', 'plus', 'freelance', 'business'];
      if (incomeWords.any((w) => lower.contains(w))) score += 8;
    }

    if (score > 0) scores[cat.name] = score;
  }

  if (scores.isNotEmpty) {
    return scores.entries.reduce((a, b) => a.value > b.value ? a : b).key;
  }

  final type = _detectType(text);
  final fallback = userCategories.where((c) => c.transactionType == type).toList()
    ..sort((a, b) => a.name.length.compareTo(b.name.length));
  if (fallback.isNotEmpty) return fallback.first.name;

  return 'General';
}

String _detectType(String text) {
  final lower = text.toLowerCase();
  final incomeWords = ['salary', 'received', 'got', 'credited', 'bonus', 'profit', 'dividend', 'refund', 'income', 'plus', 'freelance', 'business'];
  final expenseWords = ['spent', 'paid', 'bought', 'gave', 'bill', 'purchase', 'debited', 'minus', 'gave', 'pay', 'buy'];

  for (final w in incomeWords) {
    if (lower.contains(w)) return 'income';
  }
  for (final w in expenseWords) {
    if (lower.contains(w)) return 'expense';
  }
  return 'expense';
}

class _SmartAiInputState extends ConsumerState<SmartAiInput> {
  final _controller = TextEditingController();
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;
  bool _isProcessing = false;
  int _placeholderIndex = 0;
  Timer? _placeholderTimer;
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

  Future<void> _toggleListening() async {
    final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;

    if (isOffline) {
      _showOfflineVoiceWarning();
      return;
    }

    if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
    } else {
      bool available = await _speech.initialize();
      if (available) {
        setState(() => _isListening = true);
        _speech.listen(
          localeId: _speechLocale,
          onResult: (val) {
            _controller.text = val.recognizedWords;
            if (val.finalResult) {
              if (!_isListening) return;
              _isListening = false;
              _speech.stop();
              setState(() {});
              _processInput(val.recognizedWords);
            } else {
              setState(() {});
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

      final matchedCat = categories.firstWhere(
        (c) => c.name.toLowerCase() == categoryName.toLowerCase(),
        orElse: () => categories.firstWhere(
          (c) => c.transactionType == type,
          orElse: () => CategoryType(id: '', name: categoryName, color: '#3B82F6', transactionType: type),
        ),
      );

      final tx = Transaction(
        userId: user.uid,
        workspaceId: workspaceId,
        amount: (parsed['amount'] as num).toDouble(),
        category: matchedCat.name,
        categoryType: matchedCat.transactionType,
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
        await saveFuture;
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
        showNotification: (title, body) => ref.read(localNotificationServiceProvider).showNotification(
          id: DateTime.now().millisecondsSinceEpoch.hashCode,
          title: title,
          body: body,
        ),
      );

      if (mounted) {
        setState(() {
          _lastSavedTx = tx;
          _showConfirmation = true;
          _controller.clear();
        });
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('🎉 Transaction of ${Formatters.compactCurrency(tx.amount)} added!'),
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

    // 3. Match Category using smart keyword engine
    final category = _matchCategoryByKeywords(input, userCategories);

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
          Text('${isIncome ? '+' : '-'}${Formatters.compactCurrency(tx.amount, currencyCode: widget.currency)}',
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
  const _ActionButton({required this.icon, required this.onTap, this.isActive = false, required this.color});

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