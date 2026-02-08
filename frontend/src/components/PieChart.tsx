import { useState } from 'react';
import { motion } from 'framer-motion';
import type { CategoryTypeBreakdown } from '../types';
import { CATEGORY_TYPE_INFO } from '../utils/categoryTypes';

export function PieChart({ data, income, currencySymbol }: { data: CategoryTypeBreakdown; income: number; currencySymbol: string }) {
    const totalExpense = data.need + data.want + data.investment + data.savings;
    const remaining = Math.max(0, income - totalExpense);
    const effectiveTotal = Math.max(income, totalExpense); // Prevent division by zero or weirdness if expenses > income

    const [hoveredItem, setHoveredItem] = useState<string | null>(null);

    if (effectiveTotal === 0) {
        return (
            <div className="pie-chart-empty">
                <p>No data tracked for this period</p>
            </div>
        );
    }

    // Calculate percentages based on Income (or Total Expense if it exceeds Income)
    const needPercent = (data.need / effectiveTotal) * 100;
    const wantPercent = (data.want / effectiveTotal) * 100;
    const investmentPercent = (data.investment / effectiveTotal) * 100;
    const savingsPercent = (data.savings / effectiveTotal) * 100;
    const remainingPercent = (remaining / effectiveTotal) * 100;

    // Calculate angles
    const needAngle = (needPercent / 100) * 360;
    const wantAngle = (wantPercent / 100) * 360;
    const investmentAngle = (investmentPercent / 100) * 360;
    const savingsAngle = (savingsPercent / 100) * 360;
    // Remaining fills the rest

    // Gradients
    const a1 = needAngle;
    const a2 = a1 + wantAngle;
    const a3 = a2 + investmentAngle;
    const a4 = a3 + savingsAngle;

    const gradient = `conic-gradient(
        from 0deg,
        ${CATEGORY_TYPE_INFO.need.color} 0deg ${a1}deg,
        ${CATEGORY_TYPE_INFO.want.color} ${a1}deg ${a2}deg,
        ${CATEGORY_TYPE_INFO.investment.color} ${a2}deg ${a3}deg,
        ${CATEGORY_TYPE_INFO.savings.color} ${a3}deg ${a4}deg,
        #374151 ${a4}deg 360deg
    )`;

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
                {[
                    { label: 'Need', value: data.need, percent: needPercent, color: CATEGORY_TYPE_INFO.need.color, icon: CATEGORY_TYPE_INFO.need.icon },
                    { label: 'Want', value: data.want, percent: wantPercent, color: CATEGORY_TYPE_INFO.want.color, icon: CATEGORY_TYPE_INFO.want.icon },
                    { label: 'Investment', value: data.investment, percent: investmentPercent, color: CATEGORY_TYPE_INFO.investment.color, icon: CATEGORY_TYPE_INFO.investment.icon },
                    { label: 'Savings', value: data.savings, percent: savingsPercent, color: CATEGORY_TYPE_INFO.savings.color, icon: CATEGORY_TYPE_INFO.savings.icon },
                    { label: 'Remaining', value: remaining, percent: remainingPercent, color: '#374151', icon: '🔹' }
                ].map(item => (
                    <motion.div
                        key={item.label}
                        className="pie-legend-item"
                        onMouseEnter={() => setHoveredItem(item.label)}
                        onMouseLeave={() => setHoveredItem(null)}
                        whileHover={{ scale: 1.02, x: 4 }}
                        transition={{ type: 'spring', stiffness: 400, damping: 25 }}
                        style={{
                            opacity: hoveredItem && hoveredItem !== item.label ? 0.5 : 1,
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
