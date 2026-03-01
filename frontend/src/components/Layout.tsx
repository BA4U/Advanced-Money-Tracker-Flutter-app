import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Outlet, NavLink, useNavigate } from 'react-router-dom';
import {
    LayoutDashboard,
    Target,
    User,
    LogOut,
    Menu,
    X,
    Upload,
    Repeat,
    ClipboardList,
    MessageSquare,
    Settings as SettingsIcon,
    Landmark,
} from 'lucide-react';
import { NotificationBell } from './NotificationBell';
import { WorkspaceSwitcher } from './WorkspaceSwitcher';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { APP_VERSION } from '../version';
import clsx from 'clsx';
import './Layout.css';

export function Layout() {
    const { t } = useTranslation();
    const { user, logOut } = useAuth();
    const { switchWorkspace } = useWorkspace();
    const navigate = useNavigate();
    const [isSidebarOpen, setIsSidebarOpen] = useState(false);

    const handleLogout = async () => {
        try {
            await logOut();
            navigate('/login');
        } catch (error) {
            console.error('Logout failed:', error);
        }
    };

    const navItems = [
        { icon: LayoutDashboard, label: t('nav.dashboard'), path: '/' },
        { icon: Upload, label: t('nav.transactions'), path: '/transactions' },
        { icon: Repeat, label: t('nav.automation'), path: '/scheduled' },
        { icon: Target, label: t('nav.goals'), path: '/goals' },
        { icon: ClipboardList, label: t('nav.reports'), path: '/reports' },
        { icon: Landmark, label: t('loans.title', { defaultValue: 'Loans & EMI' }), path: '/loans' },
        { icon: MessageSquare, label: t('nav.aiCoach'), path: '/ai-coach' },
        { icon: SettingsIcon, label: t('nav.settings'), path: '/settings' },
    ];

    return (
        <div className="layout-container">
            {/* Mobile Menu Toggle */}
            <button
                className="mobile-toggle"
                onClick={() => setIsSidebarOpen(!isSidebarOpen)}
            >
                {isSidebarOpen ? <X size={24} /> : <Menu size={24} />}
            </button>

            {/* Sidebar */}
            <aside className={clsx('sidebar', isSidebarOpen && 'open')}>
                <div className="sidebar-header">
                    <div className="logo">
                        <img src="/logo.png" alt="AMT Logo" className="logo-image" />
                        <span className="logo-text">Advanced Money Tracker</span>
                    </div>
                    {user && (
                        <button
                            className="personal-workspace-btn"
                            onClick={() => switchWorkspace(user.uid)}
                            title="Go to your Personal Workspace"
                        >
                            My Personal Workspace
                        </button>
                    )}
                    <div className="workspace-container">
                        <WorkspaceSwitcher />
                    </div>
                </div>

                <nav className="sidebar-nav">
                    {navItems.map((item) => (
                        <NavLink
                            key={item.path}
                            to={item.path}
                            className={({ isActive }) => clsx('nav-link', isActive && 'active')}
                            onClick={() => setIsSidebarOpen(false)}
                        >
                            <item.icon size={20} />
                            <span>{item.label}</span>
                        </NavLink>
                    ))}
                </nav>

                <div className="sidebar-footer">
                    <div className="user-profile">
                        <div className="user-avatar">
                            {user?.photoURL ? (
                                <img src={user.photoURL} alt="User" />
                            ) : (
                                <User size={20} />
                            )}
                        </div>
                        <div className="user-info">
                            <p className="user-name">{user?.displayName || 'User'}</p>
                            <p className="user-email">{user?.email}</p>
                        </div>
                    </div>
                    <div className="app-version-display">
                        <span>v{APP_VERSION}</span>
                    </div>
                    <button className="logout-btn" onClick={handleLogout}>
                        <LogOut size={20} />
                        <span>{t('nav.logout')}</span>
                    </button>
                </div>
            </aside>

            {/* Main Content */}
            <main className="main-content">
                <div className="top-bar">
                    <div className="breadcrumb">
                        {/* Mobile-only workspace switcher */}
                        <div className="mobile-workspace-switcher">
                            <WorkspaceSwitcher />
                        </div>
                    </div>
                    <div className="top-bar-actions">
                        <NotificationBell />
                        <div className="user-actions">
                            <div className="user-avatar-small" onClick={() => navigate('/settings')}>
                                {user?.photoURL ? <img src={user.photoURL} alt="" /> : <User size={18} />}
                            </div>
                        </div>
                    </div>
                </div>
                <div className="content-container">
                    <Outlet />
                </div>
            </main>

            {/* Overlay for mobile sidebar */}
            {isSidebarOpen && (
                <div
                    className="sidebar-overlay"
                    onClick={() => setIsSidebarOpen(false)}
                ></div>
            )}
        </div>
    );
}
