# AI Features: Audit, Costs & Roadmap
**Advanced Money Tracker · June 12, 2026**

---

## 1. The headline problem

Every AI feature in the app calls `gemini-1.5-flash`. Google shut that model down in September 2025. All calls return a 404 error today.

The app doesn't crash because every AI function has a try/catch that swallows the error and returns a canned fallback. So right now:

- AI Coach returns generic mock advice ("save 20% of your income...")
- Quick Log falls back to a regex parser (finds a number, guesses income vs expense from keywords)
- Users think they're talking to AI. They're not.

**Fix: change one string in `gemini_service.dart` (3 places use the model name).** Recommended replacements below.

---

## 2. What AI exists today (the full list)

| # | Feature | Where | How it works now | Status |
|---|---------|-------|------------------|--------|
| 1 | **AI Coach chat** | `ai_coach_screen.dart` → `getFinancialAdvice()` | Each message fetches your last 20 transactions as raw Firestore maps, stuffs them into a prompt with the query and currency, sends to Gemini. No conversation memory: every message is a fresh start. Replies render as Markdown, optional text-to-speech. | Broken (dead model), falls back to keyword-matched canned replies |
| 2 | **Quick Log smart input** | `smart_ai_input.dart` → `parseTransaction()` | Types or speaks "spent 200 on petrol" (English/Hindi/Hinglish). Gemini returns JSON: amount, category, type, note. Transaction auto-saved to Firestore. | Broken (dead model), falls back to local regex |
| 3 | **Voice in / voice out** | Coach + Quick Log | `speech_to_text` for input (en-US or hi-IN based on settings), `flutter_tts` reads coach replies aloud. | Working (on-device, no AI cost) |
| 4 | **"AI Suggests" nudges** | Goal cards, Loans screen → `suggestion_service.dart` | Not AI at all. Template strings stored in Firestore (`system_config/suggestions`) with amounts plugged in. Different copy for free vs premium. | Working, but it's marketing copy labeled "AI" |
| 5 | **Smart strategic advice** | `getSmartAdvice()` in gemini_service | Full prompt written (goal prioritization, funding strategy, deal suggestions). | Dead code: nothing in the app calls it |
| 6 | **Receipt/statement import** | `parseDocument()` in gemini_service | Full prompt written (extracts all transactions from OCR text as JSON list). | Dead code: no screen ever calls it, no OCR wired |

### Infrastructure behind it

- **Key rotation:** global API keys live in Firestore `system_config/ai_keys`, client picks one at random, rotates on 429 errors.
- **Rate limits:** free = 5 AI calls/day, premium = 20/day, counted in the user document. PRO users with their own API key (stored in secure storage) bypass all limits.
- **Mock fallback:** if no keys configured, canned responses keep the UI alive.

### Two security problems worth knowing about

1. **Your global API keys are readable by any logged-in client.** They sit in a Firestore doc the app reads directly. Anyone can open dev tools, grab them, and burn your quota. Industry standard is to proxy AI calls through a server (you already have Vercel functions in `flutter_app/api/` and a Firebase `functions/` folder, so the infrastructure exists).
2. **Daily limits are enforced client-side.** The count check happens in Dart, so a modified client skips it. Server-side enforcement fixes both problems at once.

---

## 3. Improvement plan

| Priority | Change | Effort | Why |
|----------|--------|--------|-----|
| **P0** | Replace `gemini-1.5-flash` with `gemini-2.5-flash-lite` (parser) and `gemini-2.5-flash` (coach) | 30 min | Everything is broken without this. One string per call site. |
| **P0** | Move AI calls to a server endpoint (Vercel function or Cloud Function), keys in env vars | 1-2 days | Stops key theft, enables real rate limiting |
| **P1** | Slim the coach context: send computed totals + category breakdown instead of 20 raw Firestore maps | 2-3 hrs | Raw maps waste ~70% of input tokens on field names, IDs, timestamps. Cheaper AND smarter answers |
| **P1** | Add conversation memory: send last 6 chat turns with each coach message | 1-2 hrs | Today the coach forgets everything between messages. This is the gap users feel most |
| **P1** | Use Gemini's JSON mode (`responseSchema`) for the parser instead of scraping ```json``` fences | 1 hr | Eliminates parse failures from malformed output |
| **P2** | Stream coach replies token-by-token (`generateContentStream`) | 2-3 hrs | Feels 5x faster, standard chat UX |
| **P2** | Wire up `getSmartAdvice()` on the Goals screen (premium feature, button exists in prompt design) | half day | Already written, just needs a UI hook. Replaces fake "AI Suggests" templates with real analysis |
| **P2** | Reply in the user's app language (pass locale to prompt) | 30 min | You just shipped 6 languages; the coach should speak them |
| **P3** | Cache identical parser requests, count tokens with `usageMetadata` and log per-user cost | half day | Visibility before scaling |

---

## 4. New AI features worth building (with token math)

Token estimates assume the slimmed context from P1. "In/out" = tokens per call.

| Feature | What it does | Model | Tokens per use (in/out) | Cost per use |
|---------|--------------|-------|------------------------|--------------|
| **Receipt photo scan** | Snap a receipt, Gemini reads the image directly (no OCR library needed, Gemini is multimodal), returns transactions for one-tap import. `parseDocument` prompt already written. | 2.5 Flash | ~1,300 / 300 | $0.0011 |
| **Bank statement import** | Upload PDF/CSV, extract a month of transactions in one call | 2.5 Flash | ~8,000 / 2,000 | $0.0074 |
| **Weekly AI digest** | Every Monday: "You spent ₹4.2K, 30% above usual. Biggest jump: food delivery." Push notification + dashboard card. Run as a batch job (50% off). | 2.5 Flash-Lite (batch) | ~1,500 / 250 | $0.00017 |
| **Anomaly alerts** | Flag unusual spends in near-real-time ("3x your normal petrol spend") | 2.5 Flash-Lite | ~800 / 100 | $0.00012 |
| **Subscription detector** | Scan recurring patterns, list subscriptions, flag unused ones (matches your marketing site demo!) | 2.5 Flash | ~2,500 / 400 | $0.0018 |
| **Budget auto-pilot** | Suggest category budgets from 3 months of history, one tap to apply | 2.5 Flash | ~3,000 / 500 | $0.0021 |
| **Goal feasibility check** | Real version of the fake "AI Suggests" nudge: can you hit the MacBook goal by March? What to cut? | 2.5 Flash-Lite | ~1,000 / 200 | $0.00018 |

The marketing site already promises "Smart Spending Insights, Conversational Advice, Predictive Budgeting." The digest + anomaly alerts + coach upgrade deliver exactly that.

---

## 5. Current Gemini pricing (official, June 2026)

Per 1M tokens, paid tier, standard. Source: [Google's pricing page](https://ai.google.dev/gemini-api/docs/pricing).

| Model | Input | Output | Free tier? | Best for |
|-------|-------|--------|-----------|----------|
| **Gemini 2.5 Flash-Lite** | $0.10 | $0.40 | Yes | Parser, nudges, alerts (recommended default) |
| **Gemini 2.5 Flash** | $0.30 | $2.50 | Yes | Coach chat, receipts, digests |
| Gemini 2.5 Pro | $1.25 | $10.00 | Yes | Overkill for this app |
| Gemini 3.1 Flash-Lite | $0.25 | $1.50 | Yes | If you want newest-gen cheap |
| Gemini 3.5 Flash | $1.50 | $9.00 | Yes | Premium-tier coach upgrade later |
| Gemini 3.1 Pro Preview | $2.00 | $12.00 | No | Not needed |

Notes that matter for your bill:

- **The free tier still exists on Flash models.** Roughly 1,500 requests/day free. At your current user count, you can likely run the whole app on $0 for months.
- **Batch API is 50% off** — perfect for weekly digests.
- "Output" includes thinking tokens on 2.5/3.x models. Keep `thinkingBudget` low or off for the parser to avoid paying for reasoning you don't need.

---

## 6. What it costs at scale (monthly estimates)

Assumptions: coach message ≈ 700 in / 300 out after context slimming (today it's ~1,700 in because of raw Firestore dumps). Parser ≈ 250 in / 80 out. Mix: coach on 2.5 Flash, everything else on 2.5 Flash-Lite.

| Scenario | AI usage | Monthly cost |
|----------|----------|--------------|
| **Today (100 users, ~10 active AI users)** | ~1,500 coach msgs + 3,000 quick logs | **~$0** (fits free tier) |
| **1,000 users (~100 daily AI users)** | 15,000 coach msgs + 30,000 parses + weekly digests for all | **~$16-20** |
| **10,000 users (~1,000 daily AI users)** | 150,000 coach msgs + 300,000 parses + digests + alerts | **~$160-200** |
| Same 10K users but coach on 3.5 Flash | premium feel for chat | ~$400-450 |

Per-user economics: a heavy free user (5 coach msgs + 10 quick logs daily) costs you about **₹15-20/year**. A premium user at 20 msgs/day costs about **₹60-75/year**. Your premium pricing covers this with huge margin, and PRO users bring their own key, costing you nothing.

The real cost risk isn't tokens. It's the exposed API keys (section 2). One scraper could burn through quota overnight. Fix P0 security before scaling marketing.

---

## 7. Suggested order of work

1. **Week 1:** swap the dead model (P0), ship. AI starts actually working again.
2. **Week 1-2:** server-side proxy + key removal from Firestore (P0 security).
3. **Week 2:** context slimming + chat memory + JSON mode (P1). Coach gets noticeably smarter and 60% cheaper.
4. **Week 3-4:** receipt photo scan + weekly digest. These are the two features users actually show their friends.
5. **Later:** anomaly alerts, subscription detector, budget auto-pilot, streaming.

---

*Pricing sources: [Gemini API pricing](https://ai.google.dev/gemini-api/docs/pricing), [Gemini deprecations](https://ai.google.dev/gemini-api/docs/deprecations). 1.5-series shutdown confirmed September 2025.*
