import { User } from 'lucide-react';
import './Avatar.css';

interface AvatarProps {
    src?: string;
    fallback?: string;
    size?: 'sm' | 'md' | 'lg';
    showStatus?: boolean;
    status?: 'online' | 'offline' | 'away';
    className?: string;
}

export function Avatar({ src, fallback, size = 'md', showStatus = false, status = 'offline', className = '' }: AvatarProps) {
    const statusColors = {
        online: '#10B981',
        offline: '#6B7280',
        away: '#F59E0B'
    };

    return (
        <div className={`avatar avatar-${size} ${className}`}>
            {src ? (
                <img src={src} alt={fallback || 'User avatar'} className="avatar-image" />
            ) : (
                <div className="avatar-fallback">
                    {fallback ? fallback.charAt(0).toUpperCase() : <User size={size === 'sm' ? 14 : size === 'lg' ? 20 : 16} />}
                </div>
            )}
            {showStatus && (
                <span 
                    className={`avatar-status avatar-status-${status}`}
                    style={{ backgroundColor: statusColors[status] }}
                    aria-label={`Status: ${status}`}
                />
            )}
        </div>
    );
}
