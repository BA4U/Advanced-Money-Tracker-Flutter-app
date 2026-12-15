import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'secure_storage_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

final geminiServiceProvider = Provider<GeminiService>((ref) => GeminiService());

/// What a given AI call is for. Sent to the `aiGenerate` Cloud Function so the
/// server can apply the right quota (chat/parse count against the daily limit,
/// insight has its own small allowance) without trusting a client-supplied
/// "don't charge me" flag.
enum AiPurpose { chat, parse, insight, advice }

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
    this.parserModel = 'gemini-2.5-flash-lite',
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
    // directly against AI Coach).
    //
    // The parser/insight model used to be gemini-1.5-flash, deliberately
    // pinned away from the 2.5 family because 2.5 was unverified at the time.
    // That pin is now dead: Google retired gemini-1.5-flash and the API
    // returns 404 for it, so every JSON/parse/insight call was failing and
    // silently falling back to the offline regex parser. gemini-2.5-flash-lite
    // is verified working for structured JSON output (responseMimeType
    // application/json) via a direct API call, and it is the cheap/fast
    // sibling of the coach model. If a stale remote Firestore override still
    // names the retired model, coerce it forward rather than back.
    String cModel = (data['coachModel'] as String?)?.trim().isNotEmpty == true ? data['coachModel']! : def.coachModel;
    String pModel = (data['parserModel'] as String?)?.trim().isNotEmpty == true ? data['parserModel']! : def.parserModel;
    if (pModel.contains('1.5') || pModel.trim().isEmpty) pModel = def.parserModel;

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

User's financial snapshot:
{snapshot}

{history}
User Query: "{query}"
User Currency: {currency}
User App Language: {language}

Guidelines:
1. Always use {currency} as the currency symbol (e.g. ₹ for INR). Never use USD or \$ unless specifically asked.
2. Detect the language of the user's query and respond in that same language. If unsure, fall back to {language}.
3. Base advice on the snapshot above: transactions, goals, scheduled payments, and loans. Reference real numbers from it.
4. If the user asks for suggestions, give 3 actionable points.
5. Be encouraging but professionally accurate. Keep the response short: 3-5 sentences or a brief bullet list, well under 150 words, unless the user explicitly asks for more detail.
6. Think like a proactive money strategist, not a calculator. Don't just report numbers — look for smarter ways to use money they're already spending. Example: someone paying ₹10,000/year on a gym could get a ₹10,000/year health insurance plan that *also* includes a free fitness pass — same spend, strictly more value. Look for these "same cost, more benefit" swaps in recurring expenses, subscriptions, and coverage gaps.
7. When a user wants to buy something that strains their budget or goals, first ask if it's actually a priority for them — don't assume. If it is, help them get it smartly: no-cost EMI, a cheaper equivalent model, a known upcoming sale, or a cashback card — not just "don't buy it."
8. Tie suggestions back to their goals when relevant (e.g. "redirecting this {currency}X/month gets you to [goal] N months sooner").
$extraInstructions

Format responses using clean Markdown.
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
    return [config.extraCoachInstructions, tierSpecific]
        .where((s) => s.trim().isNotEmpty)
        .join('\n');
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

  /// Cloud Functions region used by every AI call (matches functions/index.js).
  FirebaseFunctions get _functions =>
      FirebaseFunctions.instanceFor(region: 'us-central1');

  /// Streaming endpoint of the AI proxy. Built from the app's own Firebase
  /// project, so there is nothing to configure per environment.
  String get _streamEndpoint {
    final projectId = Firebase.app().options.projectId;
    return 'https://us-central1-$projectId.cloudfunctions.net/aiGenerateStream';
  }

  /// The signed-in user's OWN Gemini key, but only when they are a Pro
  /// subscriber who supplied one. That key lives in the device keychain
  /// (SecureStorageService) — never in Firestore — so calling Gemini directly
  /// with it on this device exposes nothing beyond the user's own device.
  ///
  /// Everyone else (free, Savvy, Pro without a key) goes through the Cloud
  /// Functions proxy, which is the ONLY place a system key exists.
  Future<String?> _ownKeyIfPro(String userId) async {
    try {
      final userDoc = await _db.collection('users').doc(userId).get();
      final tier = userDoc.data()?['tier'] ?? 'free';
      if (tier != 'pro') return null;
      final key = (await SecureStorageService().read('gemini_api_key'))?.trim();
      return (key == null || key.isEmpty) ? null : key;
    } catch (_) {
      return null;
    }
  }

  /// Runs one generation and returns the raw text.
  ///
  /// The old version of this method fetched the system API key out of
  /// `system_config/ai_keys` and called Gemini from the device. That document
  /// was readable by any signed-in user, which handed the paid key to every
  /// account. The key now never leaves the server: this calls the `aiGenerate`
  /// Cloud Function, which owns the key, enforces the quota, and refunds it if
  /// the call fails.
  Future<String> _generate(
    String userId, {
    required String modelName,
    required String prompt,
    bool json = false,
    AiPurpose purpose = AiPurpose.chat,
  }) async {
    final ownKey = await _ownKeyIfPro(userId);

    if (ownKey != null) {
      try {
        final model = GenerativeModel(
          model: modelName,
          apiKey: ownKey,
          generationConfig:
              json ? GenerationConfig(responseMimeType: 'application/json') : null,
        );
        final response = await model.generateContent([Content.text(prompt)]);
        final text = response.text ?? '';
        unawaited(_logAiUsage(
          userId: userId,
          model: modelName,
          callType: purpose.name,
          latencyMs: 0,
          success: true,
        ));
        return text;
      } catch (e) {
        if (e.toString().toLowerCase().contains('api_key_invalid')) {
          throw Exception('Your custom API key is invalid. Please check Settings.');
        }
        rethrow;
      }
    }

    try {
      final result = await _functions.httpsCallable('aiGenerate').call({
        'prompt': prompt,
        'model': modelName,
        'json': json,
        'purpose': purpose.name,
      });

      final data = result.data;
      final text = (data is Map && data['text'] is String) ? data['text'] as String : '';

      unawaited(_logAiUsage(
        userId: userId,
        model: modelName,
        callType: purpose.name,
        latencyMs: 0,
        success: true,
      ));
      return text;
    } on FirebaseFunctionsException catch (e) {
      // Real quota exhaustion — distinct from a transient failure, so callers
      // can tell the user the actual reason.
      if (e.code == 'resource-exhausted') {
        throw AiQuotaExhaustedException(
            e.message ?? 'Daily AI limit reached. Upgrade for higher limits.');
      }
      // No key configured on the server: fall back to the offline copy/parse
      // paths the app already had, instead of showing a raw failure.
      if (e.code == 'failed-precondition' && (e.message ?? '').contains('NO_AI_KEY')) {
        throw _MockAIException();
      }
      await _reportError(
        userId: userId,
        context: 'aiGenerate(${purpose.name})',
        errorMessage: '${e.code}: ${e.message}',
      );
      rethrow;
    }
  }

  /// Streaming generation, used by AI Coach chat.
  ///
  /// Callables can't stream, so this talks to the `aiGenerateStream` HTTPS
  /// function over SSE. If that path fails for any reason — cold start, web
  /// CORS, an upstream error — it falls back to the non-streaming `aiGenerate`
  /// call and yields the whole answer at once. Chat therefore always answers,
  /// even where token-by-token delivery isn't available.
  Stream<String> _generateStream(
    String userId, {
    required String modelName,
    required String prompt,
    bool json = false,
    AiPurpose purpose = AiPurpose.chat,
  }) async* {
    final ownKey = await _ownKeyIfPro(userId);

    if (ownKey != null) {
      final model = GenerativeModel(
        model: modelName,
        apiKey: ownKey,
        generationConfig:
            json ? GenerationConfig(responseMimeType: 'application/json') : null,
      );
      yield* model
          .generateContentStream([Content.text(prompt)])
          .map((response) => response.text ?? '');
      return;
    }

    var emitted = false;
    try {
      await for (final chunk in _sseStream(prompt: prompt, modelName: modelName)) {
        if (chunk.isEmpty) continue;
        emitted = true;
        yield chunk;
      }
      if (emitted) {
        unawaited(_logAiUsage(
          userId: userId,
          model: modelName,
          callType: purpose.name,
          latencyMs: 0,
          success: true,
        ));
        return;
      }
    } catch (e) {
      // Partial answer already on screen: stop here rather than restarting
      // with a duplicate full response.
      if (emitted) {
        debugPrint('AI stream ended early: $e');
        return;
      }
      debugPrint('AI stream unavailable, falling back to unary call: $e');
    }

    final text = await _generate(
      userId,
      modelName: modelName,
      prompt: prompt,
      json: json,
      purpose: purpose,
    );
    if (text.isNotEmpty) yield text;
  }

  /// Reads the SSE stream from `aiGenerateStream`, yielding text deltas.
  Stream<String> _sseStream({
    required String prompt,
    required String modelName,
  }) async* {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw _AiStreamException('Not signed in');

    final idToken = await user.getIdToken();
    final client = http.Client();
    try {
      final request = http.Request('POST', Uri.parse(_streamEndpoint))
        ..headers['Authorization'] = 'Bearer $idToken'
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({'prompt': prompt, 'model': modelName});

      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw _AiStreamException('aiGenerateStream returned ${response.statusCode}');
      }

      final lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty || payload == '[DONE]') continue;
        final text = _textFromSsePayload(payload);
        if (text.isNotEmpty) yield text;
      }
    } finally {
      client.close();
    }
  }

  /// Pulls `candidates[0].content.parts[*].text` out of one SSE JSON payload.
  /// Malformed frames are skipped rather than thrown — one bad frame must not
  /// kill the whole answer.
  String _textFromSsePayload(String payload) {
    try {
      final map = jsonDecode(payload) as Map<String, dynamic>;
      final candidates = map['candidates'] as List<dynamic>?;
      if (candidates == null || candidates.isEmpty) return '';
      final content = (candidates.first as Map<String, dynamic>)['content'];
      if (content is! Map) return '';
      final parts = content['parts'] as List<dynamic>?;
      if (parts == null) return '';
      final buffer = StringBuffer();
      for (final part in parts) {
        if (part is Map && part['text'] is String) buffer.write(part['text'] as String);
      }
      return buffer.toString();
    } catch (_) {
      return '';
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

      final template = config.coachPromptTemplate.trim().isNotEmpty
          ? config.coachPromptTemplate
          : defaultTemplate;

      final prompt = renderPromptTemplate(template, {
        'snapshot': context,
        'history': historyText,
        'query': query,
        'currency': currency,
        'language': languageCode,
        'username': username,
      });

      // Check cache for first-turn (no-history) queries
      if (history.isEmpty) {
        final hash = _hashPrompt(prompt);
        final cached = await _checkResponseCache(hash);
        if (cached != null) {
          yield cached;
          return;
        }
      }

      final buffer = StringBuffer();
      await for (final chunk in _generateStream(
        userId,
        modelName: config.coachModel,
        prompt: prompt,
      )) {
        buffer.write(chunk);
        yield chunk;
      }

      final fullText = buffer.toString();
      if (history.isEmpty && fullText.isNotEmpty) {
        final hash = _hashPrompt(prompt);
        unawaited(_saveResponseCache(hash, fullText));
      }
    } on AiQuotaExhaustedException catch (e) {
      // The server refused because the daily limit is genuinely used up.
      // Say so instead of pretending the network failed.
      yield e.message;
    } on _MockAIException {
      yield "I'm your AI Coach. Since this is a preview, here's a general tip: Try to save at least 20% of your income and track every small expense!";
    } catch (e) {
      yield "I'm having trouble processing your request right now. Please try again in a moment.";
    }
  }

  Future<String> getSmartAdvice(String userId, String context) async {
    try {
      final config = await getConfig();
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
      final text = await _generate(
        userId,
        modelName: config.coachModel,
        prompt: prompt,
        purpose: AiPurpose.advice,
      );
      return text.isEmpty ? 'Error generating strategic advice.' : text;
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

      final template = config.coachPromptTemplate.trim().isNotEmpty
          ? config.coachPromptTemplate
          : defaultTemplate;

      final prompt = renderPromptTemplate(template, {
        'snapshot': context,
        'history': historyText,
        'query': query,
        'currency': currency,
        'language': languageCode,
        'username': username,
      });

      // Check response cache (24h TTL) for identical prompts
      if (history.isEmpty) {
        final hash = _hashPrompt(prompt);
        final cached = await _checkResponseCache(hash);
        if (cached != null) return cached;
      }

      final text = await _generate(
        userId,
        modelName: config.coachModel,
        prompt: prompt,
      );

      // Cache non-error responses
      if (history.isEmpty && text.isNotEmpty && text != 'Error') {
        unawaited(_saveResponseCache(_hashPrompt(prompt), text));
      }
      return text.isEmpty ? 'Error' : text;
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
3. Assign a logical category.
4. Create a clean note/title in English.
5. If no amount is found or input is unclear, return status: "error".

Examples:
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

      final raw = await _generate(
        userId,
        modelName: config.parserModel,
        prompt: prompt,
        json: true,
        purpose: AiPurpose.parse,
      );

      if (raw.trim().isEmpty) {
        return {'status': 'error', 'message': 'AI returned empty response'};
      }
      try {
        final jsonStr = raw.replaceAll('```json', '').replaceAll('```', '').trim();
        return Map<String, dynamic>.from(jsonDecode(jsonStr) as Map);
      } catch (e) {
        debugPrint('AI Parse Error: $e');
        return {'status': 'error', 'message': 'Invalid AI response format'};
      }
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

      final raw = await _generate(
        userId,
        modelName: config.parserModel,
        prompt: prompt,
        json: true,
        purpose: AiPurpose.parse,
      );

      if (raw.trim().isEmpty) return [];
      try {
        final jsonStr = raw.replaceAll('```json', '').replaceAll('```', '').trim();
        final list = jsonDecode(jsonStr) as List<dynamic>;
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      } catch (e) {
        debugPrint('AI Document Parse Error: $e');
        return [];
      }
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

      final raw = await _generate(
        // Structured JSON output uses parserModel elsewhere in this file
        // (parseTransaction, parseDocument) — this call used coachModel
        // instead, the only functional difference from AI Coach chat
        // (which is confirmed working), and a plausible reason this
        // specific call could fail differently than Coach chat does.
        userId,
        modelName: config.parserModel,
        prompt: prompt,
        json: true,
        purpose: AiPurpose.insight,
      );

      if (raw.trim().isEmpty) {
        throw Exception('Empty insight response');
      }
      final decoded =
          jsonDecode(raw.replaceAll('```json', '').replaceAll('```', '').trim());
      final result = Map<String, dynamic>.from(decoded as Map);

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

/// Internal signal that the streaming proxy path is unusable for this call
/// (not signed in, non-200 from `aiGenerateStream`, dead stream). Always
/// caught inside [_generateStream], where it triggers the unary fallback.
class _AiStreamException implements Exception {
  final String message;
  _AiStreamException(this.message);
  @override
  String toString() => 'AiStreamException: $message';
}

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
