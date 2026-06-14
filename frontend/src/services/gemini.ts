import { GoogleGenerativeAI, GenerativeModel } from '@google/generative-ai';
import { doc, getDoc, updateDoc } from 'firebase/firestore';
import { db } from '../lib/firebase';
import type { Transaction, Goal, RecurringTransaction, Loan } from '../types';

export interface AiConfig {
    coachModel: string;
    parserModel: string;
    freeDailyLimit: number;
    premiumDailyLimit: number;
    contextTransactionCount: number;
    extraCoachInstructions: string;
    coachPromptTemplate: string;
    parserPromptTemplate: string;
    insightPromptTemplate: string;
    insightEnabled: boolean;
}

const DEFAULT_CONFIG: AiConfig = {
    coachModel: 'gemini-2.5-flash',
    parserModel: 'gemini-2.5-flash-lite',
    freeDailyLimit: 5,
    premiumDailyLimit: 20,
    contextTransactionCount: 25,
    extraCoachInstructions: '',
    coachPromptTemplate: '',
    parserPromptTemplate: '',
    insightPromptTemplate: '',
    insightEnabled: true,
};

let cachedConfig: AiConfig | null = null;
let configFetchedAt: number | null = null;

export async function getAiConfig(): Promise<AiConfig> {
    const now = Date.now();
    if (cachedConfig && configFetchedAt && now - configFetchedAt < 5 * 60 * 1000) {
        return cachedConfig;
    }
    try {
        const docRef = await getDoc(doc(db, 'system_config', 'ai_config'));
        const data = docRef.data() || {};
        cachedConfig = {
            coachModel: data.coachModel?.trim() || DEFAULT_CONFIG.coachModel,
            parserModel: data.parserModel?.trim() || DEFAULT_CONFIG.parserModel,
            freeDailyLimit: data.freeDailyLimit || DEFAULT_CONFIG.freeDailyLimit,
            premiumDailyLimit: data.premiumDailyLimit || DEFAULT_CONFIG.premiumDailyLimit,
            contextTransactionCount: data.contextTransactionCount || DEFAULT_CONFIG.contextTransactionCount,
            extraCoachInstructions: data.extraCoachInstructions || DEFAULT_CONFIG.extraCoachInstructions,
            coachPromptTemplate: data.coachPromptTemplate || DEFAULT_CONFIG.coachPromptTemplate,
            parserPromptTemplate: data.parserPromptTemplate || DEFAULT_CONFIG.parserPromptTemplate,
            insightPromptTemplate: data.insightPromptTemplate || DEFAULT_CONFIG.insightPromptTemplate,
            insightEnabled: data.insightEnabled ?? DEFAULT_CONFIG.insightEnabled,
        };
    } catch {
        cachedConfig = { ...DEFAULT_CONFIG };
    }
    configFetchedAt = now;
    return cachedConfig;
}

function renderPromptTemplate(template: string, vars: Record<string, string>): string {
    let out = template;
    for (const [key, value] of Object.entries(vars)) {
        out = out.replace(new RegExp(`{${key}}`, 'g'), value);
    }
    return out;
}

async function callGeminiWithRotation(
    userId: string,
    modelName: string,
    executeTask: (model: GenerativeModel) => Promise<any>,
    options?: { responseMimeType?: string }
): Promise<any> {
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
                const modelConfig: any = { model: modelName };
                if (options?.responseMimeType) {
                    modelConfig.generationConfig = { responseMimeType: options.responseMimeType };
                }
                const model = genAI.getGenerativeModel(modelConfig);
                return await executeTask(model);
            } catch (error: any) {
                lastError = error;
                if (error.message?.includes('429') || error.message?.includes('503') || error.message?.includes('quota')) {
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

export function buildFinancialSnapshot(
    transactions: Transaction[],
    balance: { income: number; expense: number; total: number },
    goals: Goal[],
    recurring: RecurringTransaction[],
    loans: Loan[],
    recentCount = 25
): string {
    const now = new Date();
    const monthStart = new Date(now.getFullYear(), now.getMonth(), 1).getTime();
    const prevMonthStart = new Date(now.getFullYear(), now.getMonth() - 1, 1).getTime();
    const twoMonthsAgoStart = new Date(now.getFullYear(), now.getMonth() - 2, 1).getTime();

    let monthIncome = 0, monthExpense = 0;
    let prevMonthIncome = 0, prevMonthExpense = 0, twoMonthsAgoExpense = 0;
    const monthCategories: Record<string, number> = {};
    const prevMonthCategories: Record<string, number> = {};

    for (const tx of transactions) {
        if (tx.date >= monthStart) {
            if (tx.type === 'income') monthIncome += tx.amount;
            else {
                monthExpense += tx.amount;
                monthCategories[tx.category] = (monthCategories[tx.category] || 0) + tx.amount;
            }
        } else if (tx.date >= prevMonthStart) {
            if (tx.type === 'income') prevMonthIncome += tx.amount;
            else {
                prevMonthExpense += tx.amount;
                prevMonthCategories[tx.category] = (prevMonthCategories[tx.category] || 0) + tx.amount;
            }
        } else if (tx.date >= twoMonthsAgoStart && tx.type === 'expense') {
            twoMonthsAgoExpense += tx.amount;
        }
    }

    const topCategories = Object.entries(monthCategories)
        .sort(([, a], [, b]) => b - a)
        .slice(0, 8)
        .map(([key, val]) => {
            const prev = prevMonthCategories[key] || 0;
            const delta = prev > 0 ? ` (last month ${Math.round(prev)})` : '';
            return `${key}: ${Math.round(val)}${delta}`;
        }).join(', ');

    const goalLines = goals.map(g => {
        const target = g.targetAmount || 0;
        const saved = g.currentSaved || 0;
        const dateStr = g.targetDate ? new Date(g.targetDate).toISOString().split('T')[0] : 'no date';
        return `${g.name}: saved ${Math.round(saved)} of ${Math.round(target)} (by ${dateStr})`;
    }).join('; ');

    const in30Days = now.getTime() + 30 * 24 * 60 * 60 * 1000;
    const scheduledLines = recurring
        .filter(r => r.active && r.nextDueDate && r.nextDueDate <= in30Days)
        .map(r => {
            const dueDate = new Date(r.nextDueDate!);
            const sign = r.type === 'income' ? '+' : '-';
            return `${r.description || r.category} ${sign}${Math.round(r.amount)} (${r.frequency}, due ${dueDate.getMonth() + 1}/${dueDate.getDate()})`;
        }).join('; ');

    const loanLines = loans.map(l => {
        const remaining = l.remainingAmount || 0;
        const total = l.totalAmount || 0;
        const emi = l.emiAmount || 0;
        return `${l.name}: ${Math.round(remaining)} left of ${Math.round(total)}, EMI ${Math.round(emi)}/month (day ${l.nextPaymentDay || '?'})`;
    }).join('; ');

    const recentLines = [...transactions].sort((a, b) => b.date - a.date).slice(0, recentCount).map(tx => {
        const d = new Date(tx.date);
        const sign = tx.type === 'income' ? '+' : '-';
        const note = tx.note || tx.category || '';
        return `${d.getMonth() + 1}/${d.getDate()} ${note} (${tx.category}) ${sign}${Math.round(tx.amount)}`;
    }).join('\n');

    return `Current balance: ${Math.round(balance.total)}
This month: income ${Math.round(monthIncome)}, spent ${Math.round(monthExpense)}
Last month: income ${Math.round(prevMonthIncome)}, spent ${Math.round(prevMonthExpense)}
Two months ago spent: ${Math.round(twoMonthsAgoExpense)}
Top spending categories this month vs last: ${topCategories || 'none yet'}
Savings goals: ${goalLines || 'none'}
Scheduled payments next 30 days: ${scheduledLines || 'none'}
Loans/EMIs: ${loanLines || 'none'}
Total transactions on record: ${transactions.length}
Recent transactions:
${recentLines}`;
}

export async function getDailyInsight(
    userId: string,
    transactions: Transaction[],
    balance: { income: number; expense: number; total: number },
    goals: Goal[],
    recurring: RecurringTransaction[],
    loans: Loan[],
    languageCode = 'en'
): Promise<{ title: string; message: string; type: string } | null> {
    try {
        const config = await getAiConfig();
        if (!config.insightEnabled) return null;

        const today = new Date().toISOString().split('T')[0];
        const userDocRef = doc(db, 'users', userId);
        const userDoc = await getDoc(userDocRef);
        const cached = userDoc.data()?.aiInsight;

        if (cached && cached.date === today && cached.lang === languageCode) {
            return cached;
        }

        const snapshot = buildFinancialSnapshot(transactions, balance, goals, recurring, loans, config.contextTransactionCount);

        const defaultTemplate = `You are the proactive financial advisor inside the "Advanced Money Tracker" app.

User's financial snapshot:
{snapshot}

Task: choose the SINGLE most valuable recommendation for this user today.

Decision framework, walk it in this order and stop at the first level that applies:
1. Urgent risk: upcoming scheduled payments or EMIs the current balance cannot cover, or spending exceeding income this month.
2. Goal pace: a savings goal that is behind schedule for its target date. Suggest the most impactful concrete adjustment.
3. Spending anomaly: a category clearly above THIS USER'S own recent months.
4. No goals set: suggest one realistic saving step sized to their actual income and spending.
5. Everything healthy: point out their strongest positive habit with a real number.

Rules:
- Use only numbers that appear in the snapshot.
- Exactly one recommendation, specific and achievable within a week.
- Message: 2 sentences maximum. Friendly, direct.
- Respond in language: {language}.

Return ONLY JSON: {"title": "short title", "message": "the recommendation", "type": "warning|saving|goal|positive"}`;

        const template = config.insightPromptTemplate.trim() || defaultTemplate;
        const prompt = renderPromptTemplate(template, { snapshot, language: languageCode });

        const result = await callGeminiWithRotation(userId, config.coachModel, async (model) => {
            const response = await model.generateContent(prompt);
            let text = response.response.text().replace(/```json/g, '').replace(/```/g, '').trim();
            return JSON.parse(text);
        }, { responseMimeType: 'application/json' });

        const insight = {
            title: result.title || '',
            message: result.message || '',
            type: result.type || 'saving',
            date: today,
            lang: languageCode,
        };
        await updateDoc(userDocRef, { aiInsight: insight });
        return insight;
    } catch (e) {
        return null;
    }
}

export async function getFinancialAdvice(
    userId: string,
    userMessage: string,
    transactions: Transaction[],
    balance: { income: number; expense: number; total: number },
    goals: Goal[] = [],
    recurring: RecurringTransaction[] = [],
    currencySymbol: string = '$',
    language: string = 'en',
    loans: Loan[] = [],
    history: { role: string; text: string }[] = []
): Promise<string> {
    try {
        const config = await getAiConfig();
        const context = buildFinancialSnapshot(transactions, balance, goals, recurring, loans, config.contextTransactionCount);
        
        const historyText = history.length === 0 ? '' : 'Conversation so far:\\n' + history.map(m => \`\${m.role}: \${m.text}\`).join('\\n') + '\\n';

        const defaultTemplate = \`You are an expert AI Financial Coach for the "Advanced Money Tracker" app.

User's financial snapshot:
{snapshot}

{history}
User Query: "{query}"
User Currency: {currency}
User App Language: {language}

Guidelines:
1. Always use {currency} as the currency symbol.
2. Respond in the user's app language ({language}).
3. Base advice on the snapshot above: transactions, goals, scheduled payments, and loans.
4. Keep answers concise.
\${config.extraCoachInstructions}

Format responses using clean Markdown.\`;

        const template = config.coachPromptTemplate.trim() || defaultTemplate;
        const prompt = renderPromptTemplate(template, {
            snapshot: context,
            history: historyText,
            query: userMessage,
            currency: currencySymbol,
            language: language === 'hi' ? 'Hindi' : 'English',
        });

        return await callGeminiWithRotation(userId, config.coachModel, async (model) => {
            const result = await model.generateContent(prompt);
            return result.response.text();
        });
    } catch (error: any) {
        return \`AI Error: \${error.message}\`;
    }
}

export async function parseTransactionNaturalLanguage(
    userId: string,
    transcript: string,
    currencySymbol: string
): Promise<any> {
    try {
        const config = await getAiConfig();
        const defaultTemplate = \`You are a financial transaction parser. Extract data from this input: "{input}"

Rules:
1. If an amount is found, return it as a number.
2. Identify the type: "income" or "expense".
3. Assign a logical category.
4. Create a clean note/title in English.

Return ONLY valid JSON:
{
  "amount": number or null,
  "category": "string",
  "type": "income|expense",
  "note": "English description",
  "isRecurring": boolean
}\`;

        const template = config.parserPromptTemplate.trim() || defaultTemplate;
        const prompt = renderPromptTemplate(template, { input: transcript });

        return await callGeminiWithRotation(userId, config.parserModel, async (model) => {
            const result = await model.generateContent(prompt);
            let text = result.response.text().replace(/```json/g, '').replace(/```/g, '').trim();
            return JSON.parse(text);
        }, { responseMimeType: 'application/json' });
    } catch (error) {
        console.warn('AI Parsing failed, returning empty:', error);
        return {};
    }
}

export async function scanReceipt(userId: string, file: File): Promise<any> {
    try {
        const imagePart = await fileToGenerativePart(file);
        const config = await getAiConfig();
        return await callGeminiWithRotation(userId, config.parserModel, async (model) => {
            const prompt = \`Analyze receipt. Return ONLY JSON: {"amount":number, "category":"string", "date":"string", "note":"string"}\`;
            const result = await model.generateContent([prompt, imagePart]);
            let text = result.response.text().replace(/```json/g, '').replace(/```/g, '').trim();
            return { ...JSON.parse(text), type: 'expense' };
        }, { responseMimeType: 'application/json' });
    } catch (error: any) {
        throw new Error(\`Failed to scan receipt: \${error.message}\`);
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
