import { useState, useEffect, useMemo } from 'react';
import { ChevronLeft, ChevronRight } from 'lucide-react';
import { Card } from '../components/Card';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { subscribeToTransactions, getCurrencySymbol, getUserProfile } from '../services/firestore';
import { subscribeToRecurringTransactions } from '../services/automation';
import { CATEGORY_TYPE_INFO } from '../utils/categoryTypes';
import type { Transaction, CategoryType, UserProfile, RecurringTransaction } from '../types';
import './Calendar.css';

interface DayData {
    date: Date;
    isCurrentMonth: boolean;
    isToday: boolean;
    transactions: Transaction[];
    recurring: RecurringTransaction[];
    totalExpense: number;
    totalIncome: number;
    breakdown: Record<CategoryType, number>;
}

export function Calendar() {
    const { user } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const [currentDate, setCurrentDate] = useState(new Date());
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [recurringRules, setRecurringRules] = useState<RecurringTransaction[]>([]);
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);

    useEffect(() => {
        if (!user) return;

        getUserProfile(user.uid).then(setUserProfile);

        const workspaceId = activeWorkspace?.id || user.uid;

        const unsubTxns = subscribeToTransactions(workspaceId, (txns) => {
            setTransactions(txns);
        });

        const unsubRecurring = subscribeToRecurringTransactions(workspaceId, (rules) => {
            setRecurringRules(rules);
        });

        return () => {
            unsubTxns();
            unsubRecurring();
        };
    }, [user, activeWorkspace?.id]);

    const currencySymbol = getCurrencySymbol(userProfile?.currency || 'INR');

    // Calendar logic helpers
    const getDaysInMonth = (date: Date) => {
        const year = date.getFullYear();
        const month = date.getMonth();
        const days = [];

        // First day of the month
        const firstDayOfMonth = new Date(year, month, 1);
        const startingDayOfWeek = firstDayOfMonth.getDay(); // 0 = Sunday

        // Days from previous month to fill the first row
        for (let i = 0; i < startingDayOfWeek; i++) {
            const day = new Date(year, month, -i); // Works to get prev month days
            days.unshift({ date: day, isCurrentMonth: false });
        }

        // Days of current month
        const lastDayOfMonth = new Date(year, month + 1, 0);
        for (let i = 1; i <= lastDayOfMonth.getDate(); i++) {
            days.push({ date: new Date(year, month, i), isCurrentMonth: true });
        }

        // Days from next month to fill the last row
        const totalSlots = Math.ceil(days.length / 7) * 7;
        const remainingSlots = totalSlots - days.length;

        for (let i = 1; i <= remainingSlots; i++) {
            days.push({ date: new Date(year, month + 1, i), isCurrentMonth: false });
        }

        return days;
    };

    const calendarDays = useMemo(() => {
        const rawDays = getDaysInMonth(currentDate);
        const today = new Date();
        const todayTime = new Date().setHours(0, 0, 0, 0);

        return rawDays.map(dayInfo => {
            const dayStart = new Date(dayInfo.date);
            dayStart.setHours(0, 0, 0, 0);
            const dayTime = dayStart.getTime();

            const dayEnd = new Date(dayInfo.date);
            dayEnd.setHours(23, 59, 59, 999);

            // 1. Existing Transactions
            const dayTxns = transactions.filter(t => {
                const tDate = new Date(t.date);
                return tDate >= dayStart && tDate <= dayEnd;
            });

            const dayExpenses = dayTxns.filter(t => t.type === 'expense');
            const dayIncomes = dayTxns.filter(t => t.type === 'income');

            // 2. Projected Recurring Transactions (Future Only)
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
                need: 0,
                want: 0,
                investment: 0,
                savings: 0,
                salary: 0,
                freelance: 0,
                investment_income: 0,
                gift: 0,
                other_income: 0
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
            } as DayData;
        });
    }, [currentDate, transactions, recurringRules]);

    const nextMonth = () => {
        setCurrentDate(new Date(currentDate.getFullYear(), currentDate.getMonth() + 1, 1));
    };

    const prevMonth = () => {
        setCurrentDate(new Date(currentDate.getFullYear(), currentDate.getMonth() - 1, 1));
    };

    const monthNames = ["January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
    ];

    const currentMonthSummary = useMemo(() => {
        const start = new Date(currentDate.getFullYear(), currentDate.getMonth(), 1);
        const end = new Date(currentDate.getFullYear(), currentDate.getMonth() + 1, 0, 23, 59, 59);

        const monthTxns = transactions.filter(t => {
            const tDate = new Date(t.date);
            return tDate >= start && tDate <= end;
        });

        const income = monthTxns
            .filter(t => t.type === 'income')
            .reduce((sum, t) => sum + t.amount, 0);

        const expense = monthTxns
            .filter(t => t.type === 'expense')
            .reduce((sum, t) => sum + t.amount, 0);

        return {
            income,
            expense,
            balance: income - expense
        };
    }, [currentDate, transactions]);

    return (
        <div className="calendar-page">
            <div className="page-header">
                <div>
                    <h1>Expense Calendar</h1>
                    <p className="page-subtitle">Track your daily spending habits</p>
                </div>
            </div>

            <div className="calendar-summary">
                <div className="summary-card">
                    <span className="summary-label">Monthly Income</span>
                    <span className="summary-amount income">
                        {currencySymbol}{((currentMonthSummary?.income) || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                    </span>
                </div>
                <div className="summary-card">
                    <span className="summary-label">Monthly Expenses</span>
                    <span className="summary-amount expense">
                        {currencySymbol}{((currentMonthSummary?.expense) || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                    </span>
                </div>
                <div className="summary-card">
                    <span className="summary-label">Remaining Balance</span>
                    <span className="summary-amount">
                        {currencySymbol}{((currentMonthSummary?.balance) || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                    </span>
                </div>
            </div>

            <Card className="calendar-container">
                <div className="calendar-header-controls">
                    <button onClick={prevMonth} className="calendar-nav-btn">
                        <ChevronLeft size={24} />
                    </button>
                    <div className="current-month">
                        {monthNames[currentDate.getMonth()]} {currentDate.getFullYear()}
                    </div>
                    <button onClick={nextMonth} className="calendar-nav-btn">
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
                            className={`calendar-cell ${day.isCurrentMonth ? '' : 'other-month'} ${day.isToday ? 'today' : ''} ${day.totalExpense > 0 ? 'has-data' : ''}`}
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
    );
}
