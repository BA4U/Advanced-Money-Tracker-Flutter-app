export type CategoryTypeLabel = 'need' | 'want' | 'investment' | 'savings' | 'salary' | 'freelance' | 'investment_income' | 'gift' | 'other_income';

export type CategoryType = CategoryTypeLabel;

export type SubscriptionPlan = 'free' | 'pro_monthly' | 'pro_yearly';
export type SubscriptionStatus = 'inactive' | 'trialing' | 'active' | 'past_due' | 'canceled' | 'cancelled' | 'expired';

export interface UserSubscription {
    plan: SubscriptionPlan;
    status: SubscriptionStatus;
    provider?: 'razorpay' | 'manual' | 'none';
    providerCustomerId?: string | null;
    providerSubscriptionId?: string | null;
    currentPeriodStart?: number | null;
    currentPeriodEnd?: number | null;
    cancelAtPeriodEnd?: boolean;
    updatedAt?: number;
}

export interface UserProfile {
    uid: string;
    email: string | null;
    displayName: string | null;
    photoURL: string | null;
    currency: 'USD' | 'EUR' | 'GBP' | 'INR' | 'JPY' | 'AUD' | 'CAD' | 'CNY';
    notificationsEnabled: boolean;
    budgetAlerts: boolean;
    monthlySavingsGoal?: number;
    monthlyEarningGoal?: number;
    preferredVoiceURI?: string;
    language: string;
    createdAt: number;
    streakCount?: number;
    lastStreakUpdate?: number;
    subscription?: UserSubscription;
    tier?: string;
    aiUsageCount?: number;
    aiDailyLimit?: number;
    planExpiresAt?: number;
    smartAdvisor?: boolean;
}

export interface Trip {
    id?: string;
    userId: string;
    name: string;
    budget: number;
    startDate: number;
    endDate: number;
    status: 'active' | 'completed';
    createdAt: number;
    createdBy?: string;
    createdByName?: string;
    createdByRole?: string;
}

export interface Transaction {
    id?: string;
    amount: number;
    category: string;
    categoryType: CategoryTypeLabel;
    date: number;
    note: string;
    type: 'income' | 'expense';
    userId: string;
    tripId?: string | null;
    createdBy?: string;
    createdByName?: string;
    createdByRole?: string;
}

export interface CategoryTypeConfig {
    id?: string;
    name: string;
    color: string;
    transactionType: 'income' | 'expense';
    userId: string;
    createdBy?: string;
    createdByName?: string;
    createdByRole?: string;
}

export interface Category {
    id?: string;
    name: string;
    budgetLimit: number;
    color: string;
    categoryType?: CategoryTypeLabel;
    transactionType?: 'income' | 'expense';
    userId: string;
    createdBy?: string;
    createdByName?: string;
    createdByRole?: string;
    categoryTypeConfig?: CategoryTypeConfig;
}

export interface CategoryTypeBreakdown {
    need: number;
    want: number;
    investment: number;
    savings: number;
    salary: number;
    freelance: number;
    investment_income: number;
    gift: number;
    other_income: number;
}

export interface RecurringTransaction {
    id?: string;
    userId: string;
    amount: number;
    category: string;
    description: string;
    type: 'income' | 'expense';
    frequency: 'daily' | 'weekly' | 'monthly' | 'yearly';
    startDate: number;
    nextDueDate: number;
    active: boolean;
    lastProcessed: number;
    createdBy?: string;
    createdByName?: string;
    createdByRole?: string;
}

export interface Goal {
    id?: string;
    userId: string;
    name: string;
    targetAmount: number;
    targetDate: number;
    createdAt: number;
    currentSaved?: number;
    notes?: string;
    category?: 'general' | 'trip' | 'emergency' | 'purchase';
    createdBy?: string;
    createdByName?: string;
    createdByRole?: string;
}

export interface Loan {
    id?: string;
    userId: string;
    name: string;
    category: 'Housing' | 'Vehicle' | 'Education' | 'Personal' | 'Business' | 'Other';
    totalAmount: number;
    remainingAmount: number;
    emiAmount: number;
    interestRate: number;
    startDate: number;
    endDate: number;
    bankName?: string;
    notes?: string;
    createdAt: number;
    createdBy?: string;
    createdByName?: string;
    createdByRole?: string;
}
