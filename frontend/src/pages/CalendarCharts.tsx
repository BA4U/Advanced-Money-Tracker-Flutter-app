import { useMemo, useState } from 'react';
import { Card } from '../components/Card';
import { TrendingUp } from 'lucide-react';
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
    const [timeRange, setTimeRange] = useState<'week' | 'month'>('week');
    const [selectedDay, setSelectedDay] = useState<number | null>(null);

    // 1. Filtered Daily Data
    const dailyData = useMemo(() => {
        let daysCount = 0;
        let start: Date;

        if (timeRange === 'week') {
            daysCount = 7;
            start = new Date();
            start.setDate(start.getDate() - 6);
            start.setHours(0, 0, 0, 0);
        } else {
            daysCount = new Date(currentDate.getFullYear(), currentDate.getMonth() + 1, 0).getDate();
            start = new Date(currentDate.getFullYear(), currentDate.getMonth(), 1);
        }

        const data = new Array(daysCount).fill(0).map(() => ({
            amount: 0,
            transactions: [] as Transaction[]
        }));

        const end = timeRange === 'week'
            ? new Date()
            : new Date(currentDate.getFullYear(), currentDate.getMonth() + 1, 0, 23, 59, 59);

        transactions.forEach(t => {
            const tDate = new Date(t.date);
            if (tDate >= start && tDate <= end) {
                let dayIndex: number;
                if (timeRange === 'week') {
                    const diffTime = tDate.getTime() - start.getTime();
                    dayIndex = Math.floor(diffTime / (1000 * 60 * 60 * 24));
                } else {
                    dayIndex = tDate.getDate() - 1;
                }

                if (dayIndex >= 0 && dayIndex < daysCount) {
                    let matchesFilter = false;
                    if (activeFilter === 'all') matchesFilter = true;
                    else if (activeFilter === 'income' && t.type === 'income') matchesFilter = true;
                    else if (activeFilter === 'expense' && t.type === 'expense') matchesFilter = true;
                    else if (activeFilter === t.categoryType) matchesFilter = true;

                    if (matchesFilter) {
                        data[dayIndex].amount += t.amount;
                        data[dayIndex].transactions.push(t);
                    }
                }
            }
        });

        return data;
    }, [transactions, currentDate, activeFilter, timeRange]);

    const maxValue = Math.max(...dailyData.map(d => d.amount), 100);

    // 2. SVG Area Chart points with Smoothing
    const { pathData, lineData, gridLines, activeColor, points } = useMemo(() => {
        const width = 1000;
        const height = 250;
        const paddingLeft = 55;
        const paddingBottom = 40;
        const paddingTop = 25;
        const chartWidth = width - paddingLeft - 20;
        const chartHeight = height - paddingTop - paddingBottom;

        const step = chartWidth / (Math.max(dailyData.length - 1, 1));

        const points = dailyData.map((d, i) => ({
            x: paddingLeft + i * step,
            y: height - paddingBottom - (d.amount / maxValue) * chartHeight
        }));

        const theme = FILTER_THEMES[activeFilter] || FILTER_THEMES.all;

        if (points.length === 0) return { pathData: '', lineData: '', gridLines: [], activeColor: theme.color, points: [] };

        // Smoothing using Cubic Bezier points
        let dLine = `M ${points[0].x},${points[0].y}`;

        for (let i = 0; i < points.length - 1; i++) {
            const p0 = points[i];
            const p1 = points[i + 1];
            const cp1x = p0.x + (p1.x - p0.x) / 2;
            const cp1y = p0.y;
            const cp2x = p0.x + (p1.x - p0.x) / 2;
            const cp2y = p1.y;
            dLine += ` C ${cp1x},${cp1y} ${cp2x},${cp2y} ${p1.x},${p1.y}`;
        }

        const dPath = `${dLine} L ${paddingLeft + chartWidth},${height - paddingBottom} L ${paddingLeft},${height - paddingBottom} Z`;

        // Generate horizontal grid lines
        const gridSteps = [0, 0.5, 1];
        const grid = gridSteps.map(s => ({
            y: height - paddingBottom - s * chartHeight,
            label: Math.round(s * maxValue).toLocaleString()
        }));

        return { pathData: dPath, lineData: dLine, gridLines: grid, activeColor: theme.color, points };
    }, [dailyData, maxValue, activeFilter]);

    const xAxisLabels = useMemo(() => {
        if (timeRange === 'week') {
            const days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
            const today = new Date();
            const labels = [];
            for (let i = 6; i >= 0; i--) {
                const d = new Date(today);
                d.setDate(d.getDate() - i);
                labels.push(days[d.getDay()]);
            }
            return labels;
        } else {
            return ['1st', '10th', '20th', `${dailyData.length}th`];
        }
    }, [timeRange, dailyData.length]);

    return (
        <div className="calendar-charts-section">
            <Card className="chart-card wide-card">
                <div className="chart-header">
                    <div className="chart-title">
                        <div className="flex items-center gap-3">
                            <TrendingUp className="text-primary" size={20} />
                            <h3>Financial Trend</h3>
                        </div>
                        <div className="time-range-toggle">
                            <button
                                className={timeRange === 'week' ? 'active' : ''}
                                onClick={() => setTimeRange('week')}
                            >
                                Week
                            </button>
                            <button
                                className={timeRange === 'month' ? 'active' : ''}
                                onClick={() => setTimeRange('month')}
                            >
                                Month
                            </button>
                        </div>
                    </div>
                    <div className="filter-chips">
                        {(['all', 'income', 'expense', 'investment', 'need'] as FilterType[]).map(f => (
                            <button
                                key={f}
                                className={`filter-chip ${activeFilter === f ? 'active' : f}`}
                                onClick={() => setActiveFilter(f)}
                                style={activeFilter === f ? { backgroundColor: FILTER_THEMES[f].color, borderColor: FILTER_THEMES[f].color } : {}}
                            >
                                {f.charAt(0).toUpperCase() + f.slice(1)}
                            </button>
                        ))}
                    </div>
                </div>

                <div className="trend-chart-container" onClick={() => setSelectedDay(null)}>
                    <svg viewBox="0 0 1000 250" preserveAspectRatio="xMidYMid meet" className="area-chart">
                        <defs>
                            <linearGradient id="chartGradient" x1="0" y1="0" x2="0" y2="1">
                                <stop offset="0%" stopColor={activeColor} stopOpacity="0.25" />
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
                                <line x1="50" y1={g.y} x2="980" y2={g.y} className="grid-line" />
                                <text x="42" y={g.y + 4} className="grid-label" textAnchor="end">{g.label}</text>
                            </g>
                        ))}

                        <path d={pathData} fill="url(#chartGradient)" />
                        <path
                            d={lineData}
                            fill="none"
                            stroke={activeColor}
                            strokeWidth="4"
                            strokeLinecap="round"
                            strokeLinejoin="round"
                            style={{ filter: 'url(#glow)' }}
                        />

                        {/* Data Markers */}
                        {points.map((p, i) => {
                            if (dailyData[i].amount === 0) return null;

                            return (
                                <g
                                    key={i}
                                    className={`marker-group ${selectedDay === i ? 'selected' : ''}`}
                                    onClick={(e) => {
                                        e.stopPropagation();
                                        setSelectedDay(i);
                                    }}
                                >
                                    <circle
                                        cx={p.x}
                                        cy={p.y}
                                        r={selectedDay === i ? "8" : "5"}
                                        fill={selectedDay === i ? activeColor : "white"}
                                        stroke={activeColor}
                                        strokeWidth="2"
                                        className="chart-marker"
                                    />
                                </g>
                            );
                        })}
                    </svg>

                    {/* Tooltip */}
                    {selectedDay !== null && dailyData[selectedDay].transactions.length > 0 && (
                        <div className="chart-tooltip animate-scale-in" onClick={(e) => e.stopPropagation()}>
                            <div className="tooltip-header" style={{ color: activeColor }}>
                                <strong>{dailyData[selectedDay].amount.toLocaleString()}</strong>
                                <span>{new Date(dailyData[selectedDay].transactions[0].date).toLocaleDateString()}</span>
                            </div>
                            <div className="tooltip-body">
                                {dailyData[selectedDay].transactions.slice(0, 3).map((t, idx) => (
                                    <div key={idx} className="tooltip-txn">
                                        <div className="txn-title">
                                            <span>{t.category}</span>
                                            <span className={t.type === 'income' ? 'text-income' : 'text-expense'}>
                                                {t.type === 'income' ? '+' : '-'}{t.amount}
                                            </span>
                                        </div>
                                        {t.note && <p className="txn-note">{t.note}</p>}
                                    </div>
                                ))}
                                {dailyData[selectedDay].transactions.length > 3 && (
                                    <p className="more-txns">+{dailyData[selectedDay].transactions.length - 3} more</p>
                                )}
                            </div>
                        </div>
                    )}

                    <div className="chart-x-axis">
                        {xAxisLabels.map((lbl, i) => (
                            <span key={i}>{lbl}</span>
                        ))}
                    </div>
                </div>
            </Card>
        </div>
    );
}
