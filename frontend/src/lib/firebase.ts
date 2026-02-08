import { initializeApp } from "firebase/app";
import { getAuth } from "firebase/auth";
import { getFirestore } from "firebase/firestore";
// Optional: Add analytics if you want to use it
import { getAnalytics } from "firebase/analytics";

const firebaseConfig = {
    apiKey: "AIzaSyD-ryKAmrdtq-CCpwliWqTJqY4TRmo-R3M",
    authDomain: "advanced-money-tracker.firebaseapp.com",
    projectId: "advanced-money-tracker",
    storageBucket: "advanced-money-tracker.firebasestorage.app",
    messagingSenderId: "707018305287",
    appId: "1:707018305287:web:edcc96148ce31c1adadfa2",
    measurementId: "G-PD82LNM0FP"
};

// Initialize Firebase
const app = initializeApp(firebaseConfig);

// Initialize Services
export const auth = getAuth(app);
export const db = getFirestore(app);
export const analytics = getAnalytics(app);

export default app;
