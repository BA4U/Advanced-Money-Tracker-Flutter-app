import { Card } from '../components/Card';
import { Button } from '../components/Button';
import { useAuth } from '../contexts/AuthContext';
import { useNavigate } from 'react-router-dom';
import { User, Calendar, LogOut } from 'lucide-react';
import './Profile.css';

export function Profile() {
    const { user, logOut } = useAuth();
    const navigate = useNavigate();

    const handleLogout = async () => {
        await logOut();
        navigate('/login');
    };

    const memberSince = user?.metadata?.creationTime
        ? new Date(user.metadata.creationTime).toLocaleDateString()
        : 'N/A';

    return (
        <div className="profile-page">
            <div className="page-header">
                <h1>Profile</h1>
                <p className="page-subtitle">Your account information</p>
            </div>

            <div className="profile-grid">
                <Card className="profile-card">
                    <div className="profile-avatar">
                        {user?.photoURL ? (
                            <img src={user.photoURL} alt="Profile" />
                        ) : (
                            <User size={48} />
                        )}
                    </div>

                    <h2 className="profile-name">
                        {user?.displayName || user?.email?.split('@')[0] || 'User'}
                    </h2>
                    <p className="profile-email">{user?.email}</p>

                    <div className="profile-stats">
                        <div className="stat-item">
                            <Calendar size={16} />
                            <span>Member since {memberSince}</span>
                        </div>
                    </div>

                    <Button
                        variant="secondary"
                        className="logout-btn"
                        onClick={handleLogout}
                    >
                        <LogOut size={18} /> Logout
                    </Button>
                </Card>

                <Card className="account-info-card">
                    <h3>Account Information</h3>
                    <div className="info-list">
                        <div className="info-item">
                            <span className="info-label">Email</span>
                            <span className="info-value">{user?.email}</span>
                        </div>
                        <div className="info-item">
                            <span className="info-label">UID</span>
                            <span className="info-value uid">{user?.uid}</span>
                        </div>
                        <div className="info-item">
                            <span className="info-label">Email Verified</span>
                            <span className="info-value">
                                {user?.emailVerified ? '✓ Yes' : '✗ No'}
                            </span>
                        </div>
                    </div>
                </Card>
            </div>
        </div>
    );
}
