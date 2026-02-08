import type { CSSProperties, ReactNode } from 'react';
import clsx from 'clsx';
import './Card.css';

interface CardProps {
    children: ReactNode;
    className?: string;
    style?: CSSProperties;
    variant?: 'default' | 'glass' | 'gold' | 'neon';
    onClick?: (e: React.MouseEvent) => void;
}

export function Card({ children, className, style, variant = 'default', onClick }: CardProps) {
    return (
        <div
            className={clsx('card', `card-${variant}`, className)}
            style={style}
            onClick={onClick}
        >
            {children}
        </div>
    );
}
