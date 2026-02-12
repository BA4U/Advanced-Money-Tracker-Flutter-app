export type CategoryType = 'need' | 'want' | 'investment' | 'savings';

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
    createdAt: number; // Timestamp
    streakCount?: number;
    lastStreakUpdate?: number; // timestamp
}

export interface Trip {
    id?: string;
    userId: string;
    name: string;
    budget: number;
    startDate: number; // timestamp
    endDate: number; // timestamp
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
    categoryType: CategoryType;
    date: number; // Timestamp with time
    note: string;
    type: 'income' | 'expense';
    userId: string;
    tripId?: string | null; // Link to a trip
    createdBy?: string;
    createdByName?: string;
    createdByRole?: string;
}

export interface Category {
    id?: string;
    name: string;
    budgetLimit: number;
    color: string;
    categoryType?: CategoryType;
    userId: string;
    createdBy?: string;
    createdByName?: string;
    createdByRole?: string;
}

export interface CategoryTypeBreakdown {
    need: number;
    want: number;
    investment: number;
    savings: number;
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
    targetDate: number; // timestamp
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
    startDate: number; // timestamp
    endDate: number; // timestamp
    bankName?: string;
    notes?: string;
    createdAt: number;
    createdBy?: string;
    createdByName?: string;
    createdByRole?: string;
}
