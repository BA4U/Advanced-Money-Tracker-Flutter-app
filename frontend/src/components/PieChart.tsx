import { useState } from 'react';
import { motion } from 'framer-motion';
import type { CategoryTypeConfig } from '../types';
import { CATEGORY_TYPE_INFO } from '../utils/categoryTypes';

interface PieChartProps {
    data: Record<string, number>;
    income: number;
    currencySymbol: string;
    categoryTypes?: CategoryTypeConfig[];
}

export function PieChart({ data, income, currencySymbol, categoryTypes }: PieChartProps) {
    const normalizeKey = (value: string) => value.trim().toLowerCase();

    const normalizedData = Object.entries(data).reduce((acc, [rawKey, value]) => {
        const key = normalizeKey(rawKey);
        if (!key) return acc;
        acc[key] = (acc[key] || 0) + value;
        return acc;
    }, {} as Record<string, number>);

    const settingsExpenseTypes = (categoryTypes || [])
        .filter(ct => ct.transactionType === 'expense')
        .map(ct => ct.name.trim())
        .filter(Boolean);

    const settingsIncomeTypes = (categoryTypes || [])
        .filter(ct => ct.transactionType === 'income')
        .map(ct => ct.name.trim())
        .filter(Boolean);

    const fallbackExpenseTypes = Object.keys(CATEGORY_TYPE_INFO)
        .filter(type => CATEGORY_TYPE_INFO[type as keyof typeof CATEGORY_TYPE_INFO]?.type === 'expense');

    const inferredExpenseTypes = Object.keys(normalizedData).filter(type => {
        const info = CATEGORY_TYPE_INFO[type as keyof typeof CATEGORY_TYPE_INFO];
        if (info) return info.type === 'expense';

        // If it's in settings as income, skip it
        if (settingsIncomeTypes.some(it => normalizeKey(it) === normalizeKey(type))) return false;

        // If it's in settings as expense, include it
        if (settingsExpenseTypes.some(et => normalizeKey(et) === normalizeKey(type))) return true;

        // Default to true for unknown categories if not in settings as income
        return true;
    });

    // Prefer configured category types, but recover automatically when settings are missing/outdated.
    const rawExpenseTypes = settingsExpenseTypes.length > 0
        ? [...settingsExpenseTypes, ...inferredExpenseTypes]
        : [...fallbackExpenseTypes, ...inferredExpenseTypes];

    const uniqueByNormalized = new Set<string>();
    const activeExpenseTypes = rawExpenseTypes.filter(type => {
        const normalized = normalizeKey(type);
        if (!normalized || uniqueByNormalized.has(normalized)) return false;
        uniqueByNormalized.add(normalized);
        return true;
    });

    // Create a map of category names to their custom colors from user's settings
    const customColorMap: Record<string, string> = {};
    if (categoryTypes) {
        categoryTypes.forEach(ct => {
            customColorMap[normalizeKey(ct.name)] = ct.color;
        });
    }

    // Calculate total from active expense types
    const totalExpense = activeExpenseTypes.reduce((sum, type) => {
        return sum + (normalizedData[normalizeKey(type)] || 0);
    }, 0);

    const remaining = Math.max(0, income - totalExpense);
    const effectiveTotal = Math.max(income, totalExpense);

    const [hoveredItem, setHoveredItem] = useState<string | null>(null);

    // Build legend items for ALL categories (including those with 0 value)
    const legendItems = activeExpenseTypes.map(type => {
        const normalizedType = normalizeKey(type);
        const value = normalizedData[normalizedType] || 0;
        const visualPercent = effectiveTotal > 0 ? (value / effectiveTotal) * 100 : 0;
        const labelPercent = effectiveTotal > 0 ? (value / effectiveTotal) * 100 : 0;
        const typeInfo = CATEGORY_TYPE_INFO[normalizedType as keyof typeof CATEGORY_TYPE_INFO];

        // Use custom color if available, otherwise use default, otherwise fallback gray
        const color = customColorMap[normalizedType] || typeInfo?.color || '#64748B';

        return {
            label: typeInfo?.label || type,
            value,
            visualPercent,
            labelPercent,
            color,
            icon: typeInfo?.icon || '📌',
            type
        };
    });

    // Add remaining if positive
    if (remaining > 0) {
        const remainingPercent = (remaining / effectiveTotal) * 100;
        legendItems.push({
            label: 'Remaining',
            value: remaining,
            visualPercent: remainingPercent,
            labelPercent: remainingPercent,
            color: '#374151',
            icon: '🔹',
            type: 'remaining'
        });
    }

    // Sort expense items by percentage descending, keep remaining at the end
    const remainingItem = legendItems.find(item => item.type === 'remaining');
    const expenseItems = legendItems.filter(item => item.type !== 'remaining');
    expenseItems.sort((a, b) => b.labelPercent - a.labelPercent);
    const sortedLegendItems = [...expenseItems, ...(remainingItem ? [remainingItem] : [])];
    
    // Filter items with value for the pie chart gradient (0% angles cause display issues)
    const itemsWithValue = sortedLegendItems.filter(item => item.value > 0);

    // If no items with values at all, show a message
    if (itemsWithValue.length === 0) {
        return (
            <div className="pie-chart-empty-state">
                <div className="empty-chart-circle">
                    <p>No Data</p>
                </div>
                <div className="empty-chart-text">
                    <h4>Analyze Spending</h4>
                    <p>Add transactions to see your expense breakdown here.</p>
                </div>
            </div>
        );
    }

    // Build gradient dynamically - only from items with values
    let currentAngle = 0;
    const gradientParts: string[] = ['from 0deg'];

    itemsWithValue.forEach((item) => {
        const angle = (item.visualPercent / 100) * 360;
        const startAngle = currentAngle;
        const endAngle = currentAngle + angle;
        gradientParts.push(`${item.color} ${startAngle}deg ${endAngle}deg`);
        currentAngle = endAngle;
    });

    const gradient = `conic-gradient(${gradientParts.join(', ')})`;

    return (
        <div className="pie-chart-container">
            <div className="pie-chart" style={{ background: gradient }} role="img" aria-label={`Expense breakdown chart showing ${sortedLegendItems.length} categories`}>
                <div className="pie-chart-center">
                    <div className="pie-chart-total">
                        <p className="pie-total-label">Total Income</p>
                        <p className="pie-total-amount text-income">{currencySymbol}{income.toLocaleString('en-IN', { maximumFractionDigits: 0 })}</p>
                    </div>
                </div>
            </div>

            <div className="pie-legend">
                {sortedLegendItems.map(item => (
                    <motion.div
                        key={item.type}
                        className="pie-legend-item"
                        onMouseEnter={() => setHoveredItem(item.type)}
                        onMouseLeave={() => setHoveredItem(null)}
                        whileHover={{ scale: 1.02, x: 4 }}
                        transition={{ type: 'spring', stiffness: 400, damping: 25 }}
                        style={{
                            opacity: hoveredItem && hoveredItem !== item.type ? 0.5 : 1,
                            cursor: 'pointer'
                        }}
                    >
                        <div className="pie-legend-color" style={{ backgroundColor: item.color }}></div>
                        <div className="pie-legend-info">
                            <span className="pie-legend-icon">{item.icon}</span>
                            <span className="pie-legend-label">{item.label}</span>
                        </div>
                        <div className="pie-legend-values">
                            <span className="pie-legend-percent">{item.labelPercent.toFixed(1)}%</span>
                            <span className="pie-legend-amount">{currencySymbol}{item.value.toLocaleString('en-IN', { maximumFractionDigits: 0 })}</span>
                        </div>
                    </motion.div>
                ))}
            </div>
        </div>
    );
}
