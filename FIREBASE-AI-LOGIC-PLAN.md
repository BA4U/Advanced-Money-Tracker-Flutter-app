# Firebase AI Logic — AMT Implementation Plan

> **Why this matters:** Right now, every logged-in user can read your Gemini API keys straight from Firestore dev tools. Firebase AI Logic fixes this — the key never leaves Google's servers. You also get a real AI monitoring dashboard, built-in per-user rate limiting, and the server-side Prompt Templates tab already visible in your Firebase console.

---

## What Changes (Big Picture)

| Before | After |
|--------|-------|
| `google_generative_ai` package — direct API calls | `firebase_ai` package — calls go through Firebase proxy |
| API keys in `system_config/ai_keys` (client-readable) | **No keys in Firestore** — Firebase manages credentials |
| Manual key rotation logic in `gemini_service.dart` | Removed entirely |
| Custom `aiUsageCount` tracking per user doc | Firebase built-in per-user rate limits |
| AI monitoring: none | Firebase console dashboard (already enabled at 100%) |
| Prompt templates: Firestore `ai_config` doc | Firebase console Prompt Templates tab (+ Firestore fallback) |

---

## Critical Note: Model Versions (June 2026)

From the Firebase docs right now:
> "Gemini 2.0 Flash and Flash-Lite models will shut down on June 1, 2026."

Our current models (`gemini-2.5-flash` and `gemini-2.5-flash-lite`) are **fine** — the shutdown only affects the 2.0 generation. No change needed there.

---

## Phase 0: Firebase SDK Version Upgrade (Prerequisites)

**This must happen first.** `firebase_ai` 3.12.1 requires newer Firebase packages than what AMT currently uses.

### Current versions in `pubspec.yaml`
```yaml
firebase_core: ^2.27.0
firebase_auth: ^4.17.0
cloud_firestore: ^4.15.0
firebase_analytics: ^10.8.0
firebase_crashlytics: ^3.4.18
firebase_performance: ^0.9.3+18
firebase_messaging: ^14.7.0
```

### Required versions for `firebase_ai: ^3.12.1`
```yaml
firebase_core: ^4.9.0        # was ^2.27.0 — MAJOR bump
firebase_auth: ^6.5.1        # was ^4.17.0 — MAJOR bump
cloud_firestore: ^5.6.0      # was ^4.15.0 — MAJOR bump
firebase_analytics: ^11.3.0  # was ^10.8.0 — MAJOR bump
firebase_crashlytics: ^4.2.0 # was ^3.4.18 — MAJOR bump
firebase_performance: ^0.10.0+18  # was ^0.9.3
firebase_messaging: ^15.1.0  # was ^14.7.0 — MAJOR bump
```

### How to do it

Run these in PowerShell via Desktop Commander:
```powershell
cd "E:\Advanced Money Tracker app - Android and IOS\flutter_app"
flutter pub outdated
```

Then update `pubspec.yaml` with the new versions, and run:
```powershell
flutter pub get
flutter pub upgrade
```

Check for breaking changes with:
```powershell
flutter analyze
```

**Expected breaking changes:** FlutterFire major bumps rarely break app-level code — mostly internal API changes. The `firebase_core` init call, Firestore queries, and Auth usage we have are standard and should work unchanged. Run the app on web first to verify.

---

## Phase 1: Install Firebase AI Logic SDK

### 1a. Update `pubspec.yaml`

Remove:
```yaml
google_generative_ai: ^0.4.3
```

Add:
```yaml
firebase_ai: ^3.12.1
```

The `firebase_ai` package brings Gemini support **through Firebase** and depends on `firebase_core`, `firebase_auth`, and `firebase_app_check` automatically.

### 1b. No changes to `main.dart`

Firebase is already initialized via `Firebase.initializeApp()` — `firebase_ai` uses that same instance. Nothing else needed at boot.

---

## Phase 2: Rewrite `gemini_service.dart`

This is the main code change. The new service is **simpler** — no key rotation, no Firestore key reads, no SecureStorage for API keys.

Replace the entire file at:
`flutter_app/lib/core/services/gemini_service.dart`

```dart
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final geminiServiceProvider = Provider<GeminiService>((ref) => GeminiService());

/// Remote-configurable AI settings.
/// Stored in Firestore at `system_config/ai_config`.
/// Every field has a safe default — a missing doc never breaks AI.
class AiConfig {
  final String coachModel;
  final String parserModel;
  final int freeDailyLimit;
  final int premiumDailyLimit;
  final int contextTransactionCount;
  final String extraCoachInstructions;
  final String coachPromptTemplate;
  final String parserPromptTemplate;
  final String insightPromptTemplate;
  final bool insightEnabled;

  const AiConfig({
    this.coachModel = 'gemini-2.5-flash',
    this.parserModel = 'gemini-2.5-flash-lite',
    this.freeDailyLimit = 5,
    this.premiumDailyLimit = 20,
    this.contextTransactionCount = 25,
    this.extraCoachInstructions = '',
    this.coachPromptTemplate = '',
    this.parserPromptTemplate = '',
    this.insightPromptTemplate = '',
    this.insightEnabled = true,
  });

  factory AiConfig.fromMap(Map<String, dynamic> data) {
    const def = AiConfig();
    return AiConfig(
      coachModel: (data['coachModel'] as String?)?.trim().isNotEmpty == true
          ? data['coachModel']
          : def.coachModel,
      parserModel: (data['parserModel'] as String?)?.trim().isNotEmpty == true
          ? data['parserModel']
          : def.parserModel,
      freeDailyLimit:
          (data['freeDailyLimit'] as num?)?.toInt() ?? def.freeDailyLimit,
      premiumDailyLimit:
          (data['premiumDailyLimit'] as num?)?.toInt() ?? def.premiumDailyLimit,
      contextTransactionCount:
          (data['contextTransactionCount'] as num?)?.toInt() ??
              def.contextTransactionCount,
      extraCoachInstructions:
          data['extraCoachInstructions'] as String? ?? def.extraCoachInstructions,
      coachPromptTemplate:
          data['coachPromptTemplate'] as String? ?? def.coachPromptTemplate,
      parserPromptTemplate:
          data['parserPromptTemplate'] as String? ?? def.parserPromptTemplate,
      insightPromptTemplate:
          data['insightPromptTemplate'] as String? ?? def.insightPromptTemplate,
      insightEnabled: data['insightEnabled'] as bool? ?? def.insightEnabled,
    );
  }
}

/// Replaces {placeholder} tokens in a prompt template.
String renderPromptTemplate(String template, Map<String, String> vars) {
  var out = template;
  vars.forEach((key, value) => out = out.replaceAll('{$key}', value));
  return out;
}

class GeminiService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  // ── Firebase AI Logic initialization ─────────────────────────────────────
  // Uses the Gemini Developer API (free tier). The API key is managed by
  // Firebase — it never reaches the client app. The proxy service handles
  // authentication using the user's Firebase Auth token.
  final _firebaseAI = FirebaseAI.googleAI();

  // Config cache (5-minute TTL)
  AiConfig? _cachedConfig;
  DateTime? _configFetchedAt;

  Future<AiConfig> getConfig() async {
    final now = DateTime.now();
    if (_cachedConfig != null &&
        _configFetchedAt != null &&
        now.difference(_configFetchedAt!).inMinutes < 5) {
      return _cachedConfig!;
    }
    try {
      final doc =
          await _db.collection('system_config').doc('ai_config').get();
      _cachedConfig = AiConfig.fromMap(doc.data() ?? {});
    } catch (_) {
      _cachedConfig = const AiConfig();
    }
    _configFetchedAt = now;
    return _cachedConfig!;
  }

  // ── Internal: checked AI call with daily quota ────────────────────────────
  Future<T> _callWithQuota<T>(
    Future<T> Function(GenerativeModel model) task,
    String userId, {
    required String modelName,
    GenerationConfig? generationConfig,
    bool countUsage = true,
  }) async {
    final config = await getConfig();
    final userDoc = await _db.collection('users').doc(userId).get();
    final userData = userDoc.data() ?? {};
    final String tier = userData['tier'] ?? 'free';

    // Daily quota check (Firebase AI Logic also has built-in per-user rate
    // limits in the console, but we keep this for our own UX messaging).
    final int dailyLimit = userData['aiDailyLimit'] ??
        (tier == 'premium' ? config.premiumDailyLimit : config.freeDailyLimit);
    final String today = DateTime.now().toIso8601String().split('T')[0];
    final String lastUsageDate = userData['lastAiUsageDate'] ?? '';
    int currentUsage = userData['aiUsageCount'] ?? 0;

    if (lastUsageDate != today) currentUsage = 0;

    if (countUsage && currentUsage >= dailyLimit) {
      throw Exception(
        'Daily AI limit reached ($dailyLimit requests). Upgrade to Premium for more access.',
      );
    }

    // Create model — Firebase AI Logic handles auth & key management.
    final model = _firebaseAI.generativeModel(
      model: modelName,
      generationConfig: generationConfig,
    );

    final result = await task(model);

    if (countUsage) {
      await _db.collection('users').doc(userId).update({
        'aiUsageCount': currentUsage + 1,
        'lastAiUsageDate': today,
      });
    }

    return result;
  }

  // ── AI Coach ──────────────────────────────────────────────────────────────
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
      final currency = userDoc.data()?['currency'] ?? 'INR';

      final historyText = history.isEmpty
          ? ''
          : 'Conversation so far:\n${history.map((m) => '${m['role']}: ${m['text']}').join('\n')}\n';

      const defaultTemplate = '''
You are an expert AI Financial Coach for the "Advanced Money Tracker" app.

User's financial snapshot:
{snapshot}

{history}
User Query: "{query}"
User Currency: {currency}
User App Language: {language}

Guidelines:
1. Always use {currency} as the currency symbol. Never use USD or \$ unless asked.
2. Respond in the user's app language ({language}).
3. Base advice on the snapshot: transactions, goals, scheduled payments, loans. Use real numbers.
4. If the user asks for suggestions, give 3 actionable points.
5. Be encouraging but professionally accurate. Keep answers concise.
{extra}

Format responses using clean Markdown.
''';

      final template = config.coachPromptTemplate.trim().isNotEmpty
          ? config.coachPromptTemplate
          : defaultTemplate;

      final prompt = renderPromptTemplate(template, {
        'snapshot': context,
        'history': historyText,
        'query': query,
        'currency': currency,
        'language': languageCode,
        'extra': config.extraCoachInstructions,
      });

      return await _callWithQuota(
        modelName: config.coachModel,
        (model) async {
          final response = await model.generateContent([Content.text(prompt)]);
          return response.text ?? 'Could not generate advice. Try again.';
        },
        userId,
      );
    } catch (e) {
      return e.toString();
    }
  }

  // ── Smart Advice (Goals screen) ───────────────────────────────────────────
  Future<String> getSmartAdvice(String userId, String context) async {
    try {
      final config = await getConfig();
      return await _callWithQuota(
        modelName: config.coachModel,
        (model) async {
          final prompt = '''
You are an Elite Smart Financial Advisor.
Analyze the following context (Goals, Balance, Habits):
$context

Provide a strategic recommendation:
1. Goal Prioritization: Can they afford their goals by the target date?
2. Funding Strategy: Recommend using savings, emergency funds, or a loan based on their income habit.
3. Smart Deals: If they have a high-value goal (e.g. MacBook, iPhone), suggest a simulated deal/price drop trend.

Format as Markdown with professional emojis. Keep it elite and concise.
''';
          final response = await model.generateContent([Content.text(prompt)]);
          return response.text ?? 'Could not generate advice. Try again.';
        },
        userId,
      );
    } catch (e) {
      return 'Strategic advice unavailable. $e';
    }
  }

  // ── Transaction Parser ────────────────────────────────────────────────────
  Future<Map<String, dynamic>> parseTransaction(
      String userId, String text) async {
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

      return await _callWithQuota(
        modelName: config.parserModel,
        generationConfig:
            GenerationConfig(responseMimeType: 'application/json'),
        (model) async {
          final response = await model.generateContent([Content.text(prompt)]);
          String jsonStr = response.text!
              .replaceAll('```json', '')
              .replaceAll('```', '')
              .trim();
          return jsonDecode(jsonStr);
        },
        userId,
      );
    } catch (e) {
      return _parseLocally(text);
    }
  }

  // ── Daily AI Insight ──────────────────────────────────────────────────────
  Future<Map<String, dynamic>?> getDailyInsight(
    String userId,
    Future<String> Function() snapshotBuilder, {
    String languageCode = 'en',
  }) async {
    try {
      final config = await getConfig();
      if (!config.insightEnabled) return null;

      final today = DateTime.now().toIso8601String().split('T')[0];
      final userDoc = await _db.collection('users').doc(userId).get();
      final cached =
          userDoc.data()?['aiInsight'] as Map<String, dynamic>?;
      if (cached != null &&
          cached['date'] == today &&
          cached['lang'] == languageCode) {
        return cached;
      }

      final snapshot = await snapshotBuilder();

      const defaultTemplate = '''
You are the proactive financial advisor inside the "Advanced Money Tracker" app.

User's financial snapshot:
{snapshot}

Task: choose the SINGLE most valuable recommendation for this user today.

Decision framework — walk it in order and stop at the first level that applies:
1. Urgent risk: upcoming scheduled payments or EMIs the current balance cannot cover, or spending exceeding income this month.
2. Goal pace: a savings goal behind schedule for its target date. Suggest the most impactful concrete adjustment.
3. Spending anomaly: a category clearly above THIS USER'S own recent months (compare this month vs last month). Generic thresholds don't apply — their history is the baseline.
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

      final result = await _callWithQuota(
        modelName: config.coachModel,
        generationConfig:
            GenerationConfig(responseMimeType: 'application/json'),
        countUsage: false, // insight doesn't consume chat quota
        (model) async {
          final response = await model.generateContent([Content.text(prompt)]);
          String jsonStr = response.text!
              .replaceAll('```json', '')
              .replaceAll('```', '')
              .trim();
          return Map<String, dynamic>.from(jsonDecode(jsonStr));
        },
        userId,
      );

      final insight = {
        'title': result['title'] ?? '',
        'message': result['message'] ?? '',
        'type': result['type'] ?? 'saving',
        'date': today,
        'lang': languageCode,
      };
      await _db.collection('users').doc(userId).update({'aiInsight': insight});
      return insight;
    } catch (_) {
      return null; // Card simply hides if insight unavailable
    }
  }

  // ── Local fallback parser ─────────────────────────────────────────────────
  Map<String, dynamic> _parseLocally(String text) {
    final lower = text.toLowerCase();
    double amount = 0;
    final amountMatch = RegExp(r'(\d+[.,]?\d*)').firstMatch(lower);
    if (amountMatch != null) {
      amount =
          double.tryParse(amountMatch.group(1)!.replaceAll(',', '')) ?? 0;
    }
    if (lower.contains('salary') ||
        lower.contains('income') ||
        lower.contains('received') ||
        lower.contains('credited')) {
      return {
        'amount': amount,
        'category': 'Salary',
        'type': 'income',
        'note': text,
        'status': 'success',
      };
    }
    return {
      'amount': amount,
      'category': 'General',
      'type': 'expense',
      'note': text,
      'status': 'success',
    };
  }
}
```

### What's removed vs current code

| Removed | Why |
|---------|-----|
| `import 'package:google_generative_ai/...'` | Replaced by `firebase_ai` |
| `SecureStorageService` import + usage | No more user-supplied API key feature |
| `system_config/ai_keys` Firestore read | Firebase holds the key server-side |
| Key rotation loop (`Random().nextInt(...)`) | Firebase proxy handles this |
| Pro user bypass with custom key | Simplified — all users go through Firebase |
| `_MockAIException` | No longer needed — Firebase returns real errors |

---

## Phase 3: Clean Up Firestore

Once Firebase AI Logic is live, do these in the Firebase console:

1. **Delete `system_config/ai_keys`** — the document holding your raw API key. It's no longer needed and is a security risk as long as it exists.

2. **Keep `system_config/ai_config`** — still used for model names, limits, and prompt templates.

3. **Update Firestore security rules** to explicitly block reads of `system_config/ai_keys` (belt-and-suspenders, even after deletion):
   ```
   match /system_config/{doc} {
     allow read: if doc != 'ai_keys';
   }
   ```

---

## Phase 4: Enable App Check (Strongly Recommended)

App Check prevents unauthorized apps from calling your Gemini API via Firebase. Without it, anyone with your `google-services.json` could make AI calls on your dime.

### Setup steps

**1. Add the package:**
```yaml
firebase_app_check: ^0.4.4+1
```

**2. Initialize in `main.dart`** (after `Firebase.initializeApp()`):
```dart
import 'package:firebase_app_check/firebase_app_check.dart';

await FirebaseAppCheck.instance.activate(
  // Android: Play Integrity for production, debug provider for testing
  androidProvider: AndroidProvider.playIntegrity,
  // iOS: DeviceCheck for production
  appleProvider: AppleProvider.deviceCheck,
  // Web: reCAPTCHA v3 (get site key from Firebase console)
  webProvider: ReCaptchaV3Provider('your-recaptcha-site-key'),
);
```

**3. In Firebase console:** Go to App Check → Register each app (Android, iOS, Web) → enforce for Firebase AI Logic.

**Result:** Only your actual app builds can make AI calls. No one can reverse-engineer the key from your APK/IPA/JS bundle.

---

## Phase 5: Server-Side Prompt Templates (Use the Console Tab)

The "Prompt Templates" tab visible in your Firebase console is for storing prompts server-side — so you can edit them without a new build.

**Current approach** (Phase 2 above): prompts are in `system_config/ai_config` Firestore doc with `coachPromptTemplate`, `parserPromptTemplate`, `insightPromptTemplate` fields.

**Future approach** (when you're ready): migrate those to the Firebase console Prompt Templates tab. The `firebase_ai` SDK can fetch and use them directly:

```dart
// Example: fetch a server-managed prompt template
final model = _firebaseAI.generativeModel(model: 'gemini-2.5-flash');
// Templates are referenced by their display name from the console
```

This is a PREVIEW feature — the Firestore approach from Phase 2 works now and is safe to keep long-term. Switch when Firebase GA-releases the template feature.

---

## Phase 6: AI Monitoring (Already Done)

Your Firebase console shows "AI Monitoring: Enabled" at 100% sampling. Once Firebase AI Logic SDK is making the calls, the dashboard will automatically show:

- Request count by model
- Token usage (input + output)
- Latency percentiles
- Error rates
- Cost estimates

Nothing to configure — it activates the moment you migrate.

---

## Implementation Order

```
Week 1
├── Phase 0: Upgrade Firebase SDK versions (pubspec + flutter pub get + analyze)
└── Phase 1: Add firebase_ai to pubspec

Week 2
├── Phase 2: Replace gemini_service.dart (the actual migration)
├── Test: AI Coach, parser, daily insight on web + Android
└── Phase 3: Delete system_config/ai_keys from Firestore

Week 3
├── Phase 4: Add App Check (production security)
└── Monitor AI dashboard after launch
```

---

## How to Test Before Merging

1. Run the web app locally (or deploy to Vercel staging):
   ```powershell
   flutter run -d chrome
   ```

2. Check these flows work end-to-end:
   - [ ] AI Coach responds (not a fallback/error string)
   - [ ] Voice → parse transaction → correct JSON
   - [ ] Daily insight card appears on dashboard
   - [ ] Hitting daily limit shows the right error message
   - [ ] Firebase console → AI Logic → shows request traffic

3. Check no Gemini key appears in browser dev tools network tab (confirm the key stays server-side).

---

## pubspec.yaml — Final State

```yaml
# Firebase (updated for firebase_ai compatibility)
firebase_core: ^4.9.0
firebase_auth: ^6.5.1
cloud_firestore: ^5.6.0
cloud_functions: ^4.7.0
firebase_analytics: ^11.3.0
firebase_crashlytics: ^4.2.0
firebase_performance: ^0.10.0+18
firebase_messaging: ^15.1.0
firebase_app_check: ^0.4.4+1  # NEW

# AI — replaces google_generative_ai
firebase_ai: ^3.12.1           # NEW (replaces google_generative_ai: ^0.4.3)
```

---

## What You Don't Need to Change

- `financial_snapshot_service.dart` — no AI calls, unchanged
- `ai_insight_card.dart` — unchanged
- `ai_coach_screen.dart` — calls `geminiService.getFinancialAdvice()`, same method name/signature
- `smart_ai_input.dart` — no Gemini calls directly
- All prompt logic and the `renderPromptTemplate` function — unchanged
- Firestore structure for users, goals, transactions — unchanged

The migration is entirely contained inside `gemini_service.dart` and `pubspec.yaml`.

---

*Sources: [Firebase AI Logic docs](https://firebase.google.com/docs/ai-logic) · [firebase_ai pub.dev](https://pub.dev/packages/firebase_ai) · package version 3.12.1*
