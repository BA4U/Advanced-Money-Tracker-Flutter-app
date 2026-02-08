import { useMemo, useState } from 'react';
import { Card } from '../components/Card';
import { TrendingUp, AlertCircle, Lightbulb } from 'lucide-react';
import type { Transaction } from '../types';
import './CalendarCharts.css';

interface CalendarChartsProps {
    transactions: Transaction[];
    currentDate: Date;
    currencySymbol: string;
}

type FilterType = 'all' | 'income' | 'expense' | 'investment' | 'need' | 'want';

const FILTER_THEMES: Record<FilterType, { color: string; gradient: string }> = {
    all: { color: '#3688FB', gradient: 'rgba(54, 136, 251, 0.2)' },
    income: { color: '#10B981', gradient: 'rgba(16, 185, 129, 0.2)' },
    expense: { color: '#EF4444', gradient: 'rgba(239, 68, 68, 0.2)' },
    investment: { color: '#8B5CF6', gradient: 'rgba(139, 92, 246, 0.2)' },
    need: { color: '#F59E0B', gradient: 'rgba(245, 158, 11, 0.2)' },
    want: { color: '#EC4899', gradient: 'rgba(236, 72, 153, 0.2)' }
};

export function CalendarCharts({ transactions, currentDate }: CalendarChartsProps) {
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

    // 2. SVG Area Chart points with Smoothing
    const { pathData, lineData, gridLines, activeColor } = useMemo(() => {
        const width = 1000;
        const height = 200;
        const padding = 20;
        const chartHeight = height - padding * 2;
        const step = width / (Math.max(dailyData.length - 1, 1));

        const points = dailyData.map((val, i) => ({
            x: i * step,
            y: height - padding - (val / maxValue) * chartHeight
        }));

        const theme = FILTER_THEMES[activeFilter] || FILTER_THEMES.all;

        if (points.length === 0) return { pathData: '', lineData: '', gridLines: [], activeColor: theme.color };

        // Smoothing using Cubic Bezier points
        let dLine = `M ${points[0].x},${points[0].y}`;

        for (let i = 0; i < points.length - 1; i++) {
            const p0 = points[i];
            const p1 = points[i + 1];
            // Control points for smoothness
            const cp1x = p0.x + (p1.x - p0.x) / 2;
            const cp1y = p0.y;
            const cp2x = p0.x + (p1.x - p0.x) / 2;
            const cp2y = p1.y;
            dLine += ` C ${cp1x},${cp1y} ${cp2x},${cp2y} ${p1.x},${p1.y}`;
        }

        const dPath = `${dLine} L ${width},${height} L 0,${height} Z`;

        // Generate horizontal grid lines
        const gridSteps = [0, 0.25, 0.5, 0.75, 1];
        const grid = gridSteps.map(s => ({
            y: height - padding - s * chartHeight,
            label: (s * maxValue).toLocaleString()
        }));

        return { pathData: dPath, lineData: dLine, gridLines: grid, activeColor: theme.color };
    }, [dailyData, maxValue, activeFilter]);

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
                                <stop offset="0%" stopColor={activeColor} stopOpacity="0.2" />
                                <stop offset="100%" stopColor={activeColor} stopOpacity="0" />
                            </linearGradient>
                            <filter id="glow" x="-20%" y="-20%" width="140%" height="140%">
                                <feGaussianBlur stdDeviation="3" result="blur" />
                                <feComposite in="SourceGraphic" in2="blur" operator="over" />
                            </filter>
                        </defs>

                        {/* Grid Lines */}
                        {gridLines.map((g, i) => (
                            <g key={i} className="grid-group">
                                <line x1="0" y1={g.y} x2="1000" y2={g.y} className="grid-line" />
                                <text x="5" y={g.y - 5} className="grid-label">{g.label}</text>
                            </g>
                        ))}

                        <path d={pathData} fill="url(#chartGradient)" />
                        <path
                            d={lineData}
                            fill="none"
                            stroke={activeColor}
                            strokeWidth="3"
                            strokeLinecap="round"
                            strokeLinejoin="round"
                            style={{ filter: 'url(#glow)' }}
                        />

                        {/* Data Markers */}
                        {dailyData.map((val, i) => {
                            if (val === 0) return null;
                            const step = 1000 / (dailyData.length - 1);
                            const x = i * step;
                            const y = 200 - 20 - (val / maxValue) * 160;
                            return (
                                <circle
                                    key={i}
                                    cx={x}
                                    cy={y}
                                    r="4"
                                    fill="white"
                                    stroke={activeColor}
                                    strokeWidth="2"
                                    className="chart-marker"
                                />
                            );
                        })}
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
