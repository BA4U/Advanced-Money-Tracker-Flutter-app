import 'dart:convert';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

final geminiServiceProvider = Provider<GeminiService>((ref) => GeminiService());

class GeminiService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<bool> _isRateLimited() async {
    final user = _db.collection('users').doc(); // In real usage, you'd pass the UID
    // But for this service, we fetch current user UID from Auth
    return false; // Placeholder for logic below
  }

  Future<T> _callWithRotation<T>(Future<T> Function(GenerativeModel model) task, String userId) async {
    try {
      // 1. Fetch User Tier and Local API Key
      final userDoc = await _db.collection('users').doc(userId).get();
      final userData = userDoc.data() ?? {};
      final String tier = userData['tier'] ?? 'free';
      
      final prefs = await SharedPreferences.getInstance();
      final String? userProvidedKey = prefs.getString('gemini_api_key')?.trim();

      // --- PRO USER BYPASS (UNLIMITED AI) ---
      // If user is PRO and has provided their own key, use it immediately and skip all limits.
      if (tier == 'pro' && userProvidedKey != null && userProvidedKey.isNotEmpty) {
        try {
          final model = GenerativeModel(model: 'gemini-1.5-flash', apiKey: userProvidedKey);
          return await task(model);
        } catch (e) {
          // If their own key fails, we don't fall back to rotation (to save our credits)
          // unless it's a model error. If it's an API key error, tell them.
          if (e.toString().toLowerCase().contains('api_key_invalid')) {
            throw Exception('Your custom API key is invalid. Please check Settings.');
          }
          rethrow;
        }
      }

      // --- STANDARD TIER LOGIC ---
      final int dailyLimit = userData['aiDailyLimit'] ?? (tier == 'premium' ? 20 : 5);
      final String today = DateTime.now().toIso8601String().split('T')[0];
      final String lastUsageDate = userData['lastAiUsageDate'] ?? '';
      int currentUsage = userData['aiUsageCount'] ?? 0;

      if (lastUsageDate != today) currentUsage = 0;

      if (currentUsage >= dailyLimit) {
        throw Exception('Daily AI limit reached ($dailyLimit requests). Upgrade to PRO to use your own API key for unlimited access!');
      }

      // 2. Rotate through Global Keys (System Credits)
      final configDoc = await _db.collection('system_config').doc('ai_keys').get();
      final List<String> globalKeys = List<String>.from(configDoc.data()?['keys'] ?? []);

      if (globalKeys.isEmpty) {
        throw Exception('AI credits exhausted for today. Free users can enter their own key by upgrading to PRO.');
      }

      int startIndex = Random().nextInt(globalKeys.length);
      for (int i = 0; i < globalKeys.length; i++) {
        int currentIndex = (startIndex + i) % globalKeys.length;
        try {
          final model = GenerativeModel(model: 'gemini-1.5-flash', apiKey: globalKeys[currentIndex]);
          final result = await task(model);
          
          await _db.collection('users').doc(userId).update({
            'aiUsageCount': currentUsage + 1,
            'lastAiUsageDate': today,
          });
          
          return result;
        } catch (e) {
          if (e.toString().contains('429')) continue;
          rethrow;
        }
      }
      throw Exception('All internal AI channels busy. Try again later.');
    } catch (e) {
      rethrow;
    }
  }

  Future<String> getSmartAdvice(String userId, String context) async {
    try {
      return await _callWithRotation((model) async {
        final prompt = '''
        You are an Elite Smart Financial Advisor.
        Analyze the following context (Goals, Balance, Habits):
        $context
        
        Provide a strategic recommendation:
        1. Goal Prioritization: Can they afford their goals by the target date?
        2. Funding Strategy: Recommend using savings, emergency funds, or a loan based on their income habit.
        3. Smart Deals: If they have a high-value goal (e.g., MacBook, iPhone), suggest a simulated deal/price drop trend.
        
        Format as Markdown with professional emojis. Keep it elite and concise.
        ''';
        final response = await model.generateContent([Content.text(prompt)]);
        return response.text ?? 'Error generating strategic advice.';
      }, userId);
    } catch (e) {
      return "Strategic advice is reserved for Premium users.";
    }
  }

  Future<String> getFinancialAdvice(String userId, String query, String context) async {
    try {
      return await _callWithRotation((model) async {
        final prompt = 'You are a financial coach. Query: $query. Context: $context';
        final response = await model.generateContent([Content.text(prompt)]);
        return response.text ?? 'Error';
      }, userId);
    } catch (e) {
      return e.toString();
    }
  }

  Future<Map<String, dynamic>> parseTransaction(String userId, String text) async {
    try {
      return await _callWithRotation((model) async {
        final prompt = '''
        You are a financial transaction parser. Extract data from this input: "$text"
        The input might be in English, Hindi, or Hinglish (e.g., "100 rupaye chai pe kharch kiye", "Received 5000 salary").
        
        Rules:
        1. If an amount is found, return it as a number.
        2. Identify the type: "income" or "expense".
        3. Assign a logical category (e.g., Food, Transport, Salary, Bills, Shopping).
        4. Create a clean note/title in English.
        5. If no amount is found or input is unclear, return status: "error".
        
        Return ONLY valid JSON in this format:
        {
          "amount": number or null,
          "category": "string",
          "type": "income|expense",
          "note": "English description",
          "status": "success|error",
          "message": "reason if error"
        }
        ''';
        final response = await model.generateContent([Content.text(prompt)]);
        String jsonStr = response.text!.replaceAll('```json', '').replaceAll('```', '').trim();
        return jsonDecode(jsonStr);
      }, userId);
    } catch (_) {
      final local = _parseLocally(text);
      if (local['amount'] == 0) {
        return {'status': 'error', 'message': 'I couldn\'t find an amount. Please say something like "Spent 500 on dinner".'};
      }
      return {...local, 'status': 'success'};
    }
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
      return {'amount': amount, 'category': 'Salary', 'type': 'income', 'note': text};
    }
    return {'amount': amount, 'category': 'General', 'type': 'expense', 'note': text};
  }

  String _getMockAdvice(String query) {
    return '''
### Financial Health Check
- Track all expenses to identify spending patterns.
- Review subscriptions monthly.
- Set specific financial goals with deadlines.
''';
  }
}
