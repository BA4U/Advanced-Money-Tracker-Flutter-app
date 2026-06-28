import { useState, useMemo } from 'react';
import { useNavigate, Link, useLocation } from 'react-router-dom';
import { useAuth } from '../hooks/useAuth';
import { Card } from '../components/Card';
import { Button } from '../components/Button';
import './Auth.css';

const EMAIL_REGEX = /^[\w-.]+@([\w-]+\.)+[\w-]{2,4}$/;
const PASSWORD_RULES = {
    minLength: 8,
    maxLength: 128,
    uppercase: /[A-Z]/,
    lowercase: /[a-z]/,
    digit: /\d/,
    special: /[!@#$%^&*(),.?":{}|<>_\-~`[\]\\/;'+=]/
};

function getPasswordStrength(pass: string): { score: number; label: string; color: string } {
    let score = 0;
    if (pass.length >= PASSWORD_RULES.minLength) score++;
    if (PASSWORD_RULES.uppercase.test(pass)) score++;
    if (PASSWORD_RULES.lowercase.test(pass)) score++;
    if (PASSWORD_RULES.digit.test(pass)) score++;
    if (PASSWORD_RULES.special.test(pass)) score++;
    if (pass.length >= 12) score++;

    if (score <= 2) return { score, label: 'Weak', color: '#EF4444' };
    if (score <= 4) return { score, label: 'Medium', color: '#F59E0B' };
    return { score, label: 'Strong', color: '#10B981' };
}

export function Signup() {
    const [email, setEmail] = useState('');
    const [password, setPassword] = useState('');
    const [confirmPass, setConfirmPass] = useState('');
    const [error, setError] = useState('');
    const [loading, setLoading] = useState(false);
    const [touched, setTouched] = useState({ email: false, password: false, confirm: false });
    const [agreeToTerms, setAgreeToTerms] = useState(false);
    const { signUp } = useAuth();
    const navigate = useNavigate();
    const location = useLocation();

    const from = (location.state as any)?.from?.pathname + (location.state as any)?.from?.search || '/';

    const emailError = useMemo(() => {
        if (!touched.email) return '';
        if (!email) return 'Email is required';
        if (!EMAIL_REGEX.test(email)) return 'Please enter a valid email address';
        return '';
    }, [email, touched.email]);

    const passwordErrors = useMemo(() => {
        if (!touched.password) return [];
        const errors: string[] = [];
        if (!password) errors.push('Password is required');
        else {
            if (password.length < PASSWORD_RULES.minLength) errors.push(`At least ${PASSWORD_RULES.minLength} characters`);
            if (password.length > PASSWORD_RULES.maxLength) errors.push(`Maximum ${PASSWORD_RULES.maxLength} characters`);
            if (!PASSWORD_RULES.uppercase.test(password)) errors.push('One uppercase letter');
            if (!PASSWORD_RULES.lowercase.test(password)) errors.push('One lowercase letter');
            if (!PASSWORD_RULES.digit.test(password)) errors.push('One digit');
            if (!PASSWORD_RULES.special.test(password)) errors.push('One special character');
        }
        return errors;
    }, [password, touched.password]);

    const confirmError = useMemo(() => {
        if (!touched.confirm) return '';
        if (!confirmPass) return 'Please confirm your password';
        if (confirmPass !== password) return 'Passwords do not match';
        return '';
    }, [confirmPass, password, touched.confirm]);

    const strength = useMemo(() => getPasswordStrength(password), [password]);

    const isValid = useMemo(() => {
        return (
            EMAIL_REGEX.test(email) &&
            password.length >= PASSWORD_RULES.minLength &&
            password.length <= PASSWORD_RULES.maxLength &&
            PASSWORD_RULES.uppercase.test(password) &&
            PASSWORD_RULES.lowercase.test(password) &&
            PASSWORD_RULES.digit.test(password) &&
            PASSWORD_RULES.special.test(password) &&
            confirmPass === password
        );
    }, [email, password, confirmPass]);

    const handleSubmit = async (e: React.FormEvent) => {
        e.preventDefault();
        setTouched({ email: true, password: true, confirm: true });

        if (!isValid) return;
        if (password !== confirmPass) {
            return setError('Passwords do not match');
        }

        try {
            setError('');
            setLoading(true);
            console.log('[Signup] Attempting signup...');
            await signUp(email, password);
            console.log('[Signup] Signup successful, navigating to verification...');
            navigate('/verify-email', { replace: true });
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
        } finally {
            setLoading(false);
        }
    };

    const strengthPercent = (strength.score / 6) * 100;

    return (
        <div className="auth-container">
            <Card className="auth-card" variant="glass">
                <div className="auth-logo">
                    <img src="/logo.png" alt="AMT Logo" />
                </div>
                <h2 className="auth-title">Create Account</h2>
                <p className="auth-subtitle">Begin your financial journey</p>

                {error && <div className="auth-error">{error}</div>}

                <form onSubmit={handleSubmit} className="auth-form" noValidate>
                    <div className="form-group">
                        <label>Email</label>
                        <input
                            type="email"
                            value={email}
                            onChange={(e) => setEmail(e.target.value)}
                            onBlur={() => setTouched(prev => ({ ...prev, email: true }))}
                            required
                            placeholder="alex@example.com"
                            className={emailError ? 'input-error' : ''}
                        />
                        {emailError && <span className="field-error">{emailError}</span>}
                    </div>

                    <div className="form-group">
                        <label>Password</label>
                        <input
                            type="password"
                            value={password}
                            onChange={(e) => setPassword(e.target.value)}
                            onBlur={() => setTouched(prev => ({ ...prev, password: true }))}
                            required
                            placeholder="••••••••"
                            className={passwordErrors.length > 0 ? 'input-error' : ''}
                        />
                        {password && (
                            <div className="password-strength">
                                <div className="strength-bar">
                                    <div
                                        className="strength-fill"
                                        style={{
                                            width: `${strengthPercent}%`,
                                            backgroundColor: strength.color,
                                            transition: 'width 0.3s ease'
                                        }}
                                    />
                                </div>
                                <span className="strength-label" style={{ color: strength.color }}>
                                    {strength.label}
                                </span>
                            </div>
                        )}
                        {passwordErrors.length > 0 && (
                            <div className="password-rules">
                                {passwordErrors.map((rule, i) => (
                                    <span key={i} className="field-error">{rule}</span>
                                ))}
                            </div>
                        )}
                    </div>

                    <div className="form-group">
                        <label>Confirm Password</label>
                        <input
                            type="password"
                            value={confirmPass}
                            onChange={(e) => setConfirmPass(e.target.value)}
                            onBlur={() => setTouched(prev => ({ ...prev, confirm: true }))}
                            required
                            placeholder="••••••••"
                            className={confirmError ? 'input-error' : ''}
                        />
                        {confirmError && <span className="field-error">{confirmError}</span>}
                    </div>

                    <label className="terms-checkbox">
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

                    <Button
                        type="submit"
                        variant="primary"
                        className="w-full"
                        disabled={loading || !agreeToTerms}
                    >
                        {loading ? (
                            <span className="btn-loading">
                                <span className="spinner" />
                                Creating Account...
                            </span>
                        ) : (
                            'Sign Up'
                        )}
                    </Button>
                </form>

                <p className="auth-footer">
                    Already have an account? <Link to="/login">Log In</Link>
                </p>
            </Card>
        </div>
    );
}
