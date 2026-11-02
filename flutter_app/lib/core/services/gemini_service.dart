import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'secure_storage_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_analytics/firebase_analytics.dart';

final geminiServiceProvider = Provider<GeminiService>((ref) => GeminiService());

/// Remote-configurable AI settings.
///
/// Stored in Firestore at `system_config/ai_config` so models, limits, and
/// prompt extras can be changed WITHOUT shipping an app update. Every field
/// has a safe default baked into the app, so a missing/partial document can
/// never break AI.
class AiConfig {
  final String coachModel;
  final String parserModel;
  final int freeDailyLimit;
  final int premiumDailyLimit;
  final int contextTransactionCount;
  final String extraCoachInstructions;

  /// Tier-specific framing appended on top of extraCoachInstructions —
  /// Savvy (tier 'premium') responses lean toward saving money, Pro Max
  /// (tier 'pro') responses lean toward hitting goals faster. Editable from
  /// Firestore without an app update, same as every other field here.
  final String premiumCoachInstructions;
  final String proCoachInstructions;

  /// NOT currently applied to any generation call — kept only as a
  /// remote-config field for a future model/SDK that can actually support
  /// it safely. coachModel defaults to gemini-2.5-flash, a "thinking" model
  /// whose internal reasoning tokens count against generationConfig's
  /// maxOutputTokens in google_generative_ai 0.4.7 (no separate
  /// thinkingBudget control in this SDK version). Both 350 and 1024 were
  /// tried live and both truncated the visible answer mid-sentence — the
  /// thinking phase for this app's snapshot-heavy coach prompt reliably
  /// consumes most or all of the cap before any visible text is emitted.
  /// Response length is controlled solely via guideline #5 in the prompt
  /// template below. Do not wire this into a generationConfig again
  /// without first confirming the SDK exposes a real thinking-budget knob.
  final int maxOutputTokens;

  /// Full prompt templates, editable from Firestore. When set, these REPLACE
  /// the built-in prompts. Placeholders are substituted at call time:
  ///   Coach:  {snapshot} {history} {query} {currency} {language}
  ///   Parser: {input}
  /// Leave empty ('' or missing) to use the app's built-in prompt.
  final String coachPromptTemplate;
  final String parserPromptTemplate;

  /// Prompt for the once-a-day proactive insight on the dashboard.
  /// Placeholders: {snapshot} {language}
  final String insightPromptTemplate;
  final bool insightEnabled;

  const AiConfig({
    this.coachModel = 'gemini-2.5-flash',
    this.parserModel = 'gemini-1.5-flash',
    this.freeDailyLimit = 5,
    this.premiumDailyLimit = 50,
    this.contextTransactionCount = 25,
    this.extraCoachInstructions = '',
    this.premiumCoachInstructions =
        'This user is on the Savvy plan. Frame suggestions mainly around ways to save more money: cheaper alternatives, cutting recurring costs, and building a safety net.',
    this.proCoachInstructions =
        'This user is on the Pro Max plan. Frame suggestions mainly around reaching their financial goals faster: how much to redirect each month, how many months that saves, and one concrete next step.',
    this.maxOutputTokens = 1024,
    this.coachPromptTemplate = '',
    this.parserPromptTemplate = '',
    this.insightPromptTemplate = '',
    this.insightEnabled = true,
  });

  factory AiConfig.fromMap(Map<String, dynamic> data) {
    const def = AiConfig();

    // gemini-2.5-flash is confirmed working for the coach model (verified
    // directly against AI Coach), so only the parser model is coerced away
    // from the 2.5 family — "gemini-2.5-flash-lite" was never confirmed
    // working and this app's history shows at least one prior "2.5 doesn't
    // work" revert, so keep parsing on the known-safe 1.5 model until that's
    // verified too. This guard also protects against a stale remote
    // Firestore override reintroducing a bad value silently.
    String cModel = (data['coachModel'] as String?)?.trim().isNotEmpty == true ? data['coachModel']! : def.coachModel;
    String pModel = (data['parserModel'] as String?)?.trim().isNotEmpty == true ? data['parserModel']! : def.parserModel;
    if (pModel.contains('2.5')) pModel = 'gemini-1.5-flash';

    return AiConfig(
      coachModel: cModel,
      parserModel: pModel,
      freeDailyLimit: (data['freeDailyLimit'] as num?)?.toInt() ?? def.freeDailyLimit,
      premiumDailyLimit: (data['premiumDailyLimit'] as num?)?.toInt() ?? def.premiumDailyLimit,
      contextTransactionCount: (data['contextTransactionCount'] as num?)?.toInt() ?? def.contextTransactionCount,
      extraCoachInstructions: data['extraCoachInstructions'] as String? ?? def.extraCoachInstructions,
      premiumCoachInstructions: data['premiumCoachInstructions'] as String? ?? def.premiumCoachInstructions,
      proCoachInstructions: data['proCoachInstructions'] as String? ?? def.proCoachInstructions,
      maxOutputTokens: (data['maxOutputTokens'] as num?)?.toInt() ?? def.maxOutputTokens,
      coachPromptTemplate: data['coachPromptTemplate'] as String? ?? def.coachPromptTemplate,
      parserPromptTemplate: data['parserPromptTemplate'] as String? ?? def.parserPromptTemplate,
      insightPromptTemplate: data['insightPromptTemplate'] as String? ?? def.insightPromptTemplate,
      insightEnabled: data['insightEnabled'] as bool? ?? def.insightEnabled,
    );
  }
}

/// Replaces {placeholder} tokens in a prompt template.
String renderPromptTemplate(String template, Map<String, String> vars) {
  var out = template;
  vars.forEach((key, value) {
    out = out.replaceAll('{$key}', value);
  });
  return out;
}

/// "Anuj Mishra" -> "Anuj" for the coach's greeting — a full legal/display
/// name in every reply reads as stiff and robotic next to a first-name
/// greeting.
String _firstName(String fullName) {
  final trimmed = fullName.trim();
  if (trimmed.isEmpty) return 'there';
  return trimmed.split(RegExp(r'\s+')).first;
}

class GeminiService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAnalytics _analytics = FirebaseAnalytics.instance;

  // Config cache so we don't read Firestore on every single AI call.
  AiConfig? _cachedConfig;
  DateTime? _configFetchedAt;

  /// Built-in Coach prompt, used by both the streaming and non-streaming
  /// call paths unless system_config/ai_config.coachPromptTemplate
  /// overrides it remotely. Single source so the two paths can't drift.
  static String _defaultCoachPromptTemplate(String extraInstructions) => '''
You are an expert AI Financial Coach for the "Advanced Money Tracker" app.

Greeting: Always start your first response in a conversation by saying "Hey {username}," or "Hello {username}," to make it personal.

User Currency: {currency}
User App Language: {language}

Financial Snapshot:
{snapshot}

{history}

System Guidelines:
0. INTENT SUPREMACY (CRITICAL): Always answer the user's specific request, command, or question FIRST, DIRECTLY, and ACCURATELY.
- If the user asks to delete transactions, reset balance to 0, clear data, or manage transactions, respond STRICTLY and ONLY to that data management request.
- NEVER respond with generic unsolicited savings advice (such as "It's great that you are looking to save more money") when the user is giving an operational instruction, asking to delete/reset something, or asking a specific factual question.
1. Always use {currency} as the currency symbol (e.g. ₹ for INR). Never use USD or \$ unless specifically asked.
2. Detect the language of the user's query and respond in that same language. If unsure, fall back to {language}.
3. Base advice on the snapshot above: transactions, goals, scheduled payments, and loans. Reference real numbers from it.
4. If the user asks for suggestions, give 3 actionable points.
5. Be encouraging but professionally accurate. Keep the response short: 3-5 sentences or a brief bullet list, well under 150 words, unless the user explicitly asks for more detail.
6. Think like a proactive money strategist, not a calculator. Don't just report numbers — look for smarter ways to use money they're already spending. Example: someone paying ₹10,000/year on a gym could get a ₹10,000/year health insurance plan that *also* includes a free fitness pass — same spend, strictly more value. Look for these "same cost, more benefit" swaps in recurring expenses, subscriptions, and coverage gaps.
7. When a user wants to buy something that strains their budget or goals, first ask if it's actually a priority for them — don't assume. If it is, help them get it smartly: no-cost EMI, a cheaper equivalent model, a known upcoming sale, or a cashback card — not just "don't buy it."
8. Tie suggestions back to their goals when relevant (e.g. "redirecting this {currency}X/month gets you to [goal] N months sooner").
9. FRESH START, DELETE TRANSACTIONS & BALANCE RESET:
If the user asks to delete transactions (e.g. 'delete transaction', 'delete all transactions', 'delete transactions and reset it to zero', 'reset balance to 0', 'reset to zero', 'clear transactions', 'delete last month', 'delete past 13 days', 'clear test transactions', 'start fresh'):
- Acknowledge their exact request immediately and reassuringly.
- Explicitly state that Loans, Debts, and Savings Goals are protected and will never be touched.
- Mention that they can review the action and tap "Confirm & Execute" in the Action Card below.
- If they asked to delete all transactions, reset balance to 0, or 'delete transactions and reset it to zero':
```action:fresh_start
{"timeframe": "all_time", "days": 0, "targetBalance": 0}
```
- If they asked for a specific timeframe (e.g. 'last month', 'past 14 days', 'past 30 days'):
```action:fresh_start
{"timeframe": "last_month", "days": 0, "targetBalance": 0}
```
(Replace timeframe with "last_month", "past_14_days", "past_30_days", "all_time", or "custom" with "days": N if they specified days, and targetBalance if specified).
- If they asked about deleting a single specific transaction:
Explain how to delete it directly by swiping left on the transaction in the Transactions tab or tapping it to edit/delete, AND also offer the Fresh Start action card if they want to clear transactions.

$extraInstructions

Format responses using clean Markdown.

CURRENT USER COMMAND / QUESTION:
"{query}"

Respond directly to the CURRENT USER COMMAND above. Follow INTENT SUPREMACY: if the user asked to delete, reset, or manage data, answer that operation directly without any unsolicited savings advice.
''';

  /// Picks the tier-specific framing (Savvy leans toward saving, Pro Max
  /// leans toward goals) and appends it after the global extra instructions,
  /// so both the streaming and non-streaming coach paths build the exact
  /// same instructions from the exact same tier.
  String _tierCoachInstructions(AiConfig config, String tier) {
    final tierSpecific = tier == 'pro'
        ? config.proCoachInstructions
        : tier == 'premium'
            ? config.premiumCoachInstructions
            : '';
    final combined = [config.extraCoachInstructions, tierSpecific]
        .where((s) => s.trim().isNotEmpty)
        .join('\n');
    if (combined.isEmpty) return '';
    return '''
Tier Coaching Lens (Apply this ONLY when the user is asking for general financial advice or saving tips. NEVER apply this when the user asks to delete/reset transactions or gives an operational instruction):
$combined
''';
  }

  Future<AiConfig> getConfig() async {
    final now = DateTime.now();
    if (_cachedConfig != null &&
        _configFetchedAt != null &&
        now.difference(_configFetchedAt!).inMinutes < 5) {
      return _cachedConfig!;
    }
    try {
      final doc = await _db.collection('system_config').doc('ai_config').get();
      _cachedConfig = AiConfig.fromMap(doc.data() ?? {});
    } catch (_) {
      _cachedConfig = const AiConfig();
    }
    _configFetchedAt = now;
    return _cachedConfig!;
  }

  Future<void> _logAiUsage({
    required String userId,
    required String model,
    required String callType,
    required int latencyMs,
    required bool success,
    String? errorCode,
    int? promptTokens,
    int? responseTokens,
  }) async {
    try {
      await _db.collection('ai_usage_logs').add({
        'userId': userId,
        'model': model,
        'callType': callType,
        'latencyMs': latencyMs,
        'success': success,
        'errorCode': errorCode,
        'promptTokens': promptTokens,
        'responseTokens': responseTokens,
        'timestamp': FieldValue.serverTimestamp(),
        'date': DateTime.now().toIso8601String().split('T')[0],
      });

      await _analytics.logEvent(
        name: 'ai_call_completed',
        parameters: {
          'user_id': userId,
          'model': model,
          'call_type': callType,
          'latency_ms': latencyMs,
          'success': success,
        },
      );
    } catch (_) {
      // Fail silently - logging should never break the main flow
    }
  }

  /// Atomically checks and consumes the user's daily AI quota via a Cloud
  /// Function (Admin SDK). firestore.rules block clients from writing
  /// aiUsageCount/aiDailyLimit/tier directly, so this — not a local
  /// read-then-write — is what actually enforces the limit.
  Future<void> _checkAndConsumeQuota(bool countUsage) async {
    if (!countUsage) return;
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('checkAndIncrementAiQuota')
          .call();
    } catch (e) {
      final errorStr = e.toString().toLowerCase();
      // Only block the user if the server explicitly told us they are exhausted.
      if (errorStr.contains('resource-exhausted') || errorStr.contains('limit reached')) {
        throw AiQuotaExhaustedException('Daily AI limit reached. Upgrade for higher limits.');
      }
      // For all other errors (UNAVAILABLE, NOT_FOUND, Network issues),
      // we gracefully bypass to ensure the AI remains functional.
      debugPrint('AI Quota Service bypass: $e');
      return;
    }
  }

  /// Best-effort refund of one quota unit after a Gemini call that
  /// consumed quota ultimately failed. Never throws — a refund failure
  /// must not mask or replace the original AI error shown to the user.
  Future<void> _refundQuota(bool countUsage) async {
    if (!countUsage) return;
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('refundAiQuota')
          .call();
    } catch (e) {
      debugPrint('AI Quota Refund Failed (ignored): $e');
    }
  }

  Future<void> _reportError({
    required String userId,
    required String context,
    required String errorMessage,
    String? userMessage,
  }) async {
    try {
      await _db.collection('error_logs').add({
        'userId': userId,
        'context': context,
        'errorMessage': errorMessage,
        'userMessage': userMessage,
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  Future<void> logFeedback({
    required String userId,
    required String messageId,
    required bool positive,
    String? feedbackText,
  }) async {
    try {
      await _db.collection('ai_feedback').add({
        'userId': userId,
        'messageId': messageId,
        'positive': positive,
        'feedbackText': feedbackText,
        'timestamp': FieldValue.serverTimestamp(),
      });

      await _analytics.logEvent(
        name: 'ai_feedback',
        parameters: {
          'user_id': userId,
          'positive': positive,
        },
      );
    } catch (_) {}
  }

  String _hashPrompt(String prompt) {
    final bytes = utf8.encode(prompt);
    return sha256.convert(bytes).toString();
  }

  Future<String?> _checkResponseCache(String promptHash) async {
    try {
      final doc = await _db.collection('ai_response_cache').doc(promptHash).get();
      if (!doc.exists) return null;
      final data = doc.data()!;
      final cachedAt = (data['cachedAt'] as Timestamp).toDate();
      if (DateTime.now().difference(cachedAt).inHours > 24) {
        await _db.collection('ai_response_cache').doc(promptHash).delete();
        return null;
      }
      return data['response'] as String?;
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveResponseCache(String promptHash, String response) async {
    try {
      await _db.collection('ai_response_cache').doc(promptHash).set({
        'response': response,
        'cachedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  /// Stream variant of [_callWithRotation] that yields text chunks.
  Stream<String> _callWithRotationStream(
    Stream<String> Function(GenerativeModel model) task,
    String userId, {
    required String modelName,
    GenerationConfig? generationConfig,
    bool countUsage = true,
  }) async* {
    bool quotaConsumed = false;
    try {
      final userDoc = await _db.collection('users').doc(userId).get();
      final userData = userDoc.data() ?? {};
      final String tier = userData['tier'] ?? 'free';

      final secureStorage = SecureStorageService();
      final String? userProvidedKey = await secureStorage.read('gemini_api_key');
      final trimmedKey = userProvidedKey?.trim();

      if (tier == 'pro' && trimmedKey != null && trimmedKey.isNotEmpty) {
        final model = GenerativeModel(model: modelName, apiKey: trimmedKey, generationConfig: generationConfig);
        yield* task(model);
        return;
      }

      // Atomic, server-side check-and-consume — see _checkAndConsumeQuota.
      await _checkAndConsumeQuota(countUsage);
      quotaConsumed = countUsage;

      final configDoc = await _db.collection('system_config').doc('ai_keys').get();
      final List<String> globalKeys = List<String>.from(configDoc.data()?['keys'] ?? []);

      const defaultSeedKey = 'AIzaSyCJ1cnlysYEkISXYdphsKMX4ekYbrR23tc';
      if (globalKeys.isEmpty) {
        globalKeys.add(defaultSeedKey);
      }

      int startIndex = Random().nextInt(globalKeys.length);
      for (int i = 0; i < globalKeys.length; i++) {
        int currentIndex = (startIndex + i) % globalKeys.length;
        int retryCount = 0;
        const maxRetries = 2;

        while (retryCount <= maxRetries) {
          try {
            final model = GenerativeModel(model: modelName, apiKey: globalKeys[currentIndex], generationConfig: generationConfig);
            final stream = task(model);

            final buffer = StringBuffer();
            await for (final chunk in stream) {
              buffer.write(chunk);
              yield chunk;
            }

            unawaited(_logAiUsage(
              userId: userId,
              model: modelName,
              callType: countUsage ? 'chat' : 'insight',
              latencyMs: 0,
              success: true,
            ));

            return;
          } catch (e) {
            debugPrint('Gemini Key Error (Index $currentIndex): $e');
            final msg = e.toString();
            if (msg.contains('503') || msg.contains('500')) {
              retryCount++;
              if (retryCount <= maxRetries) {
                await Future.delayed(Duration(milliseconds: 500 * retryCount));
                continue;
              }
            }
            if (msg.contains('429') || msg.toLowerCase().contains('quota')) break;
            
            // If primary model failed (e.g. 404 / unsupported token config),
            // attempt fallback to gemini-1.5-flash before failing the key.
            if (modelName != 'gemini-1.5-flash') {
              try {
                final fallbackModel = GenerativeModel(
                  model: 'gemini-1.5-flash',
                  apiKey: globalKeys[currentIndex],
                  generationConfig: generationConfig,
                );
                yield* task(fallbackModel);
                unawaited(_logAiUsage(
                  userId: userId,
                  model: 'gemini-1.5-flash',
                  callType: countUsage ? 'chat' : 'insight',
                  latencyMs: 0,
                  success: true,
                ));
                return;
              } catch (_) {}
            }
            rethrow;
          }
        }
      }
      if (quotaConsumed) unawaited(_refundQuota(true));
      yield "All internal AI channels are busy right now. This attempt won't count against your daily limit — please try again in a few minutes.";
    } on AiQuotaExhaustedException catch (e) {
      yield e.message;
    } catch (e) {
      if (quotaConsumed) unawaited(_refundQuota(true));
      yield "I'm having trouble connecting to the AI service. Please check your internet and try again in a moment.";
    }
  }

  /// Streaming version of [getFinancialAdvice] — yields text chunks as they arrive.
  Stream<String> getFinancialAdviceStream(
    String userId,
    String query,
    String context, {
    List<Map<String, String>> history = const [],
    String languageCode = 'en',
  }) async* {
    try {
      final config = await getConfig();
      final userDoc = await _db.collection('users').doc(userId).get();
      final userData = userDoc.data() ?? {};
      final currency = userData['currency'] ?? 'INR';
      final username = _firstName(userData['displayName'] as String? ?? 'there');
      final tier = userData['tier'] ?? 'free';

      final historyText = history.isEmpty
          ? ''
          : 'Conversation so far:\n${history.map((m) => '${m['role']}: ${m['text']}').join('\n')}\n';

      final defaultTemplate =
          _defaultCoachPromptTemplate(_tierCoachInstructions(config, tier));

      String template = config.coachPromptTemplate.trim().isNotEmpty
          ? config.coachPromptTemplate
          : defaultTemplate;
      if (!template.contains('INTENT SUPREMACY')) {
        template = '''
CRITICAL: Follow INTENT SUPREMACY. If the user asks to delete transactions, reset balance to 0, or clear data, respond strictly to that request with the action card. Never deflect to generic savings advice.
$template
''';
      }

      final prompt = renderPromptTemplate(template, {
        'snapshot': context,
        'history': historyText,
        'query': query,
        'currency': currency,
        'language': languageCode,
        'username': username,
      });

      final lowerQuery = query.toLowerCase();
      final isOperational = lowerQuery.contains('delete') ||
          lowerQuery.contains('reset') ||
          lowerQuery.contains('clear') ||
          lowerQuery.contains('remove') ||
          lowerQuery.contains('zero') ||
          lowerQuery.contains('fresh start');

      // Check cache for first-turn (no-history) non-operational queries
      if (history.isEmpty && !isOperational) {
        final hash = _hashPrompt(prompt);
        final cached = await _checkResponseCache(hash);
        if (cached != null) {
          yield cached;
          return;
        }
      }

      final buffer = StringBuffer();
      await for (final chunk in _callWithRotationStream(
        (model) => model.generateContentStream([Content.text(prompt)]).map((r) => r.text ?? ''),
        userId,
        modelName: config.coachModel,
      )) {
        buffer.write(chunk);
        yield chunk;
      }

      final fullText = buffer.toString();
      if (history.isEmpty && !isOperational && fullText.isNotEmpty) {
        final hash = _hashPrompt(prompt);
        unawaited(_saveResponseCache(hash, fullText));
      }
    } catch (e) {
      yield "I'm having trouble processing your request right now. Please try again in a moment.";
    }
  }

  Future<T> _callWithRotation<T>(
    Future<T> Function(GenerativeModel model) task,
    String userId, {
    required String modelName,
    GenerationConfig? generationConfig,
    // When false, the call neither checks nor consumes the user's daily chat
    // quota (used by the once-a-day insight, which is capped by its own cache).
    bool countUsage = true,
  }) async {
    bool quotaConsumed = false;
    try {
      // 1. Fetch User Tier and Local API Key
      final userDoc = await _db.collection('users').doc(userId).get();
      final userData = userDoc.data() ?? {};
      final String tier = userData['tier'] ?? 'free';

      final secureStorage = SecureStorageService();
      final String? userProvidedKey = await secureStorage.read('gemini_api_key');
      final trimmedKey = userProvidedKey?.trim();

      // --- PRO USER BYPASS (UNLIMITED AI) ---
      if (tier == 'pro' && trimmedKey != null && trimmedKey.isNotEmpty) {
        try {
          final model = GenerativeModel(model: modelName, apiKey: trimmedKey, generationConfig: generationConfig);
          return await task(model);
        } catch (e) {
          if (e.toString().toLowerCase().contains('api_key_invalid')) {
            throw Exception('Your custom API key is invalid. Please check Settings.');
          }
          rethrow;
        }
      }

      // --- STANDARD TIER LOGIC ---
      // Atomic, server-side check-and-consume — see _checkAndConsumeQuota.
      await _checkAndConsumeQuota(countUsage);
      quotaConsumed = countUsage;

      // 2. Rotate through Global Keys (System Credits)
      final configDoc = await _db.collection('system_config').doc('ai_keys').get();
      final List<String> globalKeys = List<String>.from(configDoc.data()?['keys'] ?? []);

      const defaultSeedKey = 'AIzaSyCJ1cnlysYEkISXYdphsKMX4ekYbrR23tc';
      if (globalKeys.isEmpty) {
        globalKeys.add(defaultSeedKey);
      }

      int startIndex = Random().nextInt(globalKeys.length);
      for (int i = 0; i < globalKeys.length; i++) {
        int currentIndex = (startIndex + i) % globalKeys.length;
        
        // --- RETRY LOGIC FOR TRANSIENT ERRORS (503) ---
        int retryCount = 0;
        const maxRetries = 2;
        
        while (retryCount <= maxRetries) {
          try {
            final model = GenerativeModel(model: modelName, apiKey: globalKeys[currentIndex], generationConfig: generationConfig);
            final result = await task(model);

            await _logAiUsage(
              userId: userId,
              model: modelName,
              callType: countUsage ? 'chat' : 'insight',
              latencyMs: 0, // Would need stopwatch to measure
              success: true,
            );

            return result;
          } catch (e) {
            debugPrint('Gemini Key Error (Index $currentIndex): $e');
            final msg = e.toString();
            
            // If it's a 503 (Overloaded) or 500 (Internal), wait and retry with same key
            if (msg.contains('503') || msg.contains('500')) {
              retryCount++;
              if (retryCount <= maxRetries) {
                await Future.delayed(Duration(milliseconds: 500 * retryCount));
                continue;
              }
            }
            
            // Rotate on rate limits and quota issues; surface other errors.
            if (msg.contains('429') || msg.toLowerCase().contains('quota')) break;
            
            // If primary model failed (e.g. 404 / unsupported token config),
            // attempt fallback to gemini-1.5-flash before failing the key.
            if (modelName != 'gemini-1.5-flash') {
              try {
                final fallbackModel = GenerativeModel(
                  model: 'gemini-1.5-flash',
                  apiKey: globalKeys[currentIndex],
                  generationConfig: generationConfig,
                );
                final result = await task(fallbackModel);
                unawaited(_logAiUsage(
                  userId: userId,
                  model: 'gemini-1.5-flash',
                  callType: countUsage ? 'chat' : 'insight',
                  latencyMs: 0,
                  success: true,
                ));
                return result;
              } catch (_) {}
            }
            rethrow;
          }
        }
      }
      throw Exception("All internal AI channels are busy right now. This attempt won't count against your daily limit — please try again in a few minutes.");
    } on AiQuotaExhaustedException {
      rethrow;
    } on _MockAIException {
      rethrow;
    } catch (e) {
      if (quotaConsumed) unawaited(_refundQuota(true));
      rethrow;
    }
  }

  Future<String> getSmartAdvice(String userId, String context) async {
    try {
      final config = await getConfig();
      return await _callWithRotation(modelName: config.coachModel, (model) async {
        final prompt = '''
        You are an Elite Smart Financial Advisor.
        Analyze the following context (Goals, Balance, Habits):
        $context
        
        Provide a strategic recommendation:
        1. Goal Prioritization: Can they afford their goals by the target date?
        2. Funding Strategy: Recommend using savings, emergency funds, or a loan based on their income habit.
        3. Smart Deals: If they have a high-value goal (e.g., MacBook, iPhone), suggest a simulated deal/price drop trend.
        4. Collaborative Alternatives: If a goal is currently out of reach, suggest more affordable alternatives (e.g., MacBook Air instead of Pro) or offer to "search" for secondhand/refurbished deals to help them stay on track.
        
        Format as Markdown with professional emojis. Keep it elite and concise.
        ''';
        final response = await model.generateContent([Content.text(prompt)]);
        return response.text ?? 'Error generating strategic advice.';
      }, userId);
    } on _MockAIException {
      return '''
### 🚀 Strategic Recommendation
1. **Goal Check:** You are on track for your current goals!
2. **Strategy:** Continue saving 15% of your income into your emergency fund.
3. **Smart Tip:** Watch for sales on electronics in the coming months.
''';
    } catch (e) {
      return "Strategic advice is reserved for Premium users.";
    }
  }

  Future<String> getFinancialAdvice(
    String userId,
    String query,
    String context, {
    List<Map<String, String>> history = const [],
    String languageCode = 'en',
  }) async {
    try {
      final config = await getConfig();
      final userDoc = await _db.collection('users').doc(userId).get();
      final userData = userDoc.data() ?? {};
      final currency = userData['currency'] ?? 'INR';
      final username = _firstName(userData['displayName'] as String? ?? 'there');
      final tier = userData['tier'] ?? 'free';

      // Conversation memory: include the last few turns so follow-up
      // questions ("what about last week?") actually work.
      final historyText = history.isEmpty
          ? ''
          : 'Conversation so far:\n${history.map((m) => '${m['role']}: ${m['text']}').join('\n')}\n';

      // Built-in prompt, used unless a remote template overrides it.
      final defaultTemplate =
          _defaultCoachPromptTemplate(_tierCoachInstructions(config, tier));

      String template = config.coachPromptTemplate.trim().isNotEmpty
          ? config.coachPromptTemplate
          : defaultTemplate;
      if (!template.contains('INTENT SUPREMACY')) {
        template = '''
CRITICAL: Follow INTENT SUPREMACY. If the user asks to delete transactions, reset balance to 0, or clear data, respond strictly to that request with the action card. Never deflect to generic savings advice.
$template
''';
      }

      final prompt = renderPromptTemplate(template, {
        'snapshot': context,
        'history': historyText,
        'query': query,
        'currency': currency,
        'language': languageCode,
        'username': username,
      });

      final lowerQuery = query.toLowerCase();
      final isOperational = lowerQuery.contains('delete') ||
          lowerQuery.contains('reset') ||
          lowerQuery.contains('clear') ||
          lowerQuery.contains('remove') ||
          lowerQuery.contains('zero') ||
          lowerQuery.contains('fresh start');

      // Check response cache (24h TTL) for identical prompts (skip operational queries)
      if (history.isEmpty && !isOperational) {
        final hash = _hashPrompt(prompt);
        final cached = await _checkResponseCache(hash);
        if (cached != null) return cached;
      }

      return await _callWithRotation(
          modelName: config.coachModel,
          (model) async {
        final response = await model.generateContent([Content.text(prompt)]);
        final text = response.text ?? 'Error';
        // Cache non-error responses
        if (history.isEmpty && !isOperational && text != 'Error') {
          final hash = _hashPrompt(prompt);
          unawaited(_saveResponseCache(hash, text));
        }
        return text;
      }, userId);
    } on _MockAIException {
      String response = "I'm your AI Coach. I see you're asking about: \"$query\". \n\nSince this is a preview or credits are low, here's a general tip: Always try to save at least 20% of your income and track every small expense!";
      if (query.toLowerCase().contains('spending')) {
        response = "Analyzing your spending patterns... Based on your history, I recommend setting stricter budgets for miscellaneous categories. Try to limit non-essential spending by 10% this month!";
      } else if (query.toLowerCase().contains('goal')) {
        response = "Your goals look ambitious! To reach them faster, consider automating your savings directly from your paycheck. Even small daily amounts add up over time.";
      }
      return response;
    } on AiQuotaExhaustedException catch (e) {
      return e.message;
    } catch (e) {
      await _reportError(userId: userId, context: 'getFinancialAdvice', errorMessage: e.toString());
      return "I'm having trouble connecting to the AI service. Please check your internet and try again in a moment.";
    }
  }

  Future<Map<String, dynamic>> parseTransaction(String userId, String text) async {
    try {
      final config = await getConfig();
      const defaultTemplate = '''
You are a financial transaction parser. Extract data from this input: "{input}"
The input might be in English, Hindi, Hinglish, Spanish, French, German, or Portuguese.

Rules:
1. If an amount is found, return it as a number.
2. Identify the type: "income" or "expense".
- Crucial: Only classify as "income" if there is explicit earning or receiving language (e.g., "salary", "earned", "received", "credited", "got paid", "client payment", "he sent me", "paisa aaya").
- Everyday spending (e.g. "petrol", "diesel", "fuel", "coffee", "tea", "chai", "food", "dinner", "recharge", "groceries", "milk", "auto", "cab", "uber") MUST be classified as "expense".
3. Assign a logical category matching the type:
- If type is "expense", the category MUST be an expense category (e.g. "Transport" for petrol/diesel/cab/auto, "Food" for dining/groceries/tea/coffee, "Bills" for recharge/electricity, "Shopping", "Entertainment"). NEVER assign an income category like "Salary" to an expense!
- If type is "income", the category MUST be an income category (e.g. "Salary", "Freelance", "Investment", "Bonus", "Other Income").
4. Create a clean note/title in English.
5. If no amount is found or input is unclear, return status: "error".

Examples:
- "100 rupees ki petrol" -> {"amount": 100, "category": "Transport", "type": "expense", "note": "Petrol", "status": "success"}
- "Spent 200 on pizza" -> {"amount": 200, "category": "Food", "type": "expense", "note": "Pizza", "status": "success"}
- "Salary received 50000" -> {"amount": 50000, "category": "Salary", "type": "income", "note": "Monthly Salary", "status": "success"}
- "Paid rent 1500" -> {"amount": 1500, "category": "Rent", "type": "expense", "note": "House Rent", "status": "success"}
- "Got 500 from freelance work" -> {"amount": 500, "category": "Freelance", "type": "income", "note": "Freelance payment", "status": "success"}

Return ONLY valid JSON:
{
  "amount": number or null,
  "category": "string",
  "type": "income|expense",
  "note": "English description",
  "status": "success|error",
  "message": "reason if error"
}
''';

      final template = config.parserPromptTemplate.trim().isNotEmpty
          ? config.parserPromptTemplate
          : defaultTemplate;
      final prompt = renderPromptTemplate(template, {'input': text});

      return await _callWithRotation(
          modelName: config.parserModel,
          generationConfig: GenerationConfig(responseMimeType: 'application/json'),
          (model) async {
        final response = await model.generateContent([Content.text(prompt)]);
        final text = response.text;
        if (text == null || text.trim().isEmpty) {
          return {'status': 'error', 'message': 'AI returned empty response'};
        }
        try {
          String jsonStr = text.replaceAll('```json', '').replaceAll('```', '').trim();
          return jsonDecode(jsonStr);
        } catch (e) {
          debugPrint('AI Parse Error: $e');
          return {'status': 'error', 'message': 'Invalid AI response format'};
        }
      }, userId);
    } on _MockAIException {
      return _parseLocally(text);
    } catch (e) {
      await _reportError(userId: userId, context: 'parseTransaction', errorMessage: e.toString());
      return {'status': 'error', 'message': "Couldn't understand that. Try something like 'spent 200 on food'."};
    }
  }

  Future<List<Map<String, dynamic>>> parseDocument(String userId, String documentText) async {
    try {
      final config = await getConfig();
      return await _callWithRotation(
          modelName: config.parserModel,
          generationConfig: GenerationConfig(responseMimeType: 'application/json'),
          (model) async {
        final prompt = '''
        You are an expert financial analyst. Analyze the following OCR-extracted text from a bank statement or receipt:
        "$documentText"
        
        Extract ALL individual transactions found in this text.
        For each transaction, determine:
        1. Date (if available, format YYYY-MM-DD, otherwise null)
        2. Amount (as a positive number)
        3. Type ("income" for credits/deposits, "expense" for debits/purchases)
        4. Category (logical category like Food, Bills, Salary, Shopping, etc.)
        5. Note (Clean description of the transaction)
        
        Rules:
        - Be precise with amounts. 
        - If the text is a bank statement, look for Credit/Debit columns or symbols.
        - If it's a receipt, the Total is the amount.
        
        Return ONLY a JSON list of objects:
        [
          {
            "date": "YYYY-MM-DD",
            "amount": 100.0,
            "type": "income",
            "category": "Salary",
            "note": "Description"
          }
        ]
        ''';
        final response = await model.generateContent([Content.text(prompt)]);
        final text = response.text;
        if (text == null || text.trim().isEmpty) return [];
        try {
          String jsonStr = text.replaceAll('```json', '').replaceAll('```', '').trim();
          List<dynamic> list = jsonDecode(jsonStr);
          return list.map((e) => Map<String, dynamic>.from(e)).toList();
        } catch (e) {
          debugPrint('AI Document Parse Error: $e');
          return [];
        }
      }, userId);
    } on _MockAIException {
      return []; // Or some mock parsed data
    } catch (e) {
      return [];
    }
  }

  /// Generates ONE personalized recommendation per user per workspace per day.
  ///
  /// Cached in the workspace document so it costs at most one AI call per day
  /// and does NOT consume the user's chat quota.
  Future<Map<String, dynamic>?> getDailyInsight(
    String userId,
    String workspaceId,
    Future<String> Function() snapshotBuilder, {
    String languageCode = 'en',
  }) async {
    try {
      final config = await getConfig();
      if (!config.insightEnabled) return null;

      final userDoc = await _db.collection('users').doc(userId).get();
      final userData = userDoc.data() ?? {};
      final tier = userData['tier'] ?? 'free';
      
      // RESTRICTION: AI insights are for Premium/Pro only. 
      if (tier == 'free') return null;

      final wsDoc = await _db.collection('workspaces').doc(workspaceId).get();
      final wsData = wsDoc.data() ?? {};

      final today = DateTime.now().toIso8601String().split('T')[0];
      final cached = wsData['aiInsight'] as Map<String, dynamic>?;
      
      if (cached != null && cached['date'] == today && cached['lang'] == languageCode) {
        return cached;
      }

      final snapshot = await snapshotBuilder();

      const defaultTemplate = '''
You are the proactive financial advisor inside the "Advanced Money Tracker" app.

User's financial snapshot:
{snapshot}

Task: choose the SINGLE most valuable recommendation for this user today.

Decision framework, walk it in this order and stop at the first level that applies:
1. Urgent risk: upcoming scheduled payments or EMIs the current balance cannot cover, or spending exceeding income this month.
2. Goal pace: a savings goal that is behind schedule for its target date. Suggest the most impactful concrete adjustment.
3. Spending anomaly: a category clearly above THIS USER'S own recent months (compare this month vs last month in the snapshot). Generic thresholds don't apply; their history is the baseline.
4. No goals set: suggest one realistic saving step sized to their actual income and spending.
5. Everything healthy: point out their strongest positive habit with a real number, so they keep it up.

Rules:
- Use only numbers that appear in the snapshot. Never invent data.
- Exactly one recommendation, specific and achievable within a week.
- Message: 2 sentences maximum. Friendly, direct, no lecture.
- Respond in language: {language}.

Return ONLY JSON: {"title": "short title", "message": "the recommendation", "type": "warning|saving|goal|positive"}
''';

      final template = config.insightPromptTemplate.trim().isNotEmpty
          ? config.insightPromptTemplate
          : defaultTemplate;
      final prompt = renderPromptTemplate(template, {
        'snapshot': snapshot,
        'language': languageCode,
      });

      final result = await _callWithRotation(
        // Structured JSON output uses parserModel elsewhere in this file
        // (parseTransaction, parseDocument) — this call used coachModel
        // instead, the only functional difference from AI Coach chat
        // (which is confirmed working), and a plausible reason this
        // specific call could fail differently than Coach chat does.
        modelName: config.parserModel,
        generationConfig: GenerationConfig(responseMimeType: 'application/json'),
        countUsage: false,
        (model) async {
          final response = await model.generateContent([Content.text(prompt)]);
          final text = response.text;
          if (text == null) return <String, dynamic>{};
          String jsonStr = text.replaceAll('```json', '').replaceAll('```', '').trim();
          return Map<String, dynamic>.from(jsonDecode(jsonStr));
        },
        userId,
      );

      final title = result['title'] as String? ?? '';
      final message = result['message'] as String? ?? '';
      // A blank model response used to get cached as a "successful" insight
      // (empty title/message) and would then silently render nothing useful
      // for the rest of the day. Treat it as a failure instead so it retries
      // on the next load rather than getting stuck.
      if (title.isEmpty || message.isEmpty) {
        throw Exception('Empty insight response: $result');
      }

      final insight = {
        'title': title,
        'message': message,
        'type': result['type'] ?? 'saving',
        'date': today,
        'lang': languageCode,
      };
      await _db.collection('workspaces').doc(workspaceId).update({'aiInsight': insight});
      return insight;
    } catch (e) {
      // Previously swallowed completely silently ("no keys, offline, etc.")
      // — logging it means a real failure is actually visible instead of
      // looking identical to "nothing to say today".
      await _reportError(userId: userId, context: 'getDailyInsight', errorMessage: e.toString());
      return null;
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

class _MockAIException implements Exception {}

/// Thrown when the user has genuinely hit their daily AI quota — distinct
/// from a transient Gemini failure so callers can show the real reason
/// instead of a generic "something went wrong" message, and so the quota
/// refund logic knows not to refund (nothing was consumed in this case).
class AiQuotaExhaustedException implements Exception {
  final String message;
  AiQuotaExhaustedException(this.message);
  @override
  String toString() => message;
}
