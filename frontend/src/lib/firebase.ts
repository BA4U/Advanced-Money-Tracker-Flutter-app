import { initializeApp } from "firebase/app";
import { getAuth } from "firebase/auth";
import { getFirestore } from "firebase/firestore";
import { getFunctions } from "firebase/functions";
import { getAnalytics } from "firebase/analytics";
import { getMessaging, getToken, onMessage, isSupported } from "firebase/messaging";

const firebaseConfig = {
    apiKey: import.meta.env.VITE_FIREBASE_API_KEY,
    authDomain: import.meta.env.VITE_FIREBASE_AUTH_DOMAIN,
    projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID,
    storageBucket: import.meta.env.VITE_FIREBASE_STORAGE_BUCKET,
    messagingSenderId: import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID,
    appId: import.meta.env.VITE_FIREBASE_APP_ID,
    measurementId: import.meta.env.VITE_FIREBASE_MEASUREMENT_ID
};

const app = initializeApp(firebaseConfig);

export const auth = getAuth(app);
export const db = getFirestore(app);
export const functions = getFunctions(app);
export const analytics = getAnalytics(app);

let messagingInstance: ReturnType<typeof getMessaging> | null = null;
let messagingSupported = false;

export async function initMessaging() {
    if (messagingInstance) return messagingInstance;
    messagingSupported = await isSupported();
    if (!messagingSupported) {
        console.log('[Firebase] Messaging not supported in this browser');
        return null;
    }
    try {
        messagingInstance = getMessaging(app);
        return messagingInstance;
    } catch (e) {
        console.warn('[Firebase] Failed to initialize messaging:', e);
        return null;
    }
}

export async function getFcmToken(vapidKey?: string): Promise<string | null> {
    const messaging = await initMessaging();
    if (!messaging) return null;

    try {
        const permission = await Notification.requestPermission();
        if (permission !== 'granted') {
            console.warn('[Firebase] Notification permission not granted');
            return null;
        }

        const token = await getToken(messaging, {
            vapidKey: vapidKey || import.meta.env.VITE_FIREBASE_VAPID_KEY || '',
        });
        console.log('[Firebase] FCM token obtained:', token.substring(0, 20) + '...');
        return token;
    } catch (e) {
        console.error('[Firebase] Failed to get FCM token:', e);
        return null;
    }
}

export function onForegroundMessage(callback: (payload: any) => void) {
    if (!messagingInstance) return () => {};
    try {
        const unsubscribe = onMessage(messagingInstance, (payload) => {
            console.log('[Firebase] Foreground message received:', payload);
            callback(payload);
        });
        return unsubscribe;
    } catch (e) {
        console.error('[Firebase] Failed to register foreground message handler:', e);
        return () => {};
    }
}

export function isMessagingSupported() {
    return messagingSupported;
}

export default app;
