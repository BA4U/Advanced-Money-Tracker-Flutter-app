import type { CategoryType } from '../types';

export const CATEGORY_TYPE_INFO = {
    need: {
        label: 'Need',
        icon: '🏠',
        color: '#EF4444', // Red
        description: 'Essential expenses (rent, food, utilities)'
    },
    want: {
        label: 'Want',
        icon: '🎮',
        color: '#F59E0B', // Amber
        description: 'Non-essential desires (entertainment, dining out)'
    },
    investment: {
        label: 'Investment',
        icon: '📈',
        color: '#10B981', // Green
        description: 'Long-term wealth building (stocks, real estate)'
    },
    savings: {
        label: 'Savings',
        icon: '💰',
        color: '#3B82F6', // Blue
        description: 'Emergency fund, future goals'
    }
} as const;

export function getCategoryTypeIcon(type: CategoryType): string {
    return CATEGORY_TYPE_INFO[type].icon;
}

export function getCategoryTypeColor(type: CategoryType): string {
    return CATEGORY_TYPE_INFO[type].color;
}

export function getCategoryTypeLabel(type: CategoryType): string {
    return CATEGORY_TYPE_INFO[type].label;
}
