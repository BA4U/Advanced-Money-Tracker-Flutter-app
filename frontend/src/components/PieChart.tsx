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
    // Determine which expense categories to show from user's category types
    const activeExpenseTypes = categoryTypes
        ? categoryTypes
            .filter(ct => ct.transactionType === 'expense')
            .map(ct => ct.name)
        : Object.keys(CATEGORY_TYPE_INFO).filter(type => CATEGORY_TYPE_INFO[type as keyof typeof CATEGORY_TYPE_INFO]?.type === 'expense');

    // Create a map of category names to their custom colors from user's settings
    const customColorMap: Record<string, string> = {};
    if (categoryTypes) {
        categoryTypes.forEach(ct => {
            customColorMap[ct.name] = ct.color;
        });
    }

    // Calculate total from active expense types
    const totalExpense = activeExpenseTypes.reduce((sum, type) => {
        return sum + (data[type] || 0);
    }, 0);
    
    const remaining = Math.max(0, income - totalExpense);
    const effectiveTotal = Math.max(income, totalExpense);

    const [hoveredItem, setHoveredItem] = useState<string | null>(null);

    // Build legend items for ALL categories (including those with 0 value)
    const legendItems = activeExpenseTypes.map(type => {
        const value = data[type] || 0;
        const percent = effectiveTotal > 0 ? (value / effectiveTotal) * 100 : 0;
        const typeInfo = CATEGORY_TYPE_INFO[type.toLowerCase() as keyof typeof CATEGORY_TYPE_INFO];
        
        // Use custom color if available, otherwise use default, otherwise fallback gray
        const color = customColorMap[type] || typeInfo?.color || '#64748B';
        
        return {
            label: typeInfo?.label || type,
            value,
            percent,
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
            percent: remainingPercent,
            color: '#374151',
            icon: '🔹',
            type: 'remaining'
        });
    }

    // Filter items with value for the pie chart gradient (0% angles cause display issues)
    const itemsWithValue = legendItems.filter(item => item.value > 0);

    // If no items with values at all, show a message
    if (itemsWithValue.length === 0) {
        return (
            <div className="pie-chart-empty">
                <p>No expense data tracked for this period</p>
            </div>
        );
    }

    // Build gradient dynamically - only from items with values
    let currentAngle = 0;
    const gradientParts: string[] = ['from 0deg'];
    
    itemsWithValue.forEach((item) => {
        const angle = (item.percent / 100) * 360;
        const startAngle = currentAngle;
        const endAngle = currentAngle + angle;
        gradientParts.push(`${item.color} ${startAngle}deg ${endAngle}deg`);
        currentAngle = endAngle;
    });

    const gradient = `conic-gradient(${gradientParts.join(', ')})`;

    return (
        <div className="pie-chart-container">
            <div className="pie-chart" style={{ background: gradient }}>
                <div className="pie-chart-center">
                    <div className="pie-chart-total">
                        <p className="pie-total-label">Total Income</p>
                        <p className="pie-total-amount text-income">{currencySymbol}{income.toLocaleString('en-IN', { maximumFractionDigits: 0 })}</p>
                    </div>
                </div>
            </div>

            <div className="pie-legend">
                {legendItems.map(item => (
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
                            <span className="pie-legend-percent">{item.percent.toFixed(1)}%</span>
                            <span className="pie-legend-amount">{currencySymbol}{item.value.toLocaleString('en-IN', { maximumFractionDigits: 0 })}</span>
                        </div>
                    </motion.div>
                ))}
            </div>
        </div>
    );
}
