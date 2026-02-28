import type { CategoryTypeLabel } from '../types';

export const CATEGORY_TYPE_INFO: Record<CategoryTypeLabel, { label: string; icon: string; color: string; description: string; type: 'expense' | 'income' }> = {
    need: {
        label: 'Need',
        icon: '🏠',
        color: '#EF4444',
        description: 'Essential expenses (rent, food, utilities)',
        type: 'expense'
    },
    want: {
        label: 'Want',
        icon: '🎮',
        color: '#F59E0B',
        description: 'Non-essential desires (entertainment, dining out)',
        type: 'expense'
    },
    investment: {
        label: 'Investment',
        icon: '📈',
        color: '#10B981',
        description: 'Long-term wealth building (stocks, real estate)',
        type: 'expense'
    },
    savings: {
        label: 'Savings',
        icon: '💰',
        color: '#3B82F6',
        description: 'Emergency fund, future goals',
        type: 'expense'
    },
    salary: {
        label: 'Salary',
        icon: '💼',
        color: '#10B981',
        description: 'Monthly salary from employment',
        type: 'income'
    },
    freelance: {
        label: 'Freelance',
        icon: '💻',
        color: '#8B5CF6',
        description: 'Freelance projects and contracts',
        type: 'income'
    },
    investment_income: {
        label: 'Investment Returns',
        icon: '📊',
        color: '#06B6D4',
        description: 'Dividends, interest, capital gains',
        type: 'income'
    },
    gift: {
        label: 'Gift',
        icon: '🎁',
        color: '#EC4899',
        description: 'Gifts and monetary presents',
        type: 'income'
    },
    other_income: {
        label: 'Other Income',
        icon: '💵',
        color: '#64748B',
        description: 'Miscellaneous income sources',
        type: 'income'
    }
} as const;

export const EXPENSE_TYPES: CategoryTypeLabel[] = ['need', 'want', 'investment', 'savings'];
export const INCOME_TYPES: CategoryTypeLabel[] = ['salary', 'freelance', 'investment_income', 'gift', 'other_income'];

export function getCategoryTypeIcon(type: CategoryTypeLabel): string {
    return CATEGORY_TYPE_INFO[type].icon;
}

export function getCategoryTypeColor(type: CategoryTypeLabel): string {
    return CATEGORY_TYPE_INFO[type].color;
}

export function getCategoryTypeLabel(type: CategoryTypeLabel): string {
    return CATEGORY_TYPE_INFO[type].label;
}

export function getCategoryType(type: CategoryTypeLabel): 'income' | 'expense' {
    return CATEGORY_TYPE_INFO[type].type;
}
