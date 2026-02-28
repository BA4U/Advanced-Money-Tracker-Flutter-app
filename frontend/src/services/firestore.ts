import {
    collection,
    doc,
    addDoc,
    updateDoc,
    deleteDoc,
    getDocs,
    getDoc,
    query,
    where,
    onSnapshot,
    type Unsubscribe,
    setDoc
} from 'firebase/firestore';
import { db } from '../lib/firebase';
import type { Transaction, Category, CategoryTypeConfig, CategoryTypeLabel, UserProfile, CategoryTypeBreakdown, Trip, RecurringTransaction, Loan } from '../types';

const USERS_COLLECTION = 'users';

// ==================== USERS ====================

export const CURRENCY_SYMBOLS: Record<string, string> = {
    'USD': '$',
    'EUR': '€',
    'GBP': '£',
    'INR': '₹'
};

export function getCurrencySymbol(currencyCode: string): string {
    return CURRENCY_SYMBOLS[currencyCode] || currencyCode;
}

export async function createUserProfile(userId: string, email: string, displayName?: string) {
    const userRef = doc(db, USERS_COLLECTION, userId);
    const userProfile: UserProfile = {
        uid: userId,
        email,
        displayName: displayName || null,
        photoURL: null,
        currency: 'INR', // Default currency - Indian Rupees
        notificationsEnabled: true,
        budgetAlerts: true,
        monthlySavingsGoal: 0,
        monthlyEarningGoal: 0,
        preferredVoiceURI: '',
        language: 'en',
        createdAt: Date.now()
    };
    await setDoc(userRef, userProfile);
    return userProfile;
}

export async function updateUserProfile(userId: string, updates: Partial<UserProfile>) {
    const userRef = doc(db, USERS_COLLECTION, userId);
    await setDoc(userRef, updates, { merge: true });
}

export async function getUserProfile(userId: string): Promise<UserProfile | null> {
    const userRef = doc(db, USERS_COLLECTION, userId);
    const userSnap = await getDoc(userRef);
    if (userSnap.exists()) {
        const data = userSnap.data();
        return {
            ...data,
            currency: data.currency || 'INR' // fallback to INR if not set
        } as UserProfile;
    }
    return null;
}

export function subscribeToUserProfile(
    userId: string,
    onNext: (profile: UserProfile) => void,
    onError?: (error: Error) => void
): Unsubscribe {
    const userRef = doc(db, USERS_COLLECTION, userId);
    return onSnapshot(userRef, (doc) => {
        if (doc.exists()) {
            const data = doc.data();
            onNext({
                ...data,
                currency: data.currency || 'INR'
            } as UserProfile);
        }
    }, (error) => {
        console.error("Error subscribing to user profile:", error);
        if (onError) onError(error as Error);
    });
}

// ==================== TRANSACTIONS ====================

export async function addTransaction(
    userId: string,
    transaction: Omit<Transaction, 'id' | 'userId'>
) {
    const txnData = {
        ...transaction,
        userId,
        date: transaction.date || Date.now()
    };
    const docRef = await addDoc(collection(db, 'transactions'), txnData);
    return { id: docRef.id, ...txnData };
}

export async function updateTransaction(transactionId: string, updates: Partial<Transaction>) {
    const txnRef = doc(db, 'transactions', transactionId);
    await updateDoc(txnRef, updates);
}

export async function deleteTransaction(transactionId: string) {
    const txnRef = doc(db, 'transactions', transactionId);
    await deleteDoc(txnRef);
}

export async function getTransactions(userId: string): Promise<Transaction[]> {
    const q = query(
        collection(db, 'transactions'),
        where('userId', '==', userId)
    );
    const snapshot = await getDocs(q);
    const transactions = snapshot.docs.map(doc => ({ id: doc.id, ...doc.data() } as Transaction));
    return transactions.sort((a, b) => {
        // Sort descending by date
        const dateA = typeof a.date === 'number' ? a.date : new Date(a.date).getTime();
        const dateB = typeof b.date === 'number' ? b.date : new Date(b.date).getTime();
        return dateB - dateA;
    });
}

export function subscribeToTransactions(
    userId: string,
    callback: (transactions: Transaction[]) => void
): Unsubscribe {
    const q = query(
        collection(db, 'transactions'),
        where('userId', '==', userId)
    );

    return onSnapshot(q, (snapshot) => {
        const transactions = snapshot.docs.map(doc => ({
            id: doc.id,
            ...doc.data()
        } as Transaction));

        // Sort client-side to avoid needing a composite index
        transactions.sort((a, b) => {
            const dateA = typeof a.date === 'number' ? a.date : new Date(a.date).getTime();
            const dateB = typeof b.date === 'number' ? b.date : new Date(b.date).getTime();
            return dateB - dateA;
        });

        callback(transactions);
    }, (error) => {
        console.error("Error subscribing to transactions:", error);
    });
}

// ==================== CATEGORIES ====================

export async function addCategory(
    userId: string,
    category: Omit<Category, 'id' | 'userId'>
) {
    const catData = {
        ...category,
        userId
    };
    const docRef = await addDoc(collection(db, 'categories'), catData);
    return { id: docRef.id, ...catData };
}

export async function updateCategory(categoryId: string, updates: Partial<Category>) {
    const catRef = doc(db, 'categories', categoryId);
    await updateDoc(catRef, updates);
}

export async function deleteCategory(categoryId: string) {
    const catRef = doc(db, 'categories', categoryId);
    await deleteDoc(catRef);
}

export async function getCategories(userId: string): Promise<Category[]> {
    const q = query(
        collection(db, 'categories'),
        where('userId', '==', userId)
    );
    const snapshot = await getDocs(q);
    return snapshot.docs.map(doc => ({ id: doc.id, ...doc.data() } as Category));
}

export function subscribeToCategories(
    userId: string,
    callback: (categories: Category[]) => void
): Unsubscribe {
    const q = query(
        collection(db, 'categories'),
        where('userId', '==', userId)
    );

    return onSnapshot(q, (snapshot) => {
        const categories = snapshot.docs.map(doc => ({
            id: doc.id,
            ...doc.data()
        } as Category));
        callback(categories);
    });
}

// ==================== CATEGORY TYPES (Customizable) ====================

const DEFAULT_CATEGORY_TYPES: Omit<CategoryTypeConfig, 'userId'>[] = [
    { name: 'Need', color: '#EF4444', transactionType: 'expense' },
    { name: 'Want', color: '#F59E0B', transactionType: 'expense' },
    { name: 'Savings', color: '#3B82F6', transactionType: 'expense' },
    { name: 'Investment', color: '#10B981', transactionType: 'expense' },
    { name: 'Salary', color: '#10B981', transactionType: 'income' },
    { name: 'Freelance', color: '#8B5CF6', transactionType: 'income' },
    { name: 'Other', color: '#64748B', transactionType: 'income' },
];

export async function initializeCategoryTypes(userId: string) {
    const existingTypes = await getCategoryTypes(userId);
    if (existingTypes.length === 0) {
        for (const type of DEFAULT_CATEGORY_TYPES) {
            await addCategoryType(userId, type);
        }
    }
}

export async function addCategoryType(
    userId: string,
    categoryType: Omit<CategoryTypeConfig, 'id' | 'userId'> & { type?: CategoryTypeLabel }
) {
    const catTypeData = {
        ...categoryType,
        userId
    };
    const docRef = await addDoc(collection(db, 'categoryTypes'), catTypeData);
    return { id: docRef.id, ...catTypeData };
}

export async function updateCategoryType(categoryTypeId: string, updates: Partial<CategoryTypeConfig & { type: CategoryTypeLabel }>) {
    const catTypeRef = doc(db, 'categoryTypes', categoryTypeId);
    await updateDoc(catTypeRef, updates);
}

export async function deleteCategoryType(categoryTypeId: string) {
    const catTypeRef = doc(db, 'categoryTypes', categoryTypeId);
    await deleteDoc(catTypeRef);
}

export async function getCategoryTypes(userId: string): Promise<CategoryTypeConfig[]> {
    const q = query(
        collection(db, 'categoryTypes'),
        where('userId', '==', userId)
    );
    const snapshot = await getDocs(q);
    return snapshot.docs.map(doc => ({ id: doc.id, ...doc.data() } as CategoryTypeConfig));
}

export function subscribeToCategoryTypes(
    userId: string,
    callback: (categoryTypes: CategoryTypeConfig[]) => void
): Unsubscribe {
    const q = query(
        collection(db, 'categoryTypes'),
        where('userId', '==', userId)
    );

    return onSnapshot(q, (snapshot) => {
        const categoryTypes = snapshot.docs.map(doc => ({
            id: doc.id,
            ...doc.data()
        } as CategoryTypeConfig));
        callback(categoryTypes);
    });
}

// ==================== TRIPS ====================

export async function addTrip(
    userId: string,
    trip: Omit<Trip, 'id' | 'userId'>
) {
    const tripData = {
        ...trip,
        userId,
        createdAt: Date.now()
    };
    const docRef = await addDoc(collection(db, 'trips'), tripData);
    return { id: docRef.id, ...tripData };
}

export async function updateTrip(tripId: string, updates: Partial<Trip>) {
    const tripRef = doc(db, 'trips', tripId);
    await updateDoc(tripRef, updates);
}

export async function deleteTrip(tripId: string) {
    const tripRef = doc(db, 'trips', tripId);
    await deleteDoc(tripRef);
}

export async function getTrips(userId: string): Promise<Trip[]> {
    const q = query(
        collection(db, 'trips'),
        where('userId', '==', userId)
    );
    const snapshot = await getDocs(q);
    return snapshot.docs.map(doc => ({ id: doc.id, ...doc.data() } as Trip));
}

export function subscribeToTrips(
    userId: string,
    callback: (trips: Trip[]) => void
): Unsubscribe {
    const q = query(
        collection(db, 'trips'),
        where('userId', '==', userId)
    );

    return onSnapshot(q, (snapshot) => {
        const trips = snapshot.docs.map(doc => ({
            id: doc.id,
            ...doc.data()
        } as Trip));
        // Sort by start date descending
        trips.sort((a, b) => b.startDate - a.startDate);
        callback(trips);
    });
}

// Get transactions for a specific trip
export async function getTripTransactions(userId: string, tripId: string): Promise<Transaction[]> {
    const q = query(
        collection(db, 'transactions'),
        where('userId', '==', userId),
        where('tripId', '==', tripId)
    );
    const snapshot = await getDocs(q);
    const transactions = snapshot.docs.map(doc => ({ id: doc.id, ...doc.data() } as Transaction));
    return transactions.sort((a, b) => b.date - a.date);
}

// ==================== LOANS ====================

export async function addLoan(
    userId: string,
    loan: Omit<Loan, 'id' | 'userId'>
) {
    const loanData = {
        ...loan,
        userId,
        createdAt: Date.now()
    };
    const docRef = await addDoc(collection(db, 'loans'), loanData);
    return { id: docRef.id, ...loanData };
}

export async function updateLoan(loanId: string, updates: Partial<Loan>) {
    const loanRef = doc(db, 'loans', loanId);
    await updateDoc(loanRef, updates);
}

export async function deleteLoan(loanId: string) {
    const loanRef = doc(db, 'loans', loanId);
    await deleteDoc(loanRef);
}

export async function getLoans(userId: string): Promise<Loan[]> {
    const q = query(
        collection(db, 'loans'),
        where('userId', '==', userId)
    );
    const snapshot = await getDocs(q);
    return snapshot.docs.map(doc => ({ id: doc.id, ...doc.data() } as Loan));
}

export function subscribeToLoans(
    userId: string,
    callback: (loans: Loan[]) => void
): Unsubscribe {
    const q = query(
        collection(db, 'loans'),
        where('userId', '==', userId)
    );

    return onSnapshot(q, (snapshot) => {
        const loans = snapshot.docs.map(doc => ({
            id: doc.id,
            ...doc.data()
        } as Loan));
        // Sort by start date descending
        loans.sort((a, b) => b.startDate - a.startDate);
        callback(loans);
    });
}

// ==================== HELPERS ====================

export function calculateBalance(transactions: Transaction[]): { income: number; expense: number; total: number } {
    let totalIncome = 0;
    let totalExpense = 0;

    transactions.forEach(txn => {
        if (txn.type === 'income') {
            totalIncome += txn.amount;
        } else {
            totalExpense += txn.amount;
        }
    });

    return {
        income: totalIncome,
        expense: totalExpense,
        total: totalIncome - totalExpense,
    };
}

// Get spending breakdown by category type
export function getCategoryTypeBreakdown(transactions: Transaction[]): CategoryTypeBreakdown {
    const breakdown: CategoryTypeBreakdown = {
        need: 0,
        want: 0,
        investment: 0,
        savings: 0,
        salary: 0,
        freelance: 0,
        investment_income: 0,
        gift: 0,
        other_income: 0,
    };

    transactions
        .filter(t => t.type === 'expense')
        .forEach(t => {
            const categoryType = t.categoryType as CategoryTypeLabel || 'need'; // Default to 'need'
            if (categoryType in breakdown) {
                breakdown[categoryType as keyof CategoryTypeBreakdown] += t.amount;
            }
        });

    transactions
        .filter(t => t.type === 'income')
        .forEach(t => {
            const categoryType = t.categoryType as CategoryTypeLabel || 'salary'; // Default to 'salary'
            if (categoryType in breakdown) {
                breakdown[categoryType as keyof CategoryTypeBreakdown] += t.amount;
            }
        });

    return breakdown;
}

// Get transactions within a time range
export function getTransactionsInRange(
    transactions: Transaction[],
    startDate: Date,
    endDate: Date
): Transaction[] {
    const startTime = startDate.getTime();
    const endTime = endDate.getTime();

    return transactions.filter(t => {
        const txnTime = typeof t.date === 'number' ? t.date : new Date(t.date).getTime();
        return txnTime >= startTime && txnTime <= endTime;
    });
}

// Get this week's transactions
export function getThisWeekTransactions(transactions: Transaction[]): Transaction[] {
    const now = new Date();
    const startOfWeek = new Date(now);
    startOfWeek.setDate(now.getDate() - now.getDay()); // Sunday
    startOfWeek.setHours(0, 0, 0, 0);

    const endOfWeek = new Date(startOfWeek);
    endOfWeek.setDate(startOfWeek.getDate() + 7);

    return getTransactionsInRange(transactions, startOfWeek, endOfWeek);
}

// Get this month's transactions
export function getThisMonthTransactions(transactions: Transaction[]): Transaction[] {
    const now = new Date();
    const startOfMonth = new Date(now.getFullYear(), now.getMonth(), 1);
    const endOfMonth = new Date(now.getFullYear(), now.getMonth() + 1, 0, 23, 59, 59);

    return getTransactionsInRange(transactions, startOfMonth, endOfMonth);
}

// --- Forecasting Helpers ---

export function getAverageDailySpending(transactions: Transaction[], days: number = 30): number {
    const now = Date.now();
    const startTime = now - (days * 24 * 60 * 60 * 1000);

    const relevantExpenses = transactions.filter(t =>
        t.type === 'expense' &&
        (typeof t.date === 'number' ? t.date : new Date(t.date).getTime()) >= startTime
    );

    if (relevantExpenses.length === 0) return 0;

    const totalSpent = relevantExpenses.reduce((sum, t) => sum + t.amount, 0);
    return totalSpent / days;
}

export function getProjectedEOMBalance(
    currentBalance: number,
    transactions: Transaction[],
    recurringTransactions: RecurringTransaction[]
): { projectedBalance: number; projectedSavings: number; daysRemaining: number } {
    const now = new Date();
    const endOfMonth = new Date(now.getFullYear(), now.getMonth() + 1, 0, 23, 59, 59);
    const daysRemaining = Math.max(0, endOfMonth.getDate() - now.getDate());

    // 1. Calculate average daily spend from last 30 days
    const avgDailySpend = getAverageDailySpending(transactions, 30);

    // 2. Projected variable expenses
    const projectedVariableExpenses = avgDailySpend * daysRemaining;

    // 3. Upcoming fixed expenses (recurring)
    const upcomingRecurringExpenses = recurringTransactions
        .filter(r => r.type === 'expense' && r.active && r.nextDueDate <= endOfMonth.getTime())
        .reduce((sum, r) => sum + r.amount, 0);

    // 4. Upcoming fixed income
    const upcomingRecurringIncome = recurringTransactions
        .filter(r => r.type === 'income' && r.active && r.nextDueDate <= endOfMonth.getTime())
        .reduce((sum, r) => sum + r.amount, 0);

    const projectedBalance = currentBalance + upcomingRecurringIncome - upcomingRecurringExpenses - projectedVariableExpenses;

    // Projected savings for THIS month specifically
    const thisMonthTransactions = getThisMonthTransactions(transactions);
    const thisMonthBalance = calculateBalance(thisMonthTransactions);
    const projectedSavings = (thisMonthBalance.income + upcomingRecurringIncome) - (thisMonthBalance.expense + upcomingRecurringExpenses + projectedVariableExpenses);

    return { projectedBalance, projectedSavings, daysRemaining };
}

// --- Gamification Helpers ---

export function calculateNoSpendStreak(transactions: Transaction[]): number {
    const expenses = transactions.filter(t => t.type === 'expense');
    if (expenses.length === 0) return 0;

    const today = new Date();
    today.setHours(0, 0, 0, 0);
    const oneDay = 24 * 60 * 60 * 1000;

    // Map expenses to dates (midnight timestamps)
    const expenseDates = new Set(
        expenses.map(t => {
            const d = new Date(t.date);
            d.setHours(0, 0, 0, 0);
            return d.getTime();
        })
    );

    // If spent money today, streak is 0
    if (expenseDates.has(today.getTime())) {
        return 0;
    }

    let streak = 0;
    const checkDate = new Date(today);

    // Count today (if no spend) + consecutive days backwards
    // We already checked today above, so we can start counting

    // Actually common streak logic: if today isn't over, streak includes today so far.
    // If I didn't spend today and didn't spend yesterday -> 2 days.

    while (true) {
        if (!expenseDates.has(checkDate.getTime())) {
            streak++;
            checkDate.setTime(checkDate.getTime() - oneDay);
        } else {
            break;
        }

        // Safety: only go back as far as the earliest transaction
        const earliestTxnDate = Math.min(...expenses.map(t => typeof t.date === 'number' ? t.date : new Date(t.date).getTime()));
        if (checkDate.getTime() < new Date(earliestTxnDate).setHours(0, 0, 0, 0)) {
            break;
        }

        if (streak > 365) break; // Maximum 1 year streak
    }

    return streak;
}
