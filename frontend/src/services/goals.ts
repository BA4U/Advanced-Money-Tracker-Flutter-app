import {
    collection,
    addDoc,
    updateDoc,
    deleteDoc,
    doc,
    query,
    getDocs,
    where,
    onSnapshot
} from 'firebase/firestore';
import { db } from '../lib/firebase';
import type { Goal } from '../types';

const GOALS_COLLECTION = 'goals';

export const addGoal = async (userId: string, goal: Omit<Goal, 'id' | 'userId' | 'createdAt'>) => {
    try {
        const docRef = await addDoc(collection(db, GOALS_COLLECTION), {
            ...goal,
            userId,
            createdAt: Date.now()
        });
        return docRef.id;
    } catch (error) {
        console.error('Error adding goal:', error);
        throw error;
    }
};

export const updateGoal = async (goalId: string, updates: Partial<Goal>) => {
    try {
        const docRef = doc(db, GOALS_COLLECTION, goalId);
        await updateDoc(docRef, updates);
    } catch (error) {
        console.error('Error updating goal:', error);
        throw error;
    }
};

export const deleteGoal = async (goalId: string) => {
    try {
        await deleteDoc(doc(db, GOALS_COLLECTION, goalId));
    } catch (error) {
        console.error('Error deleting goal:', error);
        throw error;
    }
};

export const getGoals = async (userId: string): Promise<Goal[]> => {
    try {
        const q = query(
            collection(db, GOALS_COLLECTION),
            where('userId', '==', userId)
        );

        const snapshot = await getDocs(q);
        const goals = snapshot.docs.map(doc => ({
            id: doc.id,
            ...doc.data()
        } as Goal));

        // Sort client-side to avoid needing a composite index for createdAt
        return goals.sort((a, b) => (b.createdAt || 0) - (a.createdAt || 0));
    } catch (error) {
        console.error('Error fetching goals:', error);
        throw error;
    }
};

export function subscribeToGoals(
    userId: string,
    onNext: (goals: Goal[]) => void,
    onError?: (error: Error) => void
): () => void {
    const q = query(
        collection(db, GOALS_COLLECTION),
        where('userId', '==', userId)
    );

    return onSnapshot(q, (snapshot) => {
        const goals = snapshot.docs.map(doc => ({
            id: doc.id,
            ...doc.data()
        } as Goal));

        // Sort client-side
        goals.sort((a, b) => (b.createdAt || 0) - (a.createdAt || 0));
        onNext(goals);
    }, (error) => {
        console.error("Error subscribing to goals:", error);
        if (onError) onError(error);
    });
}
