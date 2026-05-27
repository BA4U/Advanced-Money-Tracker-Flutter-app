const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { GoogleGenerativeAI } = require("@google/generative-ai");
const { defineSecret } = require('firebase-functions/params');

// Define the secret - this will be prompted for during deployment
// or can be set via 'firebase functions:secrets:set GEMINI_API_KEY'
const GEMINI_API_KEY = defineSecret('GEMINI_API_KEY');

exports.getFinancialAdvice = onCall({ secrets: [GEMINI_API_KEY] }, async (request) => {
  // Authentication check
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "The function must be called while authenticated.");
  }

  const { message, context, language, currencySymbol } = request.data;

  if (!message || !context) {
    throw new HttpsError("invalid-argument", "Missing message or context.");
  }

  try {
    const genAI = new GoogleGenerativeAI(GEMINI_API_KEY.value());
    const model = genAI.getGenerativeModel({ model: "gemini-2.0-flash" });

    const languageName = language === 'hi' ? 'Hindi' : 'English';
    const prompt = `You are a friendly, concise AI financial coach. The user's currency is ${currencySymbol}.

IMPORTANT: You MUST respond in ${languageName}.

User's Financial Data:
${context}

User Question: ${message}

Analyze the data and provide advice in this structured format using Markdown:
## 📊 Analysis
Brief analysis (max 2 sentences).

## 🎯 Priorities
1-2 specific focus areas.

## ✅ Do / ❌ Don't
- **Do**: [Actionable tip]
- **Don't**: [Specific warning]

Keep it encouraging but VERY concise (under 200 words). Respond entirely in ${languageName}.`;

    const result = await model.generateContent(prompt);
    const response = await result.response;
    return { text: response.text() };

  } catch (error) {
    console.error("Gemini API Error:", error);
    throw new HttpsError("internal", "Failed to generate financial advice.");
  }
});

exports.parseTransaction = onCall({ secrets: [GEMINI_API_KEY] }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "The function must be called while authenticated.");
  }

  const { transcript, currencySymbol } = request.data;

  try {
    const genAI = new GoogleGenerativeAI(GEMINI_API_KEY.value());
    const model = genAI.getGenerativeModel({ model: "gemini-2.0-flash" });

    const prompt = `
    Analyze this user input: "${transcript}"
    Currency context: ${currencySymbol}
    Return ONLY valid JSON (no markdown, no code blocks):
    {
        "amount": number,
        "category": "Food | Transport | Housing | Utilities | Health | Entertainment | Shopping | Personal | Education | Savings",
        "type": "income" | "expense",
        "note": "string",
        "date": "YYYY-MM-DD",
        "isRecurring": boolean
    }`;

    const result = await model.generateContent(prompt);
    let text = result.response.text();

    // Cleanup JSON
    text = text.replace(/```json/g, '').replace(/```/g, '').trim();
    return JSON.parse(text);

  } catch (error) {
    console.error("Gemini Parse Error:", error);
    throw new HttpsError("internal", "Failed to parse transaction.");
  }
});
