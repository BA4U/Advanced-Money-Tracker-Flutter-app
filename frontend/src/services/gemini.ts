import { GoogleGenerativeAI } from '@google/generative-ai';
import type { Transaction, Goal, RecurringTransaction, Loan } from '../types';

const API_KEY = import.meta.env.VITE_GEMINI_API_KEY;

if (API_KEY) {
    console.log('Gemini API key found:', API_KEY.substring(0, 5) + '...');
} else {
    console.warn('Gemini API key not found. AI features will use mock responses.');
}

const genAI = API_KEY ? new GoogleGenerativeAI(API_KEY) : null;

// Helper to get advice with a specific model
async function generateAdvice(modelName: string, prompt: string): Promise<string> {
    if (!genAI) throw new Error("Gemini AI not initialized");
    const model = genAI.getGenerativeModel({ model: modelName });
    const result = await model.generateContent(prompt);
    const response = await result.response;
    return response.text();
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
    if (!genAI) {
        return getMockResponse(userMessage, balance, transactions, currencySymbol);
    }

    try {
        // Build prompt once
        const context = buildFinancialContext(transactions, balance, goals, recurring, currencySymbol, loans);
        const languageName = language === 'hi' ? 'Hindi' : 'English';
        const prompt = `You are a friendly, concise AI financial coach. The user's currency is ${currencySymbol}.
        
IMPORTANT: You MUST respond in ${languageName}.

User's Financial Data:
${context}

User Question: ${userMessage}

Analyze the data and provide advice in this structured format using Markdown:
## 📊 Analysis
Brief analysis (max 2 sentences).

## 🎯 Priorities
1-2 specific focus areas.

## ✅ Do / ❌ Don't
- **Do**: [Actionable tip]
- **Don't**: [Specific warning]

Keep it encouraging but VERY concise (under 200 words). Respond entirely in ${languageName}.`;

        // Database of models to try in order of preference
        // API key supports Gemini 2.0 models
        const models = ['gemini-2.0-flash', 'gemini-2.0-flash-lite', 'gemini-2.5-flash'];
        const errors: string[] = [];

        for (const modelName of models) {
            try {
                return await generateAdvice(modelName, prompt);
            } catch (error: unknown) {
                console.warn(`Gemini API error with model ${modelName}:`, error);
                errors.push(`${modelName}: ${error instanceof Error ? error.message : String(error)}`);
            }
        }

        // If we get here, all models failed
        throw new Error(`All models failed. Details:\n${errors.join('\n')}`);

    } catch (error: unknown) {
        console.error('Final Gemini API error:', error);
        // Debugging: Return the actual error to the user to pinpoint the issue
        const errorMessage = error instanceof Error ? error.message : String(error);
        return `I encountered an issue processing your request. \n\n**Error Details:**\n${errorMessage}\n\n**Troubleshooting:**\n1. Check your API Key.\n2. Ensure "Generative Language API" is enabled in your Google Cloud Console.\n3. Verify your region supports Gemini 1.5 models.`;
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

function getMockResponse(
    query: string,
    balance: { income: number; expense: number; total: number },
    transactions: Transaction[],
    currencySymbol: string
): string {
    const lowerQuery = query.toLowerCase();

    if (lowerQuery.includes('spending') || lowerQuery.includes('expense')) {
        return `Based on your current data, you've spent ${currencySymbol}${balance.expense.toFixed(2)} so far. Consider setting a budget limit for your top spending categories to control costs.`;
    }

    if (lowerQuery.includes('save') || lowerQuery.includes('saving')) {
        return `Great question! With a current balance of ${currencySymbol}${balance.total.toFixed(2)}, I'd recommend the 50/30/20 rule: 50% for needs, 30% for wants, and 20% for savings.`;
    }

    if (lowerQuery.includes('budget')) {
        return `Let's talk budgeting! You have ${transactions.length} transactions tracked. I recommend categorizing your expenses and setting monthly limits for each category.`;
    }

    return `That's a great question! Based on your ${transactions.length} transactions, I can help you analyze your spending patterns. What specific area would you like to focus on?`;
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
    const result: {
        amount?: number;
        category?: string;
        type?: 'income' | 'expense';
        note?: string;
        date?: string;
        isRecurring?: boolean;
    } = { note: text, type: 'expense' };

    // 1. Extract Amount
    const amountMatch = text.match(/[\d,]+(\.\d{2})?/);
    if (amountMatch) {
        result.amount = parseFloat(amountMatch[0].replace(/,/g, ''));
    }

    // 2. Determine Type
    if (textLower.match(/\b(spent|paid|bought|expense|cost|bill|subscription|rent|lose|lost)\b/)) {
        result.type = 'expense';
    } else if (textLower.match(/\b(earned|income|salary|deposit|received|sold|got|transfer|transferred)\b/)) {
        result.type = 'income';
    }

    // 3. Extract Category (Enhanced keyword matching)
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

    // Default category if not found
    if (!result.category) {
        result.category = result.type === 'income' ? 'Salary' : 'General';
    }

    // Checking for recurring keywords (simple check)
    if (textLower.match(/\b(monthly|every month|subscription|recurring|weekly|daily)\b/)) {
        result.isRecurring = true;
    }

    // Only return if we at least found an amount
    return result.amount ? result : {};
}

export async function parseTransactionNaturalLanguage(
    transcript: string,
    currencySymbol: string
): Promise<{
    amount?: number;
    category?: string;
    type?: 'income' | 'expense';
    note?: string;
    date?: string;
    isRecurring?: boolean;
}> {
    // Try AI First
    if (genAI) {
        try {
            const model = genAI.getGenerativeModel({ model: 'gemini-2.0-flash' });
            const prompt = `
            You are an advanced financial assistant that understands both English and Hinglish (Hindi-English mix). 
            Analyze this user input: "${transcript}"
            Currency context: ${currencySymbol}

            IMPORTANT: This user may use Hinglish or Hindi words mixed with English. Understand the context:
            
            Common Hinglish Terms & Categories:
            - "sabji/sabzi" = vegetables → Food category
            - "doodh" = milk → Food category  
            - "chai/coffee" = tea/coffee → Food category
            - "riksha/auto/ola/uber" = transport → Transport category
            - "bijli bill" = electricity bill → Utilities category
            - "kapde" = clothes → Shopping category
            - "dawa/davai" = medicine → Health category
            - "petrol/diesel" = fuel → Transport category
            - "recharge" = mobile recharge → Utilities category
            - "khana/khaana" = food → Food category
            - "groceries/sabzi mandi" = groceries → Food category
            - "rent/kiraya" = rent → Housing category
            - "maid/kaam wali" = domestic help → Personal category
            - "party/celebration" = entertainment → Entertainment category

            Transaction Type Detection:
            1. EXPENSE indicators: spent, paid, bought, bill, kharch, diya, liya (when spending), kharcha
            2. INCOME indicators: salary, income, received, got, mila, kamaya, pay, bonus

            Category Mapping (choose the most appropriate):
            - Food: groceries, vegetables, fruits, restaurant, cafe, food delivery, sabji, doodh, khana
            - Transport: taxi, auto, petrol, diesel, uber, ola, metro, bus, riksha, parking
            - Housing: rent, kiraya, maintenance, repairs, furniture
            - Utilities: electricity, water, gas, internet, mobile, recharge, wifi, bijli
            - Entertainment: movies, party, celebration, outing, games, streaming
            - Shopping: clothes, shoes, electronics, kapde, gadgets, accessories
            - Health: medicine, doctor, hospital, gym, dawa, davai, checkup
            - Personal: salon, beauty, grooming, gifts, tohfa
            - Education: books, courses, tuition, fees, classes
            - Savings: investment, FD, savings, mutual fund, SIP
            
            Additional Rules:
            1. Extract amount intelligently (e.g., "two hundred" = 200, "paanch sau" = 500)
            2. Infer context from casual speech (e.g., "had coffee" = Food expense)
            3. Set descriptive, clear notes based on what user said
            4. Detect recurring: "monthly", "har mahine", "every month", "subscription"
            5. Be smart about informal inputs like "spent 50 bucks on chai"

            Return ONLY valid JSON (no markdown, no code blocks):
            {
                "amount": number,
                "category": "string (from the list above)",
                "type": "income" | "expense",
                "note": "string (clear description of transaction)",
                "date": "YYYY-MM-DD" (today if not specified),
                "isRecurring": boolean
            }
            `;

            const result = await model.generateContent(prompt);
            let text = result.response.text();

            // Aggressive cleanup
            text = text.replace(/```json/g, '').replace(/```/g, '').trim();
            const startIndex = text.indexOf('{');
            const endIndex = text.lastIndexOf('}');

            if (startIndex !== -1 && endIndex !== -1) {
                text = text.substring(startIndex, endIndex + 1);
            }

            const parsed = JSON.parse(text);
            // Verify we actually got an amount
            if (parsed.amount) return parsed;

        } catch (error) {
            console.warn('AI Parsing failed, switching to local fallback:', error);
            // Fall through to local parser
        }
    } else {
        console.warn('Gemini API not available, using local fallback.');
    }

    // Fallback: Local Regex Parsing
    return parseLocally(transcript);
}

// Helper to convert File to base64 for Gemini
async function fileToGenerativePart(file: File): Promise<{ inlineData: { data: string; mimeType: string } }> {
    return new Promise((resolve, reject) => {
        const reader = new FileReader();
        reader.onloadend = () => {
            const base64Data = (reader.result as string).split(',')[1];
            resolve({
                inlineData: {
                    data: base64Data,
                    mimeType: file.type
                }
            });
        };
        reader.onerror = reject;
        reader.readAsDataURL(file);
    });
}

export async function scanReceipt(file: File): Promise<{
    amount?: number;
    category?: string;
    date?: string;
    note?: string;
    type: 'expense';
}> {
    if (!genAI) {
        throw new Error("AI features are not available. Please check your API key.");
    }

    try {
        const model = genAI.getGenerativeModel({ model: 'gemini-2.0-flash-exp' }); // Better vision model
        const imagePart = await fileToGenerativePart(file);

        const prompt = `You are an expert receipt analyzer. Carefully examine this receipt image and extract transaction details.

IMPORTANT INSTRUCTIONS:
1. **Multiple Items**: If the receipt has multiple items, sum them up for the total amount
2. **Note Field**: List all items purchased in the note field with format: "Item1 (qty), Item2 (qty), Item3 (qty)"
3. **Category Detection**: Analyze item types to determine the best category:
   - Clothing items (shirts, pants, dresses, shoes) → Shopping
   - Groceries (vegetables, fruits, milk, bread) → Food  
   - Restaurant/cafe bills → Food
   - Medicine/pharmacy → Health
   - Fuel/petrol → Transport
   - Electronics/gadgets → Shopping
   - Bills (electricity, water, internet) → Utilities
4. **Date**: Extract receipt date if visible, otherwise use today
5. **Store Info**: Include store/merchant name in the note

Receipt Details to Extract:
- Merchant/Store name
- Individual item names and quantities
- Individual prices (for note details)
- TOTAL amount (this is the main transaction amount - usually at bottom)
- Receipt date
- Tax/fees (include in total)

Return ONLY valid JSON (no markdown, no code blocks):
{
    "amount": number (TOTAL amount paid),
    "category": "Food | Transport | Housing | Utilities | Health | Entertainment | Shopping | Personal | Education",
    "date": "YYYY-MM-DD",
    "note": "Store Name - Item1 (×qty ₹price), Item2 (×qty ₹price), Item3 (×qty ₹price)"
}

Example for a clothing store receipt:
{
    "amount": 354.40,
    "category": "Shopping",
    "date": "2017-08-30",
    "note": "Your Company Name - Women's Tall M (×10), Men's Tall M (×5), Children's S (×10), Men's XL (×5)"
}

CRITICAL: Make sure to extract the FINAL TOTAL amount, not individual item prices. If you cannot read the receipt clearly, return null values.`;

        const result = await model.generateContent([prompt, imagePart]);
        let text = result.response.text();

        // Cleanup JSON
        text = text.replace(/```json/g, '').replace(/```/g, '').trim();
        const startIndex = text.indexOf('{');
        const endIndex = text.lastIndexOf('}');
        if (startIndex !== -1 && endIndex !== -1) {
            text = text.substring(startIndex, endIndex + 1);
        }

        const parsed = JSON.parse(text);

        // Validate we got meaningful data
        if (!parsed.amount || parsed.amount === 0) {
            throw new Error('Could not extract total amount from receipt');
        }

        return {
            ...parsed,
            type: 'expense'
        };
    } catch (error) {
        console.error('Receipt scanning failed:', error);
        throw new Error('Failed to scan receipt. Please ensure the image is clear and try again.');
    }
}
