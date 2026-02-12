import { useEffect, useState } from 'react';
import type { ReactNode } from 'react';
import {
    signInWithEmailAndPassword,
    createUserWithEmailAndPassword,
    signOut,
    onAuthStateChanged,
    GoogleAuthProvider,
    signInWithPopup
} from 'firebase/auth';
import { FirebaseError } from 'firebase/app';
import type { User } from 'firebase/auth';
import { auth } from '../lib/firebase';
import { AuthContext } from './AuthContextInstance';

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
        } catch (error: unknown) {
            if (error instanceof FirebaseError) {
                console.error('[Auth] Sign in failed:', error.code, error.message);
            } else {
                console.error('[Auth] Sign in failed:', error);
            }
            throw error;
        }
    };

    const signUp = async (email: string, pass: string) => {
        try {
            console.log('[Auth] Attempting sign up with email:', email);
            await createUserWithEmailAndPassword(auth, email, pass);
            console.log('[Auth] Sign up successful');
        } catch (error: unknown) {
            if (error instanceof FirebaseError) {
                console.error('[Auth] Sign up failed:', error.code, error.message);
            } else {
                console.error('[Auth] Sign up failed:', error);
            }
            throw error;
        }
    };

    const logOut = async () => {
        try {
            console.log('[Auth] Attempting logout');
            await signOut(auth);
            console.log('[Auth] Logout successful');
        } catch (error: unknown) {
            if (error instanceof FirebaseError) {
                console.error('[Auth] Logout failed:', error.code, error.message);
            } else {
                console.error('[Auth] Logout failed:', error);
            }
            throw error;
        }
    };

    const signInWithGoogle = async () => {
        try {
            console.log('[Auth] Attempting Google sign in');
            const provider = new GoogleAuthProvider();
            const result = await signInWithPopup(auth, provider);
            console.log('[Auth] Google sign in successful, user:', result.user.email);
        } catch (error: unknown) {
            if (error instanceof FirebaseError) {
                console.error('[Auth] Google sign in failed:', error.code, error.message);
            } else {
                console.error('[Auth] Google sign in failed:', error);
            }
            throw error;
        }
    };

    return (
        <AuthContext.Provider value={{ user, loading, signIn, signUp, logOut, signInWithGoogle }}>
            {!loading && children}
        </AuthContext.Provider>
    );
}
