import { createContext, useContext, useEffect, useState } from 'react';
import type { ReactNode } from 'react';
import {
    signInWithEmailAndPassword,
    createUserWithEmailAndPassword,
    signOut,
    onAuthStateChanged,
    GoogleAuthProvider,
    signInWithPopup
} from 'firebase/auth';
import type { User } from 'firebase/auth';
import { auth } from '../lib/firebase';

interface AuthContextType {
    user: User | null;
    loading: boolean;
    signIn: (email: string, pass: string) => Promise<void>;
    signUp: (email: string, pass: string) => Promise<void>;
    logOut: () => Promise<void>;
    signInWithGoogle: () => Promise<void>;
}

const AuthContext = createContext<AuthContextType | null>(null);

export function AuthProvider({ children }: { children: ReactNode }) {
    const [user, setUser] = useState<User | null>(null);
    const [loading, setLoading] = useState(true);

    useEffect(() => {
        const unsubscribe = onAuthStateChanged(auth, (currentUser) => {
            setUser(currentUser);
            setLoading(false);
        });
        return unsubscribe;
    }, []);

    const signIn = async (email: string, pass: string) => {
        try {
            console.log('[Auth] Attempting sign in with email:', email);
            await signInWithEmailAndPassword(auth, email, pass);
            console.log('[Auth] Sign in successful');
        } catch (error: any) {
            console.error('[Auth] Sign in failed:', error.code, error.message);
            throw error;
        }
    };

    const signUp = async (email: string, pass: string) => {
        try {
            console.log('[Auth] Attempting sign up with email:', email);
            await createUserWithEmailAndPassword(auth, email, pass);
            console.log('[Auth] Sign up successful');
        } catch (error: any) {
            console.error('[Auth] Sign up failed:', error.code, error.message);
            throw error;
        }
    };

    const logOut = async () => {
        try {
            console.log('[Auth] Attempting logout');
            await signOut(auth);
            console.log('[Auth] Logout successful');
        } catch (error: any) {
            console.error('[Auth] Logout failed:', error.code, error.message);
            throw error;
        }
    };

    const signInWithGoogle = async () => {
        try {
            console.log('[Auth] Attempting Google sign in');
            const provider = new GoogleAuthProvider();
            const result = await signInWithPopup(auth, provider);
            console.log('[Auth] Google sign in successful, user:', result.user.email);
        } catch (error: any) {
            console.error('[Auth] Google sign in failed:', error.code, error.message);
            throw error;
        }
    };

    return (
        <AuthContext.Provider value={{ user, loading, signIn, signUp, logOut, signInWithGoogle }}>
            {!loading && children}
        </AuthContext.Provider>
    );
}

export const useAuth = () => {
    const context = useContext(AuthContext);
    if (!context) throw new Error('useAuth must be used within an AuthProvider');
    return context;
};
