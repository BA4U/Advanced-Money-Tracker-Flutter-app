import { GoogleGenerativeAI, GenerativeModel } from '@google/generative-ai';
import { doc, getDoc } from 'firebase/firestore';
import { db } from '../lib/firebase';
import type { Transaction, Goal, RecurringTransaction, Loan } from '../types';

const DAILY_LIMIT = 20;
const MODEL_NAME = 'gemini-2.5-flash';

/**
 * Fetch keys from Firestore and attempt rotation locally
 * This avoids the need for Cloud Functions (Blaze Plan)
 */
async function callGeminiWithRotation(executeTask: (model: GenerativeModel) => Promise<any>): Promise<any> {
    try {
        const configDoc = await getDoc(doc(db, 'system_config', 'ai_keys'));
        const keys: string[] = configDoc.data()?.keys || [];

        if (keys.length === 0) {
            throw new Error("No API keys found in Firestore config.");
        }

        let startIndex = Math.floor(Math.random() * keys.length);
        let lastError: any;

        for (let i = 0; i < keys.length; i++) {
            const currentIndex = (startIndex + i) % keys.length;
            const apiKey = keys[currentIndex];

            try {
                const genAI = new GoogleGenerativeAI(apiKey);
                const model = genAI.getGenerativeModel({ model: MODEL_NAME });
                return await executeTask(model);
            } catch (error: any) {
                lastError = error;
                if (error.message?.includes('429') || error.message?.includes('503') || error.message?.includes('quota')) {
                    console.warn(`Key #${currentIndex + 1} exhausted. Rotating...`);
                    continue;
                }
                throw error;
            }
        }
        throw lastError || new Error("All keys exhausted.");
    } catch (error) {
        console.error("Gemini Rotation Error:", error);
        throw error;
    }
}

async function* callGeminiWithRotationStream(executeTask: (model: GenerativeModel) => AsyncGenerator<string, void, unknown>): AsyncGenerator<string, void, unknown> {
    try {
        const configDoc = await getDoc(doc(db, 'system_config', 'ai_keys'));
        const keys: string[] = configDoc.data()?.keys || [];

        if (keys.length === 0) {
            yield "AI is temporarily unavailable. Please try again later.";
            return;
        }

        let startIndex = Math.floor(Math.random() * keys.length);

        for (let i = 0; i < keys.length; i++) {
            const currentIndex = (startIndex + i) % keys.length;
            const apiKey = keys[currentIndex];

            try {
                const genAI = new GoogleGenerativeAI(apiKey);
                const model = genAI.getGenerativeModel({ model: MODEL_NAME });
                const gen = executeTask(model);
                for await (const chunk of gen) {
                    yield chunk;
                }
                return;
            } catch (error: any) {
                if (error.message?.includes('429') || error.message?.includes('503') || error.message?.includes('quota')) {
                    console.warn(`Key #${currentIndex + 1} exhausted. Rotating...`);
                    continue;
                }
                throw error;
            }
        }
        yield "All AI channels are busy. Please try again in a few minutes.";
    } catch (error) {
        console.error("Gemini Stream Error:", error);
        yield "Sorry, I couldn't process your request right now.";
    }
}

// Simple hash for caching
async function hashPrompt(prompt: string): Promise<string> {
    const encoder = new TextEncoder();
    const data = encoder.encode(prompt);
    const hashBuffer = await crypto.subtle.digest('SHA-256', data);
    const hashArray = Array.from(new Uint8Array(hashBuffer));
    return hashArray.map(b => b.toString(16).padStart(2, '0')).join('');
}

function checkCache(hash: string): string | null {
    const cacheKey = `ai_cache_${hash}`;
    const cached = localStorage.getItem(cacheKey);
    if (!cached) return null;
    try {
        const { response, timestamp } = JSON.parse(cached);
        const age = Date.now() - timestamp;
        if (age > 24 * 60 * 60 * 1000) {
            localStorage.removeItem(cacheKey);
            return null;
        }
        return response;
    } catch {
        localStorage.removeItem(cacheKey);
        return null;
    }
}

function saveCache(hash: string, response: string): void {
    const cacheKey = `ai_cache_${hash}`;
    localStorage.setItem(cacheKey, JSON.stringify({ response, timestamp: Date.now() }));
}

function checkRateLimit(): { limited: boolean; remaining: number } {
    const now = new Date();
    const today = now.toISOString().split('T')[0];
    const storageKey = `ai_usage_${today}`;

    const usage = parseInt(localStorage.getItem(storageKey) || '0');

    if (usage >= DAILY_LIMIT) {
        return { limited: true, remaining: 0 };
    }

    localStorage.setItem(storageKey, (usage + 1).toString());
    return { limited: false, remaining: DAILY_LIMIT - (usage + 1) };
}

export async function getSmartAdvice(
    _userId: string,
    context: string
): Promise<string> {
    try {
        return await callGeminiWithRotation(async (model) => {
            const prompt = `You are an Elite Smart Financial Advisor.
            Analyze: ${context}.
            Provide: 1. Goal analysis, 2. Funding strategy, 3. Market deals.
            Markdown format. Elite tone.`;
            const result = await model.generateContent(prompt);
            return result.response.text();
        });
    } catch (error: any) {
        return "Upgrade to Premium for strategic insights.";
    }
}

export async function getFinancialAdvice(
    userMessage: string,
    transactions: Transaction[],
    balance: { income: number; expense: number; total: number },
    goals: Goal[] = [],
    recurring: RecurringTransaction[] = [],
    currencySymbol: string = '$',
    language: string = 'en',
    loans: Loan[] = []
): Promise<string> {
    const { limited } = checkRateLimit();
    if (limited) {
        return "Daily limit reached. Try again tomorrow!";
    }

    const context = buildFinancialContext(transactions, balance, goals, recurring, currencySymbol, loans);
    const prompt = `You are an elite, highly practical financial coach and wealth strategist.
User Financial Snapshot:
${context}

User Question/Command: "${userMessage}"

RULES:
1. Answer directly and concisely (under 160 words).
2. NO ROBOTIC PREAMBLES: Never say "Hello, I am your financial coach..." or recite the app name. Never mechanically read out their snapshot numbers ("Based on your snapshot of today's date...").
3. BROAD QUESTIONS (e.g. "How can I earn more money?", "How to save more?"): Give 2-3 specific, high-leverage directions, and end with 1-2 thoughtful clarifying questions about their skills, time, or risk to help tailor the plan.
4. Language: Respond in ${language === 'hi' ? 'Hindi' : 'English'}, or match the user's input language.
Use clean Markdown with bullet points.`;

    // Check cache
    const hash = await hashPrompt(prompt);
    const cached = checkCache(hash);
    if (cached) return cached;

    try {
        const response = await callGeminiWithRotation(async (model) => {
            const result = await model.generateContent(prompt);
            return result.response.text();
        });
        saveCache(hash, response);
        return response;
    } catch (error: any) {
        console.error('AI Error:', error);
        return "Sorry, I couldn't process your request right now. Please try again.";
    }
}

export async function* getFinancialAdviceStream(
    userMessage: string,
    transactions: Transaction[],
    balance: { income: number; expense: number; total: number },
    goals: Goal[] = [],
    recurring: RecurringTransaction[] = [],
    currencySymbol: string = '$',
    language: string = 'en',
    loans: Loan[] = []
): AsyncGenerator<string, void, unknown> {
    const { limited } = checkRateLimit();
    if (limited) {
        yield "Daily limit reached. Try again tomorrow!";
        return;
    }

    const context = buildFinancialContext(transactions, balance, goals, recurring, currencySymbol, loans);
    const prompt = `You are an elite, highly practical financial coach and wealth strategist.
User Financial Snapshot:
${context}

User Question/Command: "${userMessage}"

RULES:
1. Answer directly and concisely (under 160 words).
2. NO ROBOTIC PREAMBLES: Never say "Hello, I am your financial coach..." or recite the app name. Never mechanically read out their snapshot numbers ("Based on your snapshot of today's date...").
3. BROAD QUESTIONS (e.g. "How can I earn more money?", "How to save more?"): Give 2-3 specific, high-leverage directions, and end with 1-2 thoughtful clarifying questions about their skills, time, or risk to help tailor the plan.
4. Language: Respond in ${language === 'hi' ? 'Hindi' : 'English'}, or match the user's input language.
Use clean Markdown with bullet points.`;

    // Check cache
    const hash = await hashPrompt(prompt);
    const cached = checkCache(hash);
    if (cached) {
        yield cached;
        return;
    }

    const buffer: string[] = [];
    try {
        await callGeminiWithRotationStream(async function* (model) {
            const result = await model.generateContentStream(prompt);
            for await (const chunk of result.stream) {
                const text = chunk.text();
                if (text) {
                    buffer.push(text);
                    yield text;
                }
            }
        });
        const fullText = buffer.join('');
        if (fullText) saveCache(hash, fullText);
    } catch (error: any) {
        console.error('AI Stream Error:', error);
        yield "Sorry, I couldn't process your request right now. Please try again.";
    }
}

function buildFinancialContext(
    transactions: Transaction[],
    balance: { income: number; expense: number; total: number },
    goals: Goal[],
    recurring: RecurringTransaction[],
    currencySymbol: string,
    loans: Loan[] = []
): string {
    const categoryBreakdown = transactions
        .filter(t => t.type === 'expense')
        .reduce((acc, txn) => {
            acc[txn.category] = (acc[txn.category] || 0) + txn.amount;
            return acc;
        }, {} as Record<string, number>);

    const topCategories = Object.entries(categoryBreakdown)
        .sort(([, a], [, b]) => b - a)
        .slice(0, 3)
        .map(([cat, amount]) => `${cat}: ${currencySymbol}${amount.toFixed(2)}`)
        .join(', ');

    const goalsSummary = goals.length > 0
        ? goals.map(g => `- ${g.name}: ${currencySymbol}${g.currentSaved || 0} / ${currencySymbol}${g.targetAmount} (Target: ${new Date(g.targetDate).toLocaleDateString()})`).join('\n')
        : 'No active goals.';

    const recurringSummary = recurring.length > 0
        ? recurring.map(r => `- ${r.description}: ${currencySymbol}${r.amount} (${r.frequency})`).join('\n')
        : 'No recurring expenses tracked.';

    const loansSummary = loans.length > 0
        ? loans.map(l => `- ${l.name}: ${currencySymbol}${l.remainingAmount} / ${currencySymbol}${l.totalAmount} (EMI: ${currencySymbol}${l.emiAmount})`).join('\n')
        : 'No active loans tracked.';

    return `
- Total Balance: ${currencySymbol}${balance.total.toFixed(2)}
- Income: ${currencySymbol}${balance.income.toFixed(2)}
- Expenses: ${currencySymbol}${balance.expense.toFixed(2)}
- Number of Transactions: ${transactions.length}
- Top Spending Categories: ${topCategories || 'None yet'}

Active Goals:
${goalsSummary}

Fixed Expenses (Recurring):
${recurringSummary}

Active Loans & EMIs:
${loansSummary}
  `.trim();
}

// Fallback parser using Regex if AI fails
function parseLocally(text: string): {
    amount?: number;
    category?: string;
    type?: 'income' | 'expense';
    note?: string;
    date?: string;
    isRecurring?: boolean;
} {
    const textLower = text.toLowerCase();
    const result: any = { note: text, type: 'expense' };

    const amountMatch = text.match(/[\d,]+(\.\d{2})?/);
    if (amountMatch) result.amount = parseFloat(amountMatch[0].replace(/,/g, ''));

    if (textLower.match(/\b(spent|paid|bought|expense|cost|bill|subscription|rent|lose|lost)\b/)) result.type = 'expense';
    else if (textLower.match(/\b(earned|income|salary|deposit|received|sold|got|transfer|transferred)\b/)) result.type = 'income';

    const categories: Record<string, string[]> = {
        'Food': ['food', 'eat', 'dinner', 'lunch', 'breakfast', 'snack', 'restaurant', 'coffee', 'grocery', 'groceries', 'drink', 'meal'],
        'Transport': ['transport', 'taxi', 'bus', 'train', 'flight', 'fuel', 'gas', 'petrol', 'diesel', 'uber', 'ola', 'cab', 'ticket'],
        'Housing': ['rent', 'mortgage', 'house', 'apartment', 'repair', 'maintenance', 'furniture'],
        'Utilities': ['bill', 'electricity', 'water', 'internet', 'wifi', 'phone', 'recharge', 'mobile', 'gas', 'power'],
        'Entertainment': ['movie', 'game', 'netflix', 'spotify', 'fun', 'party', 'cinema', 'concert', 'subscription'],
        'Shopping': ['clothes', 'shopping', 'buy', 'shoe', 'dress', 'shirt', 'pants', 'electronics', 'gadget'],
        'Health': ['medical', 'doctor', 'medicine', 'gym', 'health', 'fitness', 'workout', 'yoga', 'hospital'],
        'Education': ['course', 'book', 'school', 'college', 'tuition', 'class', 'learning', 'training'],
        'Personal': ['haircut', 'salon', 'gift', 'donation', 'charity', 'beauty'],
        'Income': ['salary', 'freelance', 'paycheck', 'bonus', 'dividend', 'interest', 'refund']
    };

    for (const [cat, keywords] of Object.entries(categories)) {
        if (keywords.some(k => textLower.includes(k))) {
            result.category = cat;
            break;
        }
    }
    if (!result.category) result.category = result.type === 'income' ? 'Salary' : 'General';
    if (textLower.match(/\b(monthly|every month|subscription|recurring|weekly|daily)\b/)) result.isRecurring = true;

    return result.amount ? result : {};
}

export async function parseTransactionNaturalLanguage(
    transcript: string,
    currencySymbol: string
): Promise<any> {
    try {
        return await callGeminiWithRotation(async (model) => {
            const prompt = `Parse: "${transcript}". Currency: ${currencySymbol}. Return ONLY JSON: {amount:number, category:string, type:string, note:string, date:string, isRecurring:boolean}`;
            const result = await model.generateContent(prompt);
            let text = result.response.text().replace(/```json/g, '').replace(/```/g, '').trim();
            return JSON.parse(text);
        });
    } catch (error) {
        console.warn('AI Parsing failed, switching to local fallback:', error);
        return parseLocally(transcript);
    }
}

async function fileToGenerativePart(file: File): Promise<{ inlineData: { data: string; mimeType: string } }> {
    return new Promise((resolve, reject) => {
        const reader = new FileReader();
        reader.onloadend = () => {
            const base64Data = (reader.result as string).split(',')[1];
            resolve({ inlineData: { data: base64Data, mimeType: file.type } });
        };
        reader.onerror = reject;
        reader.readAsDataURL(file);
    });
}

export async function scanReceipt(file: File): Promise<any> {
    try {
        const imagePart = await fileToGenerativePart(file);
        return await callGeminiWithRotation(async (model) => {
            const prompt = `Analyze receipt. Return ONLY JSON: {amount:number, category:string, date:string, note:string}`;
            const result = await model.generateContent([prompt, imagePart]);
            let text = result.response.text().replace(/```json/g, '').replace(/```/g, '').trim();
            return { ...JSON.parse(text), type: 'expense' };
        });
    } catch (error: any) {
        console.error('Receipt scan error:', error);
        throw new Error('Failed to scan receipt. Please try again.');
    }
}
