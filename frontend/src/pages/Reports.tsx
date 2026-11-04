import { useState, useEffect, useMemo } from 'react';
import clsx from 'clsx';
import { useTranslation } from 'react-i18next';
import { Card } from '../components/Card';
import { Dropdown } from '../components/Dropdown';
import { BarChart3, TrendingUp, Download, Share2, ChevronLeft, ChevronRight, X, Calendar as CalendarIcon } from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { subscribeToTransactions, calculateBalance, getUserProfile, getCurrencySymbol } from '../services/firestore';
import { subscribeToRecurringTransactions } from '../services/automation';
import { generatePDF } from '../utils/pdfExport';
import { CalendarCharts } from './CalendarCharts';
import { CATEGORY_TYPE_INFO } from '../utils/categoryTypes';
import type { Transaction, UserProfile, RecurringTransaction, CategoryType } from '../types';
import './Reports.css';
import './Calendar.css';

export function Reports() {
    const { t } = useTranslation();
    const { user } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [recurringRules, setRecurringRules] = useState<RecurringTransaction[]>([]);
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
    const [calendarDate, setCalendarDate] = useState(new Date());
    const [viewMode, setViewMode] = useState<'trend' | 'calendar'>('calendar');
    const [selectedDayData, setSelectedDayData] = useState<{ date: Date; transactions: Transaction[]; totalExpense: number; totalIncome: number } | null>(null);

    // Filters
    const [dateRange, setDateRange] = useState<'week' | 'month' | 'year' | 'all'>('month');
    const [filterType, setFilterType] = useState<'all' | 'income' | 'expense'>('all');
    const [selectedCategory, setSelectedCategory] = useState<string>('all');

    useEffect(() => {
        if (!user) return;

        getUserProfile(user.uid).then(setUserProfile);

        const workspaceId = activeWorkspace?.id || user.uid;
        const unsubscribe = subscribeToTransactions(workspaceId, (txns) => {
            setTransactions(txns);
        });

        const unsubRecurring = subscribeToRecurringTransactions(workspaceId, (rules) => {
            setRecurringRules(rules);
        });

        return () => {
            unsubscribe();
            unsubRecurring();
        };
    }, [user, activeWorkspace?.id]);

    // Derived State using useMemo
    const processedData = useMemo(() => {
        let result = [...transactions];
        let previousResult = [...transactions];

        const now = new Date();
        const startOfToday = new Date(now.getFullYear(), now.getMonth(), now.getDate());

        let previousStart: Date | null = null;
        let previousEnd: Date | null = null;

        // 1. Date Filter Current Range
        if (dateRange === 'week') {
            const lastWeek = new Date(startOfToday);
            lastWeek.setDate(lastWeek.getDate() - 7);
            result = result.filter(t => t.date >= lastWeek.getTime());

            // Previous: 14 days ago to 7 days ago
            previousStart = new Date(lastWeek);
            previousStart.setDate(previousStart.getDate() - 7);
            previousEnd = new Date(lastWeek);
        } else if (dateRange === 'month') {
            const startOfMonth = new Date(now.getFullYear(), now.getMonth(), 1);
            result = result.filter(t => t.date >= startOfMonth.getTime());

            // Previous: Start of Last Month to Start of This Month
            previousStart = new Date(now.getFullYear(), now.getMonth() - 1, 1);
            previousEnd = new Date(startOfMonth);
        } else if (dateRange === 'year') {
            const startOfYear = new Date(now.getFullYear(), 0, 1);
            result = result.filter(t => t.date >= startOfYear.getTime());

            // Previous: Last Year
            previousStart = new Date(now.getFullYear() - 1, 0, 1);
            previousEnd = new Date(startOfYear);
        }

        // Calculate Income for Currently Selected Period (before applying type/category filters)
        // This is used as the base for income-relative percentages
        const periodFullBalance = calculateBalance(result);

        // Calculate Previous Balance
        let prevBalance = { income: 0, expense: 0, total: 0 };
        if (previousStart && previousEnd) {
            const pStart = previousStart.getTime(); // Copy to primitive to safely use in closure if needed, though mostly fine here
            const pEnd = previousEnd.getTime();
            previousResult = previousResult.filter(t =>
                t.date >= pStart && t.date < pEnd
            );
            // Apply other filters to previous data too
            if (filterType !== 'all') {
                previousResult = previousResult.filter(t => t.type === filterType);
            }
            if (selectedCategory !== 'all') {
                previousResult = previousResult.filter(t => t.category === selectedCategory);
            }
            prevBalance = calculateBalance(previousResult);
        }

        // 2. Type Filter
        if (filterType !== 'all') {
            result = result.filter(t => t.type === filterType);
        }

        // 3. Category Filter
        if (selectedCategory !== 'all') {
            result = result.filter(t => t.category === selectedCategory);
        }

        return {
            filteredTransactions: result,
            balance: calculateBalance(result),
            periodIncome: periodFullBalance.income,
            previousBalance: prevBalance
        };
    }, [transactions, dateRange, filterType, selectedCategory]);

    const { filteredTransactions, balance, periodIncome, previousBalance } = processedData;

    const currencySymbol = getCurrencySymbol(userProfile?.currency || 'INR');

    // Get unique categories for dropdown
    const uniqueCategories = Array.from(new Set(transactions.map(t => t.category))).sort();

    // Get category breakdown from FILTERED data
    const categoryBreakdown = filteredTransactions
        .filter(t => t.type === 'expense')
        .reduce((acc, txn) => {
            const name = txn.category?.trim() ? txn.category : 'Uncategorized';
            acc[name] = (acc[name] || 0) + txn.amount;
            return acc;
        }, {} as Record<string, number>);

    const categoryData = Object.entries(categoryBreakdown)
        .map(([name, amount]) => ({ name, amount }))
        .sort((a, b) => b.amount - a.amount);

    // Calendar Logic
    const getDaysInMonth = (date: Date) => {
        const year = date.getFullYear();
        const month = date.getMonth();
        const days = [];
        const firstDayOfMonth = new Date(year, month, 1);
        const startingDayOfWeek = firstDayOfMonth.getDay();

        for (let i = 0; i < startingDayOfWeek; i++) {
            const day = new Date(year, month, -i);
            days.unshift({ date: day, isCurrentMonth: false });
        }

        const lastDayOfMonth = new Date(year, month + 1, 0);
        for (let i = 1; i <= lastDayOfMonth.getDate(); i++) {
            days.push({ date: new Date(year, month, i), isCurrentMonth: true });
        }

        const totalSlots = Math.ceil(days.length / 7) * 7;
        const remainingSlots = totalSlots - days.length;

        for (let i = 1; i <= remainingSlots; i++) {
            days.push({ date: new Date(year, month + 1, i), isCurrentMonth: false });
        }

        return days;
    };

    const calendarDays = useMemo(() => {
        const rawDays = getDaysInMonth(calendarDate);
        const today = new Date();
        const todayTime = new Date().setHours(0, 0, 0, 0);

        return rawDays.map(dayInfo => {
            const dayStart = new Date(dayInfo.date);
            dayStart.setHours(0, 0, 0, 0);
            const dayTime = dayStart.getTime();

            const dayEnd = new Date(dayInfo.date);
            dayEnd.setHours(23, 59, 59, 999);

            const dayTxns = transactions.filter(t => {
                const tDate = new Date(t.date);
                return tDate >= dayStart && tDate <= dayEnd;
            });

            const dayExpenses = dayTxns.filter(t => t.type === 'expense');
            const dayIncomes = dayTxns.filter(t => t.type === 'income');

            const dayRecurring: RecurringTransaction[] = [];
            if (dayTime > todayTime) {
                recurringRules.forEach(rule => {
                    if (!rule.active) return;
                    const nextDue = new Date(rule.nextDueDate);
                    nextDue.setHours(0, 0, 0, 0);
                    if (nextDue.getTime() === dayTime) {
                        dayRecurring.push(rule);
                    }
                });
            }

            const totalExpense = dayExpenses.reduce((sum, t) => sum + t.amount, 0);
            const totalIncome = dayIncomes.reduce((sum, t) => sum + t.amount, 0);

            const breakdown: Record<CategoryType, number> = {
                need: 0, want: 0, investment: 0, savings: 0,
                salary: 0, freelance: 0, investment_income: 0, gift: 0, other_income: 0
            };

            dayExpenses.forEach(t => {
                if (t.categoryType && CATEGORY_TYPE_INFO[t.categoryType]) {
                    breakdown[t.categoryType] += t.amount;
                } else {
                    breakdown['need'] += t.amount;
                }
            });

            return {
                ...dayInfo,
                isToday: dayInfo.date.getDate() === today.getDate() &&
                    dayInfo.date.getMonth() === today.getMonth() &&
                    dayInfo.date.getFullYear() === today.getFullYear(),
                transactions: dayTxns,
                recurring: dayRecurring,
                totalExpense,
                totalIncome,
                breakdown
            };
        });
    }, [calendarDate, transactions, recurringRules]);

    const monthNames = ["January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
    ];

    const currentMonthSummary = useMemo(() => {
        const start = new Date(calendarDate.getFullYear(), calendarDate.getMonth(), 1);
        const end = new Date(calendarDate.getFullYear(), calendarDate.getMonth() + 1, 0, 23, 59, 59);

        const monthTxns = transactions.filter(t => {
            const tDate = new Date(t.date);
            return tDate >= start && tDate <= end;
        });

        const income = monthTxns.filter(t => t.type === 'income').reduce((sum, t) => sum + t.amount, 0);
        const expense = monthTxns.filter(t => t.type === 'expense').reduce((sum, t) => sum + t.amount, 0);

        return { income, expense, balance: income - expense };
    }, [calendarDate, transactions]);

    const handleDayClick = (dayData: { date: Date; transactions: Transaction[]; totalExpense: number; totalIncome: number }) => {
        if (dayData.transactions.length > 0 || dayData.totalExpense > 0 || dayData.totalIncome > 0) {
            setSelectedDayData(dayData);
        }
    };

    const handleExport = () => {
        if (filteredTransactions.length === 0) return;

        const headers = ['Date', 'Type', 'Category', 'Amount', 'Note'];
        const rows = filteredTransactions.map(t => [
            new Date(t.date).toLocaleDateString(),
            t.type,
            t.category,
            t.amount.toString(),
            `"${(t.note || '').replace(/"/g, '""')}"` // Escape quotes for CSV
        ]);

        const csvContent = [
            headers.join(','),
            ...rows.map(row => row.join(','))
        ].join('\n');

        const blob = new Blob([csvContent], { type: 'text/csv;charset=utf-8;' });
        const url = URL.createObjectURL(blob);
        const link = document.createElement('a');
        link.setAttribute('href', url);
        link.setAttribute('download', `financial_report_${new Date().toISOString().split('T')[0]}.csv`);
        link.style.visibility = 'hidden';
        document.body.appendChild(link);
        link.click();
        document.body.removeChild(link);
    };

    const amountDiff = (current: number, previous: number) => {
        const diff = current - previous;
        const sign = diff >= 0 ? '+' : '';
        // Calculate % change if previous is not 0
        const percent = previous !== 0 ? ((diff / Math.abs(previous)) * 100).toFixed(1) + '%' : 'N/A';
        return `${sign}${currencySymbol}${Math.abs(diff).toLocaleString()} (${percent})`;
    };

    const handleShare = async () => {
        if (filteredTransactions.length === 0) return;

        const text = `Financial Report Summary\n` +
            `Period: ${dateRange === 'all' ? 'All Time' : dateRange}\n` +
            `Transactions: ${filteredTransactions.length}\n` +
            `Net Balance: ${currencySymbol}${balance.total.toLocaleString()}\n` +
            `Income: ${currencySymbol}${balance.income.toLocaleString()}\n` +
            `Expense: ${currencySymbol}${balance.expense.toLocaleString()}`;

        if (navigator.share) {
            try {
                await navigator.share({
                    title: 'Financial Report',
                    text: text,
                });
            } catch (err) {
                console.error('Error sharing:', err);
            }
        } else {
            // Fallback: Copy to clipboard
            try {
                await navigator.clipboard.writeText(text);
                alert('Report summary copied to clipboard!');
            } catch (err) {
                console.error('Failed to copy', err);
            }
        }
    };

    const handleGeneratePDF = () => {
        if (!userProfile) return;
        generatePDF(transactions, userProfile, currencySymbol, dateRange);
    };

    return (
        <div className="reports-page">
            <div className="page-header">
                <div>
                    <p className="page-subtitle">{t('reports.subtitle', { defaultValue: 'Financial insights at a glance' })}</p>
                </div>
                <div className="flex gap-2 relative">
                    <Dropdown
                        label="Export Report"
                        icon={Download}
                        disabled={transactions.length === 0}
                        onSelect={(value) => {
                            if (value === 'pdf') handleGeneratePDF();
                            else if (value === 'share') handleShare();
                            else if (value === 'excel') handleExport(); // CSV/Excel logic
                        }}
                        options={[
                            { label: 'Download Summary PDF', value: 'pdf', icon: Download },
                            { label: 'Export Excel / CSV', value: 'excel', icon: BarChart3 },
                            { label: 'Share Report', value: 'share', icon: Share2 },
                        ]}
                    />
                </div>
            </div>

            {/* Filter Bar */}
            <Card className="filter-bar animate-fade-in">
                <div className="filter-group">
                    <label>{t('reports.timeRange', { defaultValue: 'Time Range' })}</label>
                    <select value={dateRange} onChange={(e) => setDateRange(e.target.value as 'week' | 'month' | 'year' | 'all')}>
                        <option value="week">{t('reports.last7Days', { defaultValue: 'Last 7 Days' })}</option>
                        <option value="month">{t('reports.thisMonth', { defaultValue: 'This Month' })}</option>
                        <option value="year">{t('reports.thisYear', { defaultValue: 'This Year' })}</option>
                        <option value="all">{t('reports.allTime', { defaultValue: 'All Time' })}</option>
                    </select>
                </div>
                <div className="filter-group">
                    <label>{t('reports.type', { defaultValue: 'Type' })}</label>
                    <select value={filterType} onChange={(e) => setFilterType(e.target.value as 'all' | 'income' | 'expense')}>
                        <option value="all">{t('reports.allTransactions', { defaultValue: 'All Transactions' })}</option>
                        <option value="income">{t('reports.incomeOnly', { defaultValue: 'Income Only' })}</option>
                        <option value="expense">{t('reports.expenseOnly', { defaultValue: 'Expense Only' })}</option>
                    </select>
                </div>
                <div className="filter-group">
                    <label>{t('reports.category', { defaultValue: 'Category' })}</label>
                    <select value={selectedCategory} onChange={(e) => setSelectedCategory(e.target.value)}>
                        <option value="all">{t('reports.allCategories', { defaultValue: 'All Categories' })}</option>
                        {uniqueCategories.map(cat => (
                            <option key={cat} value={cat}>{cat}</option>
                        ))}
                    </select>
                </div>
            </Card>

            {/* View Toggle */}
            <div className="view-toggle-container">
                <div className="view-toggle" role="tablist">
                    <button
                        type="button"
                        role="tab"
                        aria-selected={viewMode === 'calendar'}
                        className={clsx('view-toggle-btn', viewMode === 'calendar' && 'active')}
                        onClick={() => setViewMode('calendar')}
                    >
                        <CalendarIcon size={18} />
                        <span>Calendar</span>
                    </button>
                    <button
                        type="button"
                        role="tab"
                        aria-selected={viewMode === 'trend'}
                        className={clsx('view-toggle-btn', viewMode === 'trend' && 'active')}
                        onClick={() => setViewMode('trend')}
                    >
                        <TrendingUp size={18} />
                        <span>Trend</span>
                    </button>
                </div>
            </div>

            {viewMode === 'trend' ? (
                <CalendarCharts
                    transactions={transactions}
                    currentDate={new Date()}
                    currencySymbol={currencySymbol}
                />
            ) : (
                <div className="calendar-view">
                    <div className="calendar-summary-section">
                        <div className="summary-card-small">
                            <span className="summary-label">Monthly Income</span>
                            <span className="summary-amount income">
                                {currencySymbol}{((currentMonthSummary?.income) || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                            </span>
                        </div>
                        <div className="summary-card-small">
                            <span className="summary-label">Monthly Expenses</span>
                            <span className="summary-amount expense">
                                {currencySymbol}{((currentMonthSummary?.expense) || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                            </span>
                        </div>
                        <div className="summary-card-small">
                            <span className="summary-label">Remaining Balance</span>
                            <span className="summary-amount">
                                {currencySymbol}{((currentMonthSummary?.balance) || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                            </span>
                        </div>
                    </div>

                    <Card className="calendar-container">
                        <div className="calendar-header-controls">
                            <button onClick={() => setCalendarDate(new Date(calendarDate.getFullYear(), calendarDate.getMonth() - 1, 1))} className="calendar-nav-btn">
                                <ChevronLeft size={24} />
                            </button>
                            <div className="current-month">
                                {monthNames[calendarDate.getMonth()]} {calendarDate.getFullYear()}
                            </div>
                            <button onClick={() => setCalendarDate(new Date(calendarDate.getFullYear(), calendarDate.getMonth() + 1, 1))} className="calendar-nav-btn">
                                <ChevronRight size={24} />
                            </button>
                        </div>

                        <div className="calendar-grid">
                            {['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'].map(day => (
                                <div key={day} className="weekday-header">{day}</div>
                            ))}

                            {calendarDays.map((day, idx) => (
                                <div
                                    key={idx}
                                    className={`calendar-cell ${day.isCurrentMonth ? '' : 'other-month'} ${day.isToday ? 'today' : ''} ${day.totalExpense > 0 || day.totalIncome > 0 ? 'has-data' : ''}`}
                                    onClick={() => handleDayClick(day)}
                                >
                                    <div className="day-number">
                                        <span>{day.date.getDate()}</span>
                                    </div>

                                    {(day.totalExpense > 0 || day.totalIncome > 0) && (
                                        <div className="daily-summary">
                                            <div className="daily-amounts">
                                                {day.totalIncome > 0 && (
                                                    <div className="daily-income">
                                                        +{currencySymbol}{((day.totalIncome) || 0).toLocaleString('en-IN', { maximumFractionDigits: 0 })}
                                                    </div>
                                                )}
                                                {day.totalExpense > 0 && (
                                                    <div className="daily-expense">
                                                        -{currencySymbol}{((day.totalExpense) || 0).toLocaleString('en-IN', { maximumFractionDigits: 0 })}
                                                    </div>
                                                )}
                                            </div>
                                            <div className="category-bars">
                                                {(Object.keys(day.breakdown) as CategoryType[]).map(type => {
                                                    if (day.breakdown[type] > 0) {
                                                        const percentage = Math.min((day.breakdown[type] / day.totalExpense) * 100, 100);
                                                        const catInfo = CATEGORY_TYPE_INFO[type] || CATEGORY_TYPE_INFO['need'];
                                                        return (
                                                            <div
                                                                key={type}
                                                                className="category-bar"
                                                                style={{
                                                                    backgroundColor: catInfo.color,
                                                                    width: `${percentage}%`
                                                                }}
                                                                title={`${catInfo.label}: ${currencySymbol}${day.breakdown[type]}`}
                                                            />
                                                        );
                                                    }
                                                    return null;
                                                })}
                                            </div>
                                        </div>
                                    )}

                                    {day.recurring.length > 0 && (
                                        <div className="recurring-preview">
                                            {day.recurring.map(rule => (
                                                <div key={rule.id} className="recurring-item" title={`Upcoming: ${rule.description} (${currencySymbol}${rule.amount})`}>
                                                    <span className="recurring-dot" style={{ backgroundColor: rule.type === 'income' ? '#10B981' : '#EF4444' }}></span>
                                                    <span className="recurring-amount">{currencySymbol}{rule.amount}</span>
                                                </div>
                                            ))}
                                        </div>
                                    )}
                                </div>
                            ))}
                        </div>
                    </Card>
                </div>
            )}

            {selectedDayData && (
                <div className="day-popup-overlay" onClick={() => setSelectedDayData(null)}>
                    <div className="day-popup animate-pop-in" onClick={(e) => e.stopPropagation()}>
                        <div className="day-popup-header">
                            <div className="title-area">
                                <span className="day-label">{selectedDayData.date.toLocaleDateString('en-US', { weekday: 'short' })}</span>
                                <h3>{selectedDayData.date.toLocaleDateString('en-US', { month: 'long', day: 'numeric', year: 'numeric' })}</h3>
                            </div>
                            <button className="close-btn" onClick={() => setSelectedDayData(null)}>
                                <X size={20} />
                            </button>
                        </div>

                        <div className="day-popup-summary-grid">
                            <div className="summary-box income">
                                <TrendingUp size={16} />
                                <div className="box-content">
                                    <span className="label">Total Income</span>
                                    <span className="value">+{currencySymbol}{selectedDayData.totalIncome.toLocaleString()}</span>
                                </div>
                            </div>
                            <div className="summary-box expense">
                                <BarChart3 size={16} />
                                <div className="box-content">
                                    <span className="label">Total Spent</span>
                                    <span className="value">-{currencySymbol}{selectedDayData.totalExpense.toLocaleString()}</span>
                                </div>
                            </div>
                        </div>

                        <div className="popup-section-title">Transactions Breakdown</div>
                        <div className="day-popup-transactions custom-scrollbar">
                            {selectedDayData.transactions.length > 0 ? (
                                selectedDayData.transactions.map((t, idx) => (
                                    <div key={idx} className={clsx('popup-txn-item', t.type)}>
                                        <div className="txn-main-info">
                                            <div className="txn-category-row">
                                                <span className="txn-cat">{t.category}</span>
                                                <span className="txn-type-tag">{t.categoryType || (t.type === 'income' ? 'Salary' : 'Need')}</span>
                                            </div>
                                            {t.note && <span className="txn-note-text">{t.note}</span>}
                                        </div>
                                        <span className="txn-val">
                                            {t.type === 'income' ? '+' : '-'}{currencySymbol}{t.amount.toLocaleString()}
                                        </span>
                                    </div>
                                ))
                            ) : (
                                <div className="empty-popup-state">No transactions recorded</div>
                            )}
                        </div>
                    </div>
                </div>
            )}

            <div className="reports-grid animate-fade-in delay-100">
                {/* Net Savings Card */}
                <Card className="summary-card">
                    <div className="card-header">
                        <BarChart3 className="card-icon" />
                        <span>Net Savings</span>
                    </div>
                    <p className="card-value" style={{ color: (balance?.total || 0) >= 0 ? '#10b981' : '#ef4444' }}>
                        {currencySymbol}{((balance?.total) || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                    </p>
                    {dateRange !== 'all' && (
                        <div className={`trend-indicator ${(balance?.total || 0) >= (previousBalance?.total || 0) ? 'positive' : 'negative'}`}>
                            {(balance?.total || 0) >= (previousBalance?.total || 0) ? '↑' : '↓'} {amountDiff((balance?.total || 0), (previousBalance?.total || 0))} vs prev
                        </div>
                    )}
                </Card>

                {/* Quick Stats - Transactions Count */}
                <Card className="summary-card">
                    <div className="card-header">
                        <TrendingUp className="card-icon" />
                        <span>Transactions</span>
                    </div>
                    <p className="card-value">{filteredTransactions.length}</p>
                    <div className="trend-indicator positive">
                        {filteredTransactions.length > 0 ? 'Showing filtered results' : 'No transactions found'}
                    </div>
                </Card>

                {/* Category Breakdown */}
                <Card className="chart-card">
                    <div className="flex items-center justify-between mb-6">
                        <h3 className="m-0 text-lg font-bold">Top Spending Categories</h3>
                        <div className="text-xs text-secondary bg-white/5 px-2 py-1 rounded">
                            {categoryData.length} Categories
                        </div>
                    </div>

                    {categoryData.length === 0 ? (
                        <div className="flex flex-col items-center justify-center py-10 opacity-50">
                            <BarChart3 size={40} className="mb-2" />
                            <p className="empty-text">No expense data yet</p>
                        </div>
                    ) : (
                        <div className="category-bars space-y-5">
                            {categoryData.map((cat, idx) => {
                                const percentage = periodIncome > 0
                                    ? (cat.amount / periodIncome) * 100
                                    : 0;
                                const colors = ['#3688FB', '#10B981', '#8B5CF6', '#F59E0B', '#EC4899'];
                                const color = colors[idx % colors.length];

                                return (
                                    <div key={cat.name} className="category-bar-item group">
                                        <div className="flex items-center justify-between mb-2">
                                            <div className="flex items-center gap-2">
                                                <div
                                                    className="w-2 h-2 rounded-full"
                                                    style={{ backgroundColor: color, boxShadow: `0 0 8px ${color}` } as React.CSSProperties}
                                                />
                                                <span className="font-semibold text-sm group-hover:text-primary transition-colors">
                                                    {cat.name}
                                                </span>
                                            </div>
                                            <div className="text-right">
                                                <div className="font-bold text-sm">
                                                    {currencySymbol}{cat.amount.toLocaleString()}
                                                </div>
                                                <div className="text-[10px] text-secondary">
                                                    {percentage.toFixed(1)}% of income
                                                </div>
                                            </div>
                                        </div>
                                        <div className="h-2 bg-white/5 rounded-full overflow-hidden">
                                            <div
                                                className="h-full transition-all duration-1000 ease-out"
                                                style={{
                                                    width: `${percentage}%`,
                                                    background: `linear-gradient(90deg, ${color}, ${color}dd)`,
                                                    boxShadow: `0 0 10px ${color}44`
                                                }}
                                            />
                                        </div>
                                    </div>
                                );
                            })}
                        </div>
                    )}
                </Card>

                {/* Monthly Trend */}
                <Card className="chart-card">
                    <h3>Average Transaction</h3>
                    <div className="trend-stats">
                        <div className="trend-item">
                            <span className="trend-label">Average Amount</span>
                            <span className="trend-value">
                                {currencySymbol}{filteredTransactions.length > 0
                                    ? ((Math.abs(balance.income) + Math.abs(balance.expense)) / filteredTransactions.length).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })
                                    : '0.00'}
                            </span>
                        </div>
                        <div className="trend-item">
                            <span className="trend-label">Period</span>
                            <span className="trend-value">{dateRange === 'week' ? 'Last 7 Days' : dateRange === 'month' ? 'This Month' : dateRange === 'year' ? 'This Year' : 'All Time'}</span>
                        </div>
                    </div>
                </Card>
            </div>
        </div>
    );
}
