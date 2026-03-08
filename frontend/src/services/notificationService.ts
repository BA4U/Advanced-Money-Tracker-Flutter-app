import {
    collection,
    addDoc,
    query,
    where,
    orderBy,
    getDocs,
    updateDoc,
    doc,
    limit,
    serverTimestamp,
    Timestamp,
    onSnapshot
} from 'firebase/firestore';
import { db } from '../lib/firebase';

export interface Notification {
    id: string;
    userId: string;
    type: 'invite' | 'system' | 'alert';
    title: string;
    message: string;
    link?: string;
    read: boolean;
    createdAt: number | Timestamp;
}

// Create a notification for a user
export async function createNotification(
    userId: string, // The recipient's User UID (NOT email)
    type: 'invite' | 'system' | 'alert',
    title: string,
    message: string,
    link?: string
): Promise<string> {
    const notificationsRef = collection(db, 'notifications');

    // Check if we can find the user by this ID - in a real app we might want to validate
    // but for now we trust the caller has the correct UID.

    const notification = {
        userId,
        type,
        title,
        message,
        link: link || '', // Avoid undefined in Firestore
        read: false,
        createdAt: serverTimestamp()
    };

    const docRef = await addDoc(notificationsRef, notification);
    return docRef.id;
}

// Get notifications for a user
export async function getUserNotifications(userId: string, limitCount = 20): Promise<Notification[]> {
    const notificationsRef = collection(db, 'notifications');
    const q = query(
        notificationsRef,
        where('userId', '==', userId),
        orderBy('createdAt', 'desc'),
        limit(limitCount)
    );

    const snapshot = await getDocs(q);

    return snapshot.docs.map(doc => {
        const data = doc.data();
        let createdAt = Date.now();

        // Handle Firestore Timestamp
        if (data.createdAt && typeof data.createdAt === 'object' && 'toMillis' in data.createdAt) {
            createdAt = data.createdAt.toMillis();
        } else if (typeof data.createdAt === 'number') {
            createdAt = data.createdAt;
        }

        return {
            id: doc.id,
            ...data,
            createdAt
        } as Notification;
    });
}

// Mark notification as read
export async function markNotificationAsRead(notificationId: string): Promise<void> {
    const notificationRef = doc(db, 'notifications', notificationId);
    await updateDoc(notificationRef, {
        read: true
    });
}

// Mark all notifications as read
export async function markAllNotificationsAsRead(userId: string): Promise<void> {
    const notificationsRef = collection(db, 'notifications');
    const q = query(
        notificationsRef,
        where('userId', '==', userId),
        where('read', '==', false)
    );

    const snapshot = await getDocs(q);

    const batchPromises = snapshot.docs.map(docSnap =>
        updateDoc(doc(db, 'notifications', docSnap.id), { read: true })
    );

    await Promise.all(batchPromises);
}

// Subscribe to unread count (for the bell badge)
export function subscribeToUnreadNotifications(userId: string, callback: (count: number) => void) {
    const notificationsRef = collection(db, 'notifications');
    const q = query(
        notificationsRef,
        where('userId', '==', userId),
        where('read', '==', false)
    );

    return onSnapshot(q, (snapshot) => {
        callback(snapshot.size);
    });
}

// Subscribe to notification list (real-time updates)
export function subscribeToUserNotifications(userId: string, callback: (notifications: Notification[]) => void, limitCount = 20) {
    const notificationsRef = collection(db, 'notifications');

    // We remove the orderBy('createdAt', 'desc') here to avoid the need for a composite index
    // Firestore requires an index for queries with where + orderBy.
    // We will sort in-memory instead for now to unblock the user.
    const q = query(
        notificationsRef,
        where('userId', '==', userId),
        limit(limitCount)
    );

    return onSnapshot(q, (snapshot) => {
        const notifications = snapshot.docs.map(doc => {
            const data = doc.data();
            let createdAt = Date.now();

            if (data.createdAt && typeof data.createdAt === 'object' && 'toMillis' in data.createdAt) {
                createdAt = data.createdAt.toMillis();
            } else if (typeof data.createdAt === 'number') {
                createdAt = data.createdAt;
            }

            return {
                id: doc.id,
                ...data,
                createdAt
            } as Notification;
        });

        // Sort in memory by createdAt desc
        const sortedNotifications = [...notifications].sort((a, b) => (b.createdAt as number) - (a.createdAt as number));

        callback(sortedNotifications);
    }, (error) => {
        console.error("Error subscribing to notifications:", error);
    });
}

// Send a global notification to all registered users
export async function sendGlobalNotification(
    title: string,
    message: string,
    type: 'invite' | 'system' | 'alert' = 'system',
    link?: string
): Promise<void> {
    const usersRef = collection(db, 'users');
    const usersSnap = await getDocs(usersRef);

    // Send to all users concurrently
    const batchPromises = usersSnap.docs.map(userDoc =>
        createNotification(userDoc.id, type, title, message, link)
    );

    await Promise.all(batchPromises);
}
