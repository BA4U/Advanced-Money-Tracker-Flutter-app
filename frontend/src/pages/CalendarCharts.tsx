import { useMemo, useState } from 'react';
import { Card } from '../components/Card';
import { TrendingUp, AlertCircle, Lightbulb } from 'lucide-react';
import type { Transaction, CategoryType } from '../types';
import { CATEGORY_TYPE_INFO } from '../utils/categoryTypes';
import './CalendarCharts.css';

interface CalendarChartsProps {
    transactions: Transaction[];
    currentDate: Date;
    currencySymbol: string;
}

type FilterType = 'all' | 'income' | 'expense' | 'investment' | 'need' | 'want';

export function CalendarCharts({ transactions, currentDate, currencySymbol }: CalendarChartsProps) {
    const [activeFilter, setActiveFilter] = useState<FilterType>('all');

    // 1. Filtered Daily Data
    const dailyData = useMemo(() => {
        const daysInMonth = new Date(currentDate.getFullYear(), currentDate.getMonth() + 1, 0).getDate();
        const data = new Array(daysInMonth).fill(0);

        const start = new Date(currentDate.getFullYear(), currentDate.getMonth(), 1);
        const end = new Date(currentDate.getFullYear(), currentDate.getMonth() + 1, 0, 23, 59, 59);

        transactions.forEach(t => {
            const tDate = new Date(t.date);
            if (tDate >= start && tDate <= end) {
                const dayIndex = tDate.getDate() - 1;

                let matchesFilter = false;
                if (activeFilter === 'all') matchesFilter = true;
                else if (activeFilter === 'income' && t.type === 'income') matchesFilter = true;
                else if (activeFilter === 'expense' && t.type === 'expense') matchesFilter = true;
                else if (activeFilter === t.categoryType) matchesFilter = true;

                if (matchesFilter) {
                    data[dayIndex] += t.amount;
                }
            }
        });

        return data;
    }, [transactions, currentDate, activeFilter]);

    const maxValue = Math.max(...dailyData, 100);

    // SVG Area Chart points
    const points = useMemo(() => {
        const width = 1000;
        const height = 200;
        const step = width / (Math.max(dailyData.length - 1, 1));
        return dailyData.map((val, i) => ({
            x: i * step,
            y: height - (val / maxValue) * height
        }));
    }, [dailyData, maxValue]);

    const pathData = useMemo(() => {
        if (points.length === 0) return '';
        const d = points.reduce((acc, p, i) =>
            i === 0 ? `M ${p.x},${p.y}` : `${acc} L ${p.x},${p.y}`,
            '');
        return `${d} L 1000,200 L 0,200 Z`;
    }, [points]);

    const lineData = useMemo(() => {
        if (points.length === 0) return '';
        return points.reduce((acc, p, i) =>
            i === 0 ? `M ${p.x},${p.y}` : `${acc} L ${p.x},${p.y}`,
            '');
    }, [points]);

    // Financial Tips Logic
    const tips = useMemo(() => {
        const start = new Date(currentDate.getFullYear(), currentDate.getMonth(), 1);
        const end = new Date(currentDate.getFullYear(), currentDate.getMonth() + 1, 0, 23, 59, 59);

        const monthTxns = transactions.filter(t => {
            const d = new Date(t.date);
            return d >= start && d <= end;
        });

        const totalExpense = monthTxns
            .filter(t => t.type === 'expense')
            .reduce((sum, t) => sum + t.amount, 0);

        const investmentTotal = monthTxns
            .filter(t => t.categoryType === 'investment')
            .reduce((sum, t) => sum + t.amount, 0);

        const items = [];
        if (investmentTotal < totalExpense * 0.1 && totalExpense > 0) {
            items.push({
                icon: TrendingUp,
                title: "Boost Investments",
                text: "Your current investments are below 10% of spending. Try to automate a small transfer to your portfolio this week.",
                color: "#10B981"
            });
        }
        if (totalExpense > 50000) {
            items.push({
                icon: AlertCircle,
                title: "High Spend Alert",
                text: "You've crossed significant spending thresholds this month. Review your 'Wants' category to find potential savings.",
                color: "#F59E0B"
            });
        }
        items.push({
            icon: Lightbulb,
            title: "Smart Tip",
            text: "Tracking daily helps reduce impulsive buys by 15% on average. Great job staying consistent!",
            color: "#3688FB"
        });

        return items;
    }, [transactions, currentDate]);

    return (
        <div className="calendar-charts-section">
            <Card className="chart-card wide-card">
                <div className="chart-header">
                    <div className="chart-title">
                        <h3>Financial Trend</h3>
                        <p>Daily breakdown of your finances</p>
                    </div>
                    <div className="filter-chips">
                        {(['all', 'income', 'expense', 'investment', 'need'] as FilterType[]).map(f => (
                            <button
                                key={f}
                                className={`filter-chip ${activeFilter === f ? 'active' : ''}`}
                                onClick={() => setActiveFilter(f)}
                            >
                                {f.charAt(0).toUpperCase() + f.slice(1)}
                            </button>
                        ))}
                    </div>
                </div>

                <div className="trend-chart-container">
                    <svg viewBox="0 0 1000 200" preserveAspectRatio="none" className="area-chart">
                        <defs>
                            <linearGradient id="chartGradient" x1="0" y1="0" x2="0" y2="1">
                                <stop offset="0%" stopColor="var(--primary-color)" stopOpacity="0.3" />
                                <stop offset="100%" stopColor="var(--primary-color)" stopOpacity="0" />
                            </linearGradient>
                        </defs>
                        <path d={pathData} fill="url(#chartGradient)" />
                        <path d={lineData} fill="none" stroke="var(--primary-color)" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" />
                    </svg>
                    <div className="chart-x-axis">
                        <span>1st</span>
                        <span>10th</span>
                        <span>20th</span>
                        <span>{dailyData.length}th</span>
                    </div>
                </div>
            </Card>

            <div className="side-column">
                <Card className="tips-card">
                    <div className="tips-header">
                        <TrendingUp size={18} />
                        <h4>Financial Intelligence</h4>
                    </div>
                    <div className="tips-list">
                        {tips.map((tip, i) => (
                            <div key={i} className="tip-item" style={{ borderLeftColor: tip.color }}>
                                <tip.icon size={16} />
                                <div className="tip-content">
                                    <h6>{tip.title}</h6>
                                    <p>{tip.text}</p>
                                </div>
                            </div>
                        ))}
                    </div>
                </Card>
            </div>
        </div>
    );
}
