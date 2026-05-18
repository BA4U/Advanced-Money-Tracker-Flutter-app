import { useEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { useTranslation } from 'react-i18next';
import { Outlet, NavLink, useNavigate, useLocation } from 'react-router-dom';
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
    Users,
} from 'lucide-react';
import { NotificationBell } from './NotificationBell';
import { WorkspaceSwitcher } from './WorkspaceSwitcher';
import { Avatar } from './Avatar';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { APP_VERSION } from '../version';
import clsx from 'clsx';
import './Layout.css';

export function Layout() {
    const { t } = useTranslation();
    const { user, logOut } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const navigate = useNavigate();
    const location = useLocation();
    const [isSidebarOpen, setIsSidebarOpen] = useState(false);
    const [showPersonalPopover, setShowPersonalPopover] = useState(false);
    const [showMembersPopover, setShowMembersPopover] = useState(false);
    const personalPopoverRef = useRef<HTMLDivElement>(null);
    const membersPopoverRef = useRef<HTMLDivElement>(null);

    // Close members popover when clicking outside
    useEffect(() => {
        function handleClickOutside(event: MouseEvent) {
            if (membersPopoverRef.current && !membersPopoverRef.current.contains(event.target as Node)) {
                setShowMembersPopover(false);
            }
        }
        document.addEventListener('mousedown', handleClickOutside);
        return () => document.removeEventListener('mousedown', handleClickOutside);
    }, []);

    // Get workspace members for display
    const workspaceMembers = activeWorkspace?.members ? Object.entries(activeWorkspace.members)
        .filter(([, member]) => member.status !== 'pending')
        .map(([uid, member]) => ({ uid, ...member })) : [];

    const getPageTitle = () => {
        const path = location.pathname;
        if (path === '/' || path === '') {
            return '';
        }

        const segments = path.split('/').filter(Boolean);
        const segment = segments[0] || '';

        switch (segment) {
            case 'transactions': return t('nav.transactions');
            case 'budget': return t('nav.budget');
            case 'reports': return t('nav.reports');
            case 'ai-coach': return t('nav.aiCoach');
            case 'settings': return t('nav.settings');
            case 'profile': return 'Profile';
            case 'goals': return t('nav.goals');
            case 'trips': return 'Trips';
            case 'loans': return t('loans.title', { defaultValue: 'Loans & EMI' });
            case 'scheduled': return t('nav.automation');
            default: return '';
        }
    };

    const pageTitle = getPageTitle();

    useEffect(() => {
        const handleClickOutside = (e: MouseEvent) => {
            if (personalPopoverRef.current && !personalPopoverRef.current.contains(e.target as Node)) {
                setShowPersonalPopover(false);
            }
        };
        const handleEsc = (e: KeyboardEvent) => {
            if (e.key === 'Escape') setShowPersonalPopover(false);
        };
        document.addEventListener('mousedown', handleClickOutside);
        document.addEventListener('keydown', handleEsc);
        return () => {
            document.removeEventListener('mousedown', handleClickOutside);
            document.removeEventListener('keydown', handleEsc);
        };
    }, []);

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
            <button
                className="mobile-toggle"
                onClick={() => setIsSidebarOpen(!isSidebarOpen)}
            >
                {isSidebarOpen ? <X size={24} /> : <Menu size={24} />}
            </button>

            <aside className={clsx('sidebar', isSidebarOpen && 'open')}>
                <div className="sidebar-header">
                    <div className="logo">
                        <img src="/logo.png" alt="AMT Logo" className="logo-image" />
                        <span className="logo-text">Advanced Money Tracker</span>
                    </div>
                </div>

                {/* Workspace Switcher always visible in sidebar, now at top */}
                <div className="sidebar-workspace-section">
                    <WorkspaceSwitcher />
                </div>

                <nav className="sidebar-nav">
                    {navItems.map((item) => (
                        <NavLink
                            key={item.path}
                            to={item.path}
                            className={({ isActive }) => clsx('nav-link', isActive ? 'active' : '')}
                            onClick={() => setIsSidebarOpen(false)}
                        >
                            <item.icon size={20} />
                            <span>{item.label}</span>
                        </NavLink>
                    ))}
                </nav>



                <div className="sidebar-footer">
                    <div className="app-version-display">
                        <span>v{APP_VERSION}</span>
                    </div>
                    <button className="logout-btn" onClick={handleLogout}>
                        <LogOut size={20} />
                        <span>{t('nav.logout')}</span>
                    </button>
                </div>
            </aside>

            <main className="main-content">
                <div className="top-bar">
                    <div className="top-bar-title">
                        {pageTitle && <h1 className="header-page-title">{pageTitle}</h1>}
                    </div>
                    <div className="top-bar-actions">
                        {/* Workspace Members Display */}
                        {workspaceMembers.length > 0 && (
                            <div className="members-display" ref={membersPopoverRef}>
                                <button
                                    className={clsx('members-trigger', showMembersPopover && 'active')}
                                    onClick={() => setShowMembersPopover(!showMembersPopover)}
                                    aria-expanded={showMembersPopover ? "true" : "false"}
                                    aria-haspopup="true"
                                    aria-label="Workspace members"
                                >
                                    <div className="members-avatars">
                                        {workspaceMembers.slice(0, 5).map((member, idx) => (
                                            <Avatar
                                                key={member.uid}
                                                fallback={member.displayName || member.email || '?'}
                                                size="sm"
                                                className={idx > 0 ? 'member-avatar-overlap' : ''}
                                            />
                                        ))}
                                        {workspaceMembers.length > 5 && (
                                            <span className="members-more-count">+{workspaceMembers.length - 5}</span>
                                        )}
                                    </div>
                                </button>

                                {showMembersPopover && (
                                    <>
                                        {createPortal(
                                            <div className="global-dropdown-overlay" onClick={() => setShowMembersPopover(false)} />,
                                            document.body
                                        )}
                                        <div className="members-dropdown" role="menu">
                                            <div className="members-dropdown-header">
                                                <Users size={16} />
                                                <span>{activeWorkspace?.name || 'Workspace'} Members</span>
                                            </div>
                                            <div className="members-list">
                                                {workspaceMembers.map(member => (
                                                    <div key={member.uid} className="member-dropdown-item">
                                                        <Avatar
                                                            fallback={member.displayName || member.email || '?'}
                                                            size="sm"
                                                        />
                                                        <div className="member-dropdown-info">
                                                            <span className="member-dropdown-name">{member.displayName || member.email}</span>
                                                            <span className="member-dropdown-role">{member.role}</span>
                                                        </div>
                                                    </div>
                                                ))}
                                            </div>
                                        </div>
                                    </>
                                )}
                            </div>
                        )}
                        
                        <NotificationBell />
                        <div className="user-profile-menu" ref={personalPopoverRef}>
                            <button
                                className={clsx('profile-trigger', showPersonalPopover && 'active')}
                                onClick={() => setShowPersonalPopover(!showPersonalPopover)}
                                aria-expanded={showPersonalPopover ? "true" : "false"}
                                aria-haspopup="true"
                                aria-label="User menu"
                            >
                                <div className="profile-avatar">
                                    {user?.photoURL ? <img src={user.photoURL} alt="User profile picture" /> : <User size={20} />}
                                </div>
                            </button>

                            {showPersonalPopover && (
                                <>
                                    {createPortal(
                                        <div className="global-dropdown-overlay" onClick={() => setShowPersonalPopover(false)} />,
                                        document.body
                                    )}
                                    <div className="profile-dropdown" role="menu">
                                        <div className="dropdown-user-info">
                                            <p className="dropdown-user-name">{user?.displayName || 'User'}</p>
                                            <p className="dropdown-user-email">{user?.email}</p>
                                        </div>
                                        <div className="dropdown-divider" />

                                        <button
                                            className="dropdown-item"
                                            onClick={() => {
                                                navigate('/settings');
                                                setShowPersonalPopover(false);
                                            }}
                                        >
                                            <div className="item-icon"><SettingsIcon size={16} /></div>
                                            <div className="item-text">Settings</div>
                                        </button>

                                        <button
                                            className="dropdown-item logout"
                                            onClick={handleLogout}
                                        >
                                            <div className="item-icon"><LogOut size={16} /></div>
                                            <div className="item-text">Log Out</div>
                                        </button>
                                    </div>
                                </>
                            )}
                        </div>
                    </div>
                </div>
                <div className="content-container">
                    <Outlet />
                </div>
            </main>

            {isSidebarOpen && (
                <div
                    className="sidebar-overlay"
                    onClick={() => setIsSidebarOpen(false)}
                ></div>
            )}
        </div>
    );
}
