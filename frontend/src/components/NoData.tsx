import type { LucideIcon } from 'lucide-react';
import { Button } from './Button';
import './NoData.css';

interface NoDataProps {
    icon: LucideIcon;
    title: string;
    description: string;
    actionLabel?: string;
    onAction?: () => void;
}

export function NoData({ icon: Icon, title, description, actionLabel, onAction }: NoDataProps) {
    return (
        <div className="no-data-container animate-fade-in">
            <div className="no-data-icon-wrapper">
                <Icon size={48} />
            </div>
            <h3 className="no-data-title">{title}</h3>
            <p className="no-data-description">{description}</p>
            {actionLabel && onAction && (
                <Button variant="primary" onClick={onAction} className="no-data-action">
                    {actionLabel}
                </Button>
            )}
        </div>
    );
}
