import { useState } from 'react';
import { useNavigate, Link, useLocation } from 'react-router-dom';
import { useAuth } from '../hooks/useAuth';
import { Card } from '../components/Card';
import { Button } from '../components/Button';
import { sendPasswordResetEmail } from 'firebase/auth';
import { auth } from '../lib/firebase';
import './Auth.css';

export function Login() {
    const [email, setEmail] = useState('');
    const [password, setPassword] = useState('');
    const [error, setError] = useState('');
    const [resetSent, setResetSent] = useState(false);
    const [agreeToTerms, setAgreeToTerms] = useState(true);
    const { signIn, signInWithGoogle } = useAuth();
    const navigate = useNavigate();
    const location = useLocation();

    const from = (location.state as any)?.from?.pathname + (location.state as any)?.from?.search || '/';

    const handleSubmit = async (e: React.FormEvent) => {
        e.preventDefault();
        try {
            setError('');
            console.log('[Login] Attempting login...');
            await signIn(email, password);
            console.log('[Login] Login successful, navigating to:', from);
            navigate(from, { replace: true });
        } catch (err: unknown) {
            console.error('[Login] Error:', err);
            const errorObj = err as { code?: string; message?: string };
            let errorMessage = 'Failed to login. ';

            switch (errorObj.code) {
                case 'auth/invalid-email':
                    errorMessage += 'Invalid email address.';
                    break;
                case 'auth/user-disabled':
                    errorMessage += 'This account has been disabled.';
                    break;
                case 'auth/user-not-found':
                    errorMessage += 'No account found with this email.';
                    break;
                case 'auth/wrong-password':
                    errorMessage += 'Incorrect password.';
                    break;
                case 'auth/invalid-credential':
                    errorMessage += 'Invalid credentials. Please check your email and password.';
                    break;
                case 'auth/operation-not-allowed':
                    errorMessage += 'Email/Password sign-in is not enabled. Please check Firebase Console.';
                    break;
                default:
                    errorMessage += errorObj.message || 'Please try again.';
            }

            setError(errorMessage);
        }
    };

    const handleGoogle = async () => {
        try {
            setError('');
            console.log('[Login] Attempting Google sign in...');
            await signInWithGoogle();
            console.log('[Login] Google sign in successful, navigating to:', from);
            navigate(from, { replace: true });
        } catch (err: unknown) {
            console.error('[Login] Google error:', err);
            const errorObj = err as { code?: string; message?: string };
            let errorMessage = 'Google Sign In failed. ';

            if (errorObj.code === 'auth/popup-closed-by-user') {
                errorMessage += 'Sign-in popup was closed.';
            } else if (errorObj.code === 'auth/operation-not-allowed') {
                errorMessage += 'Google sign-in is not enabled in Firebase Console.';
            } else {
                errorMessage += errorObj.message || 'Please try again.';
            }

            setError(errorMessage);
        }
    };

    return (
        <div className="auth-container">
            <Card className="auth-card" variant="glass">
                <div className="auth-logo">
                    <img src="/logo_square.png" alt="AMT Logo" />
                </div>
                <h2 className="auth-title">Welcome Back</h2>
                <p className="auth-subtitle">Manage your wealth</p>

                {error && <div className="auth-error">{error}</div>}

                <form onSubmit={handleSubmit} className="auth-form">
                    <div className="form-group">
                        <label>Email</label>
                        <input
                            type="email"
                            value={email}
                            onChange={(e) => setEmail(e.target.value)}
                            required
                            placeholder="alex@example.com"
                        />
                    </div>
                    <div className="form-group">
                        <label>Password</label>
                        <input
                            type="password"
                            value={password}
                            onChange={(e) => setPassword(e.target.value)}
                            required
                            placeholder="••••••••"
                        />
                    </div>

                    <div className="forgot-row">
                        <button
                            type="button"
                            className="forgot-link"
                            onClick={async () => {
                                if (!email) {
                                    setError('Enter your email first');
                                    return;
                                }
                                try {
                                    await sendPasswordResetEmail(auth, email);
                                    setResetSent(true);
                                    setError('');
                                } catch (err: unknown) {
                                    const e = err as { message?: string };
                                    setError(e.message || 'Failed to send reset email');
                                }
                            }}
                        >
                            Forgot Password?
                        </button>
                        {resetSent && <span className="reset-success">Reset email sent!</span>}
                    </div>

                    <label className="terms-checkbox" style={{ marginTop: '0.5rem' }}>
                        <input
                            type="checkbox"
                            checked={agreeToTerms}
                            onChange={(e) => setAgreeToTerms(e.target.checked)}
                        />
                        <span>
                            I agree to the{' '}
                            <a href="https://www.advancedmoneytracker.com/terms/" target="_blank" rel="noopener noreferrer">Terms of Service</a>
                            {' '}and{' '}
                            <a href="https://www.advancedmoneytracker.com/privacy/" target="_blank" rel="noopener noreferrer">Privacy Policy</a>.
                        </span>
                    </label>

                    <Button type="submit" variant="primary" className="w-full" disabled={!agreeToTerms}>
                        Log In
                    </Button>
                </form>

                <div className="auth-divider">or</div>

                <Button onClick={handleGoogle} variant="secondary" className="w-full">
                    Sign in with Google
                </Button>

                <p className="auth-footer">
                    Don't have an account? <Link to="/signup">Sign Up</Link>
                </p>
            </Card>
        </div>
    );
}
