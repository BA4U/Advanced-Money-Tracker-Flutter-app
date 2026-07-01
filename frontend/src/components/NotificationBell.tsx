import { useState, useEffect, useRef } from 'react';
import { createPortal } from 'react-dom';
import { Bell } from 'lucide-react';
import { useNavigate } from 'react-router-dom';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { useToast } from '../contexts/ToastContext';
import {
    subscribeToUserNotifications,
    markNotificationAsRead,
    markAllNotificationsAsRead,
    subscribeToUnreadNotifications,
    type Notification
} from '../services/notificationService';
import './NotificationBell.css';

export function NotificationBell() {
    const { user } = useAuth();
    const { 
        acceptWorkspaceInvitation, 
        pendingWorkspaceInvites 
    } = useWorkspace();
    const { showToast } = useToast();
    const navigate = useNavigate();
    const [isOpen, setIsOpen] = useState(false);
    const [notifications, setNotifications] = useState<Notification[]>([]);
    const [unreadCount, setUnreadCount] = useState(0);
    const [acceptingNotificationId, setAcceptingNotificationId] = useState<string | null>(null);
    const dropdownRef = useRef<HTMLDivElement>(null);

    // Close dropdown when clicking outside
    useEffect(() => {
        function handleClickOutside(event: MouseEvent) {
            if (dropdownRef.current && !dropdownRef.current.contains(event.target as Node)) {
                setIsOpen(false);
            }
        }
        document.addEventListener('mousedown', handleClickOutside);
        return () => document.removeEventListener('mousedown', handleClickOutside);
    }, []);

    // Subscribe to unread count
    useEffect(() => {
        if (!user) return;
        const unsubscribe = subscribeToUnreadNotifications(user.uid, (count) => {
            setUnreadCount(count);
        });
        return () => unsubscribe();
    }, [user]);

    // Fetch notifications in real-time
    useEffect(() => {
        if (!user) return;

        const unsubscribe = subscribeToUserNotifications(user.uid, (data: Notification[]) => {
            setNotifications(data);
        });

        return () => unsubscribe();
    }, [user]);

    const getInviteReference = (notification: Notification): string | null => {
        if (notification.type !== 'invite' || !notification.link) return null;
        try {
            const url = new URL(notification.link, window.location.origin);
            return url.searchParams.get('inviteId') || url.searchParams.get('inviteWorkspace');
        } catch {
            return null;
        }
    };

    const handleAcceptInvite = async (notification: Notification, event: React.MouseEvent<HTMLButtonElement>) => {
        event.stopPropagation();
        const inviteReference = getInviteReference(notification);
        if (!inviteReference) return;

        try {
            setAcceptingNotificationId(notification.id);
            // acceptWorkspaceInvitation already switches the active workspace internally
            await acceptWorkspaceInvitation(inviteReference);
            await markNotificationAsRead(notification.id);
            setNotifications(prev => prev.map(n =>
                n.id === notification.id ? { ...n, read: true } : n
            ));
            showToast('Invitation accepted. Workspace added to your switcher.', 'success');
            setIsOpen(false); // Close the dropdown so they can see the new workspace
        } catch (error: unknown) {
            console.error('Failed to accept workspace invitation:', error);
            const msg = error instanceof Error ? error.message : 'Could not accept invitation. Please try from Settings.';
            showToast(msg, 'error');

            // Still mark the notification as read to avoid repeated failures.
            try { await markNotificationAsRead(notification.id); } catch { /* ignore */ }
            setNotifications(prev => prev.map(n =>
                n.id === notification.id ? { ...n, read: true } : n
            ));
        } finally {
            setAcceptingNotificationId(null);
        }
    };

    const handleNotificationClick = async (notification: Notification) => {
        if (!notification.read) {
            await markNotificationAsRead(notification.id);
            // Optimistically update
            setNotifications(prev => prev.map(n =>
                n.id === notification.id ? { ...n, read: true } : n
            ));
        }

        if (notification.link) {
            setIsOpen(false);
            navigate(notification.link);
        }
    };

    const handleMarkAllRead = async () => {
        if (!user) return;
        await markAllNotificationsAsRead(user.uid);
        // Optimistically update
        setNotifications(prev => prev.map(n => ({ ...n, read: true })));
    };

    if (!user) return null;

    return (
        <div className="notification-wrapper" ref={dropdownRef}>
            <button
                className="notification-btn"
                onClick={() => setIsOpen(!isOpen)}
            >
                <Bell size={20} />
                {unreadCount > 0 && (
                    <span className="notification-badge">{unreadCount}</span>
                )}
            </button>

            {isOpen && (
                <>
                    {createPortal(
                        <div className="global-dropdown-overlay" onClick={() => setIsOpen(false)} />,
                        document.body
                    )}
                    <div className="notification-dropdown">
                        <div className="notification-header">
                            <h3>Notifications</h3>
                            {unreadCount > 0 && (
                                <button
                                    className="mark-all-read"
                                    onClick={handleMarkAllRead}
                                >
                                    Mark all read
                                </button>
                            )}
                        </div>

                        <div className="notification-list">
                            {notifications.length === 0 ? (
                                <div className="empty-notifications">
                                    <p>No notifications</p>
                                </div>
                            ) : (
                                notifications.map(notification => (
                                    <div
                                        key={notification.id}
                                        className={`notification-item ${!notification.read ? 'unread' : ''}`}
                                        onClick={() => handleNotificationClick(notification)}
                                    >
                                        <div className="notification-content">
                                            <p className="notification-title">{notification.title}</p>
                                            <p className="notification-message">{notification.message}</p>
                                            <span className="notification-date">
                                                {new Date(notification.createdAt as number).toLocaleDateString()}
                                            </span>
                                            {(() => {
                                                const inviteRef = getInviteReference(notification);
                                                const isPending = inviteRef && (
                                                    pendingWorkspaceInvites.some(inv => inv.id === inviteRef)
                                                );
                                                
                                                return inviteRef ? (
                                                    <button
                                                        className="invite-accept-btn"
                                                        onClick={(e) => handleAcceptInvite(notification, e)}
                                                        disabled={acceptingNotificationId === notification.id || !isPending}
                                                    >
                                                        {acceptingNotificationId === notification.id ? 'Accepting...' : (isPending ? 'Accept Invite' : 'Joined')}
                                                    </button>
                                                ) : null;
                                            })()
                                            })()}
                                        </div>
                                        {!notification.read && <div className="unread-dot" />}
                                    </div>
                                ))
                            )}
                        </div>
                    </div>
                </>
            )}
        </div>
    );
}
