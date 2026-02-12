import {
    collection,
    query,
    where,
    getDocs,
    addDoc,
    updateDoc,
    doc,
    deleteDoc,
    onSnapshot
} from 'firebase/firestore';
import { db } from '../lib/firebase';
import type { RecurringTransaction, Transaction } from '../types';
import { addTransaction } from './firestore';

const RECURRING_COLLECTION = 'recurring_transactions';

// --- CRUD Operations ---

export async function addRecurringTransaction(userId: string, data: Omit<RecurringTransaction, 'id' | 'userId'>) {
    const docData = { ...data, userId };
    const docRef = await addDoc(collection(db, RECURRING_COLLECTION), docData);
    return { id: docRef.id, ...docData };
}

export async function getRecurringTransactions(userId: string): Promise<RecurringTransaction[]> {
    const q = query(
        collection(db, RECURRING_COLLECTION),
        where('userId', '==', userId)
    );
    const snapshot = await getDocs(q);
    return snapshot.docs.map(doc => ({ id: doc.id, ...doc.data() } as RecurringTransaction));
}

export async function updateRecurringTransaction(id: string, updates: Partial<RecurringTransaction>) {
    const docRef = doc(db, RECURRING_COLLECTION, id);
    // Use type assertion for firestore update compatibility without using any for the whole object
    await updateDoc(docRef, updates as Record<string, unknown>);
}

export async function deleteRecurringTransaction(id: string) {
    const docRef = doc(db, RECURRING_COLLECTION, id);
    await deleteDoc(docRef);
}

export function subscribeToRecurringTransactions(
    userId: string,
    callback: (recurring: RecurringTransaction[]) => void
): () => void {
    const q = query(
        collection(db, RECURRING_COLLECTION),
        where('userId', '==', userId)
    );

    return onSnapshot(q, (snapshot) => {
        const recurring = snapshot.docs.map(doc => ({
            id: doc.id,
            ...doc.data()
        } as RecurringTransaction));
        callback(recurring);
    }, (error) => {
        console.error("Error subscribing to recurring transactions:", error);
    });
}

// --- Automation Logic ---

export async function checkAndProcessRecurringTransactions(userId: string): Promise<string[]> {
    const processedItems: string[] = [];
    const now = Date.now();

    // Get active recurring rules for THIS user
    const q = query(
        collection(db, RECURRING_COLLECTION),
        where('userId', '==', userId),
        where('active', '==', true)
    );

    const snapshot = await getDocs(q);
    const rules = snapshot.docs.map(doc => ({ id: doc.id, ...doc.data() } as RecurringTransaction));

    for (const rule of rules) {
        // If due date is in the past or today
        if (rule.nextDueDate <= now) {

            // 1. Create the Transaction
            const newTxn: Omit<Transaction, 'id' | 'userId'> = {
                amount: rule.amount,
                category: rule.category,
                type: rule.type,
                categoryType: rule.type === 'income' ? 'need' : 'need', // Default to 'need' for auto-expenses (must match CategoryType)
                note: `(Auto) ${rule.description}`,
                date: rule.nextDueDate // Use the due date as transaction date (even if late)
            };

            await addTransaction(rule.userId, newTxn);
            processedItems.push(`${rule.description} (${rule.amount})`);

            // 2. Calculate Next Due Date
            const nextDate = new Date(rule.nextDueDate);

            switch (rule.frequency) {
                case 'daily':
                    nextDate.setDate(nextDate.getDate() + 1);
                    break;
                case 'weekly':
                    nextDate.setDate(nextDate.getDate() + 7);
                    break;
                case 'monthly':
                    nextDate.setMonth(nextDate.getMonth() + 1);
                    break;
                case 'yearly':
                    nextDate.setFullYear(nextDate.getFullYear() + 1);
                    break;
            }

            // 3. Update the Rule
            await updateRecurringTransaction(rule.id!, {
                nextDueDate: nextDate.getTime(),
                lastProcessed: Date.now()
            });
        }
    }

    return processedItems;
}
