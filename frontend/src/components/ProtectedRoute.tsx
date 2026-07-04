import { Navigate, useLocation } from 'react-router-dom';
import { useAuth } from '../hooks/useAuth';
import type { ReactNode } from 'react';

export function ProtectedRoute({ children }: { children: ReactNode }) {
    const { user, loading } = useAuth();
    const location = useLocation();

    if (loading) {
        return (
            <div style={{
                height: '100vh',
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                justifyContent: 'center',
                gap: 24,
                background: 'var(--color-bg-deep)',
            }}>
                <img src="/logo.png" alt="AMT Logo" style={{ width: 48, height: 48, borderRadius: 12 }} />
                <div className="spinner" style={{ width: 28, height: 28, border: '3px solid rgba(245,158,11,0.2)', borderTopColor: '#F59E0B', borderRadius: '50%', animation: 'spin 0.8s linear infinite' }} />
                <span style={{ color: '#9CA3AF', fontSize: 14, fontWeight: 500 }}>Loading your dashboard...</span>
                <style>{`@keyframes spin { to { transform: rotate(360deg); } }`}</style>
            </div>
        );
    }

    if (!user) {
        return <Navigate to="/login" state={{ from: location }} replace />;
    }

    if (!user.emailVerified && !user.isAnonymous) {
        return <Navigate to="/verify-email" replace />;
    }

    return <>{children}</>;
}
