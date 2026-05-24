import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:shared_preferences/shared_preferences.dart';

final geminiServiceProvider = Provider<GeminiService>((ref) => GeminiService());

class GeminiService {
  GenerativeModel? _model;

  Future<GenerativeModel> _getModel() async {
    if (_model != null) return _model!;
    final prefs = await SharedPreferences.getInstance();
    final apiKey = prefs.getString('gemini_api_key') ?? '';
    _model = GenerativeModel(model: 'gemini-2.0-flash', apiKey: apiKey);
    return _model!;
  }

  Future<String> getFinancialAdvice(String query, String context) async {
    try {
      final model = await _getModel();
      final prompt = '''
You are a financial coach. The user asks: "$query"
Here is their financial context:
$context

Provide helpful, actionable financial advice in markdown format. Keep it concise.
''';
      final response = await model.generateContent([Content.text(prompt)]);
      return response.text ?? 'Unable to generate advice. Please try again.';
    } catch (e) {
      return _getMockAdvice(query);
    }
  }

  Future<Map<String, dynamic>> parseTransaction(String text) async {
    try {
      final model = await _getModel();
      final prompt = '''
Parse this transaction text into JSON format: "$text"
Return a JSON object with: amount (number), category (string), type ("income" or "expense"), note (string).
If unclear, make your best guess. Return ONLY valid JSON.
''';
      final response = await model.generateContent([Content.text(prompt)]);
      if (response.text != null) {
        return jsonDecode(response.text!);
      }
    } catch (_) {}
    return _parseLocally(text);
  }

  Map<String, dynamic> _parseLocally(String text) {
    final lower = text.toLowerCase();
    double amount = 0;
    final amountMatch = RegExp(r'(\d+[.,]?\d*)').firstMatch(lower);
    if (amountMatch != null) {
      amount = double.tryParse(amountMatch.group(1)!.replaceAll(',', '')) ?? 0;
    }

    if (lower.contains('salary') || lower.contains('income') ||
        lower.contains('received') || lower.contains('credited')) {
      return {'amount': amount, 'category': 'salary', 'type': 'income', 'note': text};
    }
    return {'amount': amount, 'category': 'other', 'type': 'expense', 'note': text};
  }

  String _getMockAdvice(String query) {
    if (query.toLowerCase().contains('save') || query.toLowerCase().contains('saving')) {
      return '''
### Savings Tips
- **50/30/20 Rule**: Allocate 50% for needs, 30% for wants, 20% for savings
- **Emergency Fund**: Build 3-6 months of expenses
- **Automate**: Set up automatic transfers to savings
''';
    }
    return '''
### Financial Health Check
- Track all expenses to identify spending patterns
- Review subscriptions monthly
- Set specific financial goals with deadlines
- Consider the debt snowball method for loans
''';
  }
}
