import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/gemini_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/local_notification_service.dart';
import '../../../core/utils/formatters.dart';
import '../../transactions/models/transaction.dart';
import '../../workspace/providers/workspace_provider.dart';

class SmartAiInput extends ConsumerStatefulWidget {
  final String currency;
  const SmartAiInput({super.key, required this.currency});

  @override
  ConsumerState<SmartAiInput> createState() => _SmartAiInputState();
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
    super.dispose();
  }

  /// Maps the app language to a speech-recognition locale so voice input
  /// understands the language the user actually speaks.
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
            setState(() {
              _controller.text = val.recognizedWords;
              if (val.finalResult) {
                _isListening = false;
                _processInput(val.recognizedWords);
              }
            });
          },
        );
      }
    }
  }

  Future<void> _processInput(String text) async {
    if (text.trim().isEmpty) return;
    
    setState(() => _isProcessing = true);
    
    try {
      final user = ref.read(currentUserProvider);
      if (user == null) return;

      final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

      final parsed = await ref.read(geminiServiceProvider).parseTransaction(user.uid, text);
      
      if (parsed['status'] == 'error' || parsed['amount'] == null || parsed['amount'] <= 0) {
        if (mounted) {
          _showErrorDialog(parsed['message'] ?? "I didn't catch an amount. Please try saying something like 'Spent 200 on food'.");
        }
        return;
      }

      final tx = Transaction(
        userId: workspaceId,
        amount: (parsed['amount'] as num).toDouble(),
        category: parsed['category'] ?? 'General',
        categoryType: parsed['type'] == 'income' 
            ? (parsed['category']?.toString().toLowerCase().contains('salary') == true ? 'salary' : 'income') 
            : 'need',
        date: DateTime.now().millisecondsSinceEpoch,
        note: parsed['note'] ?? text,
        type: parsed['type'] ?? 'expense',
        icon: _inferIcon(parsed['category'] ?? ''),
      );

      await ref.read(firestoreServiceProvider).transactions.add(tx.toMap());
      
      // Evaluate backend-driven notification rules (non-blocking)
      ref.read(firestoreServiceProvider).evaluateNotificationRules(
        user.uid,
        tx.toMap(),
        (title, body) => ref.read(localNotificationServiceProvider).showNotification(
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
        
        Future.delayed(const Duration(seconds: 4), () {
          if (mounted) setState(() => _showConfirmation = false);
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to parse: $e'), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  String _inferIcon(String category) {
    final cat = category.toLowerCase();
    if (cat.contains('food') || cat.contains('restaurant') || cat.contains('tea')) return 'pizza';
    if (cat.contains('salary') || cat.contains('income')) return 'money';
    if (cat.contains('rent') || cat.contains('house')) return 'house';
    if (cat.contains('bill') || cat.contains('electricity')) return 'lightning';
    if (cat.contains('transport') || cat.contains('car') || cat.contains('uber')) return 'car';
    if (cat.contains('shopping')) return 'bag';
    if (cat.contains('freelance') || cat.contains('work')) return 'briefcase';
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
    
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.success.withOpacity(0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.success.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(PhosphorIcons.checkCircle(), color: AppColors.success, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Transaction Saved!', 
                  style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold, fontSize: 13)),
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
