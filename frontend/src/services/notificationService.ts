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
    onSnapshot,
    arrayUnion,
    setDoc
} from 'firebase/firestore';
import { getFunctions, httpsCallable } from 'firebase/functions';
import { db } from '../lib/firebase';
import { getFcmToken, onForegroundMessage, initMessaging } from '../lib/firebase';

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
    userId: string,
    type: 'invite' | 'system' | 'alert',
    title: string,
    message: string,
    link?: string
): Promise<string> {
    const notificationsRef = collection(db, 'notifications');
    const notification = {
        userId,
        type,
        title,
        message,
        link: link || '',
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
        if (data.createdAt && typeof data.createdAt === 'object' && 'toMillis' in data.createdAt) {
            createdAt = data.createdAt.toMillis();
        } else if (typeof data.createdAt === 'number') {
            createdAt = data.createdAt;
        }
        return { id: doc.id, ...data, createdAt } as Notification;
    });
}

// Mark notification as read
export async function markNotificationAsRead(notificationId: string): Promise<void> {
    const notificationRef = doc(db, 'notifications', notificationId);
    await updateDoc(notificationRef, { read: true });
}

// Mark all notifications as read
export async function markAllNotificationsAsRead(userId: string): Promise<void> {
    const notificationsRef = collection(db, 'notifications');
    const q = query(notificationsRef, where('userId', '==', userId), where('read', '==', false));
    const snapshot = await getDocs(q);
    const batchPromises = snapshot.docs.map(docSnap =>
        updateDoc(doc(db, 'notifications', docSnap.id), { read: true })
    );
    await Promise.all(batchPromises);
}

// Subscribe to unread count (for the bell badge)
export function subscribeToUnreadNotifications(userId: string, callback: (count: number) => void) {
    const notificationsRef = collection(db, 'notifications');
    const q = query(notificationsRef, where('userId', '==', userId), where('read', '==', false));
    return onSnapshot(q, (snapshot) => {
        callback(snapshot.size);
    });
}

// Subscribe to notification list (real-time updates)
export function subscribeToUserNotifications(userId: string, callback: (notifications: Notification[]) => void, limitCount = 20) {
    const notificationsRef = collection(db, 'notifications');
    const q = query(notificationsRef, where('userId', '==', userId), limit(limitCount));
    return onSnapshot(q, (snapshot) => {
        const notifications = snapshot.docs.map(doc => {
            const data = doc.data();
            let createdAt = Date.now();
            if (data.createdAt && typeof data.createdAt === 'object' && 'toMillis' in data.createdAt) {
                createdAt = data.createdAt.toMillis();
            } else if (typeof data.createdAt === 'number') {
                createdAt = data.createdAt;
            }
            return { id: doc.id, ...data, createdAt } as Notification;
        });
        const sortedNotifications = [...notifications].sort((a, b) => (b.createdAt as number) - (a.createdAt as number));
        callback(sortedNotifications);
    }, (error) => {
        console.error("Error subscribing to notifications:", error);
    });
}

/** Initialize FCM for the web app and register the token */
export async function initWebFCM(userId: string) {
    const supported = await initMessaging();
    if (!supported) return;

    // Get FCM token
    const token = await getFcmToken();
    if (!token) return;

    // Store token in Firestore under the user's fcmTokens array
    try {
        await setDoc(doc(db, 'users', userId), {
            fcmTokens: arrayUnion(token),
        }, { merge: true });
        console.log('[WebFCM] Token registered in Firestore');
    } catch (e) {
        console.error('[WebFCM] Failed to store token:', e);
    }

    // Set up foreground message handler
    onForegroundMessage((payload) => {
        const notificationTitle = payload.notification?.title || 'New Update';
        const notificationBody = payload.notification?.body || '';
        const notificationLink = payload.data?.route || payload.data?.link || '/';

        // Show a browser notification if the page is in focus
        if (Notification.permission === 'granted') {
            new Notification(notificationTitle, {
                body: notificationBody,
                icon: '/favicon.png',
                data: { route: notificationLink },
            });
        }
    });
}

/** Register a new FCM token and subscribe to user-specific topics */
export async function registerFcmToken(userId: string) {
    await initWebFCM(userId);
}

/** Send a push notification using the Cloud Function */
export async function sendPushNotification(
    userId: string,
    title: string,
    body: string,
    data?: Record<string, string>
): Promise<boolean> {
    try {
        const functions = getFunctions(undefined, 'us-central1');
        const sendFn = httpsCallable(functions, 'sendPushNotification');
        const result = await sendFn({ userId, title, body, data: data || {} });
        return (result.data as any)?.success === true;
    } catch (e) {
        console.error('[sendPushNotification] Error:', e);
        return false;
    }
}

/** Send a notification to all subscribers of a topic */
export async function sendToTopic(
    topic: string,
    title: string,
    body: string,
    data?: Record<string, string>
): Promise<boolean> {
    try {
        const functions = getFunctions(undefined, 'us-central1');
        const sendFn = httpsCallable(functions, 'sendToTopic');
        const result = await sendFn({ topic, title, body, data: data || {} });
        return (result.data as any)?.success === true;
    } catch (e) {
        console.error('[sendToTopic] Error:', e);
        return false;
    }
}
