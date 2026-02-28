import { useState } from 'react';
import { useNavigate, Link, useLocation } from 'react-router-dom';
import { useAuth } from '../hooks/useAuth';
import { Card } from '../components/Card';
import { Button } from '../components/Button';
import './Auth.css';

export function Signup() {
    const [email, setEmail] = useState('');
    const [password, setPassword] = useState('');
    const [confirmPass, setConfirmPass] = useState('');
    const [error, setError] = useState('');
    const { signUp } = useAuth();
    const navigate = useNavigate();
    const location = useLocation();

    const from = (location.state as any)?.from?.pathname + (location.state as any)?.from?.search || '/';

    const handleSubmit = async (e: React.FormEvent) => {
        e.preventDefault();
        if (password !== confirmPass) {
            return setError('Passwords do not match');
        }
        if (password.length < 6) {
            return setError('Password must be at least 6 characters');
        }
        try {
            setError('');
            console.log('[Signup] Attempting signup...');
            await signUp(email, password);
            console.log('[Signup] Signup successful, navigating to:', from);
            navigate(from, { replace: true });
        } catch (err: unknown) {
            console.error('[Signup] Error:', err);
            let errorMessage = 'Failed to create an account. ';
            const error = err as { code?: string; message?: string };

            switch (error.code) {
                case 'auth/email-already-in-use':
                    errorMessage += 'This email is already registered.';
                    break;
                case 'auth/invalid-email':
                    errorMessage += 'Invalid email address.';
                    break;
                case 'auth/weak-password':
                    errorMessage += 'Password is too weak.';
                    break;
                case 'auth/operation-not-allowed':
                    errorMessage += 'Email/Password sign-up is not enabled in Firebase Console.';
                    break;
                default:
                    errorMessage += error.message || 'Please try again.';
            }

            setError(errorMessage);
        }
    };

    return (
        <div className="auth-container">
            <Card className="auth-card" variant="glass">
                <div className="auth-logo">
                    <img src="/logo.png" alt="AMT Logo" />
                </div>
                <h2 className="auth-title">Create Account</h2>
                <p className="auth-subtitle">Start your journey to financial freedom.</p>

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
                    <div className="form-group">
                        <label>Confirm Password</label>
                        <input
                            type="password"
                            value={confirmPass}
                            onChange={(e) => setConfirmPass(e.target.value)}
                            required
                            placeholder="••••••••"
                        />
                    </div>

                    <Button type="submit" variant="primary" className="w-full">
                        Sign Up
                    </Button>
                </form>

                <p className="auth-footer">
                    Already have an account? <Link to="/login">Log In</Link>
                </p>
            </Card>
        </div>
    );
}
