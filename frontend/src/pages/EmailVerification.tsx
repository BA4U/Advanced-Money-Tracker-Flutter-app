import { useState, useEffect, useRef, useCallback } from 'react';
import { useNavigate, Link } from 'react-router-dom';
import { useAuth } from '../hooks/useAuth';
import { reload } from 'firebase/auth';
import { auth } from '../lib/firebase';
import { Card } from '../components/Card';
import { Button } from '../components/Button';
import { Mail, RefreshCw, CheckCircle, ArrowLeft } from 'lucide-react';
import './Auth.css';
import './EmailVerification.css';

const RESEND_COOLDOWN = 30;
const POLL_INTERVAL = 5000;

export function EmailVerification() {
    const { user, sendVerificationEmail } = useAuth();
    const navigate = useNavigate();
    const [status, setStatus] = useState<'sending' | 'sent' | 'verified' | 'error'>('sent');
    const [message, setMessage] = useState('');
    const [cooldown, setCooldown] = useState(RESEND_COOLDOWN);
    const [checking, setChecking] = useState(false);
    const intervalRef = useRef<ReturnType<typeof setInterval> | null>(null);
    const cooldownRef = useRef<ReturnType<typeof setInterval> | null>(null);

    const startCooldown = useCallback(() => {
        setCooldown(RESEND_COOLDOWN);
        cooldownRef.current = setInterval(() => {
            setCooldown(prev => {
                if (prev <= 1) {
                    if (cooldownRef.current) clearInterval(cooldownRef.current);
                    cooldownRef.current = null;
                    return 0;
                }
                return prev - 1;
            });
        }, 1000);
    }, []);

    const checkVerification = useCallback(async () => {
        if (!auth.currentUser) return;
        try {
            await reload(auth.currentUser);
            if (auth.currentUser.emailVerified) {
                setStatus('verified');
                if (intervalRef.current) clearInterval(intervalRef.current);
                if (cooldownRef.current) clearInterval(cooldownRef.current);
                setTimeout(() => navigate('/', { replace: true }), 2000);
            }
        } catch {
            // silent fail
        }
    }, [navigate]);

    useEffect(() => {
        if (!user) {
            navigate('/login', { replace: true });
            return;
        }

        if (user.emailVerified) {
            setStatus('verified');
            setTimeout(() => navigate('/', { replace: true }), 2000);
            return;
        }

        intervalRef.current = setInterval(checkVerification, POLL_INTERVAL);
        startCooldown();

        return () => {
            if (intervalRef.current) clearInterval(intervalRef.current);
            if (cooldownRef.current) clearInterval(cooldownRef.current);
        };
    }, [user, navigate, checkVerification, startCooldown]);

    const handleResend = async () => {
        if (cooldown > 0 || status === 'verified') return;
        try {
            setStatus('sending');
            setMessage('');
            await sendVerificationEmail();
            setStatus('sent');
            setMessage('Verification email resent. Please check your inbox.');
            startCooldown();
        } catch (err: unknown) {
            setStatus('error');
            const error = err as { message?: string };
            setMessage(error.message || 'Failed to resend. Please try again.');
        }
    };

    const handleCheckNow = async () => {
        setChecking(true);
        setMessage('');
        await checkVerification();
        setChecking(false);
        if (status !== 'verified') {
            setMessage('Email not verified yet. Please check your inbox and click the link.');
        }
    };

    if (status === 'verified') {
        return (
            <div className="auth-container">
                <Card className="auth-card verify-card" variant="glass">
                    <div className="verify-icon verified">
                        <CheckCircle size={48} />
                    </div>
                    <h2 className="auth-title">Email Verified!</h2>
                    <p className="verify-text">Your email has been verified successfully. Redirecting you to the app...</p>
                </Card>
            </div>
        );
    }

    return (
        <div className="auth-container">
            <Card className="auth-card verify-card" variant="glass">
                <div className="verify-icon">
                    <Mail size={48} />
                </div>
                <h2 className="auth-title">Verify Your Email</h2>
                <p className="verify-text">
                    We sent a verification email to <strong>{user?.email}</strong>.
                    Please click the link in the email to activate your account.
                </p>

                {message && (
                    <div className={`verify-message ${status === 'error' ? 'error' : 'success'}`}>
                        {message}
                    </div>
                )}

                <div className="verify-actions">
                    <Button
                        variant="primary"
                        className="w-full"
                        onClick={handleCheckNow}
                        disabled={checking}
                    >
                        {checking ? (
                            <span className="btn-loading">
                                <span className="spinner" />
                                Checking...
                            </span>
                        ) : (
                            <span className="btn-content">
                                <RefreshCw size={18} />
                                I've Verified My Email
                            </span>
                        )}
                    </Button>

                    <Button
                        variant="secondary"
                        className="w-full"
                        onClick={handleResend}
                        disabled={cooldown > 0 || status === 'sending'}
                    >
                        {status === 'sending' ? (
                            <span className="btn-loading">
                                <span className="spinner" />
                                Sending...
                            </span>
                        ) : (
                            <span className="btn-content">
                                <Mail size={18} />
                                {cooldown > 0 ? `Resend in ${cooldown}s` : 'Resend Email'}
                            </span>
                        )}
                    </Button>
                </div>

                <div className="verify-footer">
                    <Link to="/login" className="verify-back-link">
                        <ArrowLeft size={16} />
                        Back to Login
                    </Link>
                </div>
            </Card>
        </div>
    );
}
