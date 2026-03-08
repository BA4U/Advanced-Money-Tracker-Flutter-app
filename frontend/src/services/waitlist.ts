import { collection, addDoc, serverTimestamp, query, where, getDocs } from 'firebase/firestore';
import { db } from '../lib/firebase';

const WAITLIST_COLLECTION = 'premium_waitlist';

export async function joinPremiumWaitlist(userId: string, email: string) {
    try {
        // Check if already in waitlist
        const q = query(
            collection(db, WAITLIST_COLLECTION),
            where('userId', '==', userId)
        );
        const snapshot = await getDocs(q);

        if (!snapshot.empty) {
            return { success: true, alreadyJoined: true };
        }

        await addDoc(collection(db, WAITLIST_COLLECTION), {
            userId,
            email,
            joinedAt: serverTimestamp(),
            status: 'interested'
        });

        return { success: true, alreadyJoined: false };
    } catch (error) {
        console.error('Error joining premium waitlist:', error);
        throw error;
    }
}
