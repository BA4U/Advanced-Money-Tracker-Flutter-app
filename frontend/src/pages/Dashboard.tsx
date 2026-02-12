import { useState, useEffect } from 'react';
import { useTranslation } from 'react-i18next';
import { useNavigate } from 'react-router-dom';
import {
    TrendingUp,
    TrendingDown,
} from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import { Card } from '../components/Card';
import { Button } from '../components/Button';
import { PieChart } from '../components/PieChart';
import { TransactionModal } from '../components/TransactionModal';
import { FixedMonthlyStats } from '../components/FixedMonthlyStats';
import { SmartAiInput } from '../components/SmartAiInput';
import { GoalReminderWidget } from '../components/GoalReminderWidget';
import { StreakCard } from '../components/StreakCard';

import {
    addTransaction,
    getCategoryTypeBreakdown,
    getUserProfile,
    getCurrencySymbol,
    getProjectedEOMBalance,
    subscribeToTransactions,
    calculateBalance,
    subscribeToCategories,
    calculateNoSpendStreak
} from '../services/firestore';
import {
    checkAndProcessRecurringTransactions,
    getRecurringTransactions
} from '../services/automation';
import { getGoals } from '../services/goals';
import { checkBudgetAlerts } from '../services/budgetMonitor';

import type { Transaction, UserProfile, RecurringTransaction, Goal, Category } from '../types';
import { CATEGORY_TYPE_INFO } from '../utils/categoryTypes';
import clsx from 'clsx';
import './Dashboard.css';
import '../components/PieChart.css';

export function Dashboard() {
    const { t } = useTranslation();
    const { user } = useAuth();
    const navigate = useNavigate();
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [balance, setBalance] = useState({ income: 0, expense: 0, total: 0 });
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
    const [showAddModal, setShowAddModal] = useState(false);
    const [modalType, setModalType] = useState<'income' | 'expense' | undefined>(undefined);
    const [voiceData, setVoiceData] = useState<Partial<Transaction> | undefined>(undefined); // Store parsed voice data
    const [showReportModal, setShowReportModal] = useState(false);
    const [timeRange, setTimeRange] = useState<'week' | 'month' | 'all'>('month');
    const [recurringRules, setRecurringRules] = useState<RecurringTransaction[]>([]);
    const [goals, setGoals] = useState<Goal[]>([]);
    const [categories, setCategories] = useState<Category[]>([]);
    const [projection, setProjection] = useState<{ projectedBalance: number; projectedSavings: number; daysRemaining: number } | null>(null);
    const [streak, setStreak] = useState(0);

    const handleAddIncome = () => {
        setModalType('income');
        setVoiceData(undefined);
        setShowAddModal(true);
    };

    const handleAddExpense = () => {
        setModalType('expense');
        setVoiceData(undefined);
        setShowAddModal(true);
    };

    const handleVoiceTransaction = async (data: Partial<Transaction> & { type?: string; category?: string; amount?: number; note?: string; date?: string | number }) => {
        // Auto-save if we have the minimum required fields
        if (data.amount && data.category && data.type) {
            try {
                // Construct transaction object
                const newTxn = {
                    amount: data.amount,
                    category: data.category,
                    type: data.type as 'income' | 'expense',
                    // simple heuristic: default to 'need' for income as it's not strictly categorized by need/want
                    categoryType: 'need' as const,
                    note: data.note || '',
                    date: data.date ? new Date(data.date).getTime() : Date.now()
                };

                // Add directly to Firestore
                await addTransaction(user!.uid, newTxn);

                // Let's reset state just in case
                setVoiceData(undefined);
                setModalType(undefined);
                setShowAddModal(false);

            } catch (error) {
                console.error("Auto-save failed:", error);
                // Fallback to manual entry on error
                setVoiceData(data);
                setModalType(data.type || 'expense');
                setShowAddModal(true);
            }
        } else {
            // Missing details, open modal for manual completion
            setVoiceData(data);
            setModalType(data.type || 'expense');
            setShowAddModal(true);
        }
    };

    const handleGenerateReport = async (period: 'week' | 'month' | 'all') => {
        setShowReportModal(false);
        try {
            // Dynamic import to avoid bundling issues
            const { generatePDF } = await import('../utils/pdfExport');
            generatePDF(transactions, userProfile, currencySymbol, period);
        } catch (error) {
            console.error('Error generating report:', error);
            alert('Failed to generate report. Please try again.');
        }
    };

    useEffect(() => {
        if (!user) return;

        // Fetch user profile for currency settings
        getUserProfile(user.uid).then(setUserProfile);

        // Fetch recurring rules for Analytics
        getRecurringTransactions(user.uid).then(setRecurringRules);

        // Run automation check
        checkAndProcessRecurringTransactions(user.uid).then(processed => {
            if (processed.length > 0) {
                // Ideally show a toast here
                console.log('Processed recurring transactions:', processed);
            }
        });

        // Fetch goals
        getGoals(user.uid).then(setGoals);

        // Subscribe to categories for budget monitoring
        const unsubCategories = subscribeToCategories(user.uid, setCategories);

        const unsubTxns = subscribeToTransactions(user.uid, (txns: Transaction[]) => {
            setTransactions(txns);
            const newBalance = calculateBalance(txns);
            setBalance(newBalance);
        });

        return () => {
            unsubCategories();
            unsubTxns();
        };
    }, [user]);

    // Keyboard shortcut: Ctrl+N to add new transaction
    useEffect(() => {
        const handleKeyDown = (e: KeyboardEvent) => {
            if ((e.ctrlKey || e.metaKey) && e.key === 'n') {
                e.preventDefault();
                setShowAddModal(true);
            }
        };

        window.addEventListener('keydown', handleKeyDown);
        return () => window.removeEventListener('keydown', handleKeyDown);
    }, []);

    // Budget Monitoring & AI Alerts
    useEffect(() => {
        if (user && transactions.length > 0 && categories.length > 0) {
            checkBudgetAlerts(user.uid, transactions, categories, recurringRules);
        }
    }, [user, transactions, categories, recurringRules]);

    useEffect(() => {
        if (transactions.length > 0) {
            const proj = getProjectedEOMBalance(balance.total, transactions, recurringRules);
            setProjection(proj);

            const currentStreak = calculateNoSpendStreak(transactions);
            setStreak(currentStreak);
        }
    }, [transactions, recurringRules, balance.total]);

    const recentTransactions = transactions.slice(0, 4);
    const currencySymbol = getCurrencySymbol(userProfile?.currency || 'INR');

    // Dynamic Greeting Helper
    const getGreeting = () => {
        if (!user?.displayName) return { prefix: t('nav.dashboard'), name: '' };
        const hour = new Date().getHours();
        const firstName = user.displayName.split(' ')[0];
        let prefix = '';
        if (hour < 12) prefix = 'Good morning';
        else if (hour < 18) prefix = 'Good afternoon';
        else prefix = 'Good evening';

        return { prefix: `${prefix},`, name: firstName };
    };

    const rangeTransactions = timeRange === 'all'
        ? transactions  // All transactions
        : timeRange === 'week'
            ? transactions.filter(t => {
                const now = new Date();
                const startOfWeek = new Date(now.setDate(now.getDate() - now.getDay()));
                startOfWeek.setHours(0, 0, 0, 0);
                return t.date >= startOfWeek.getTime();
            })
            : transactions.filter(t => {
                const now = new Date();
                const startOfMonth = new Date(now.getFullYear(), now.getMonth(), 1);
                return t.date >= startOfMonth.getTime();
            });

    const rangeBreakdown = getCategoryTypeBreakdown(rangeTransactions);
    const rangeBalance = calculateBalance(rangeTransactions);

    return (
        <div className="dashboard-container">
            {/* Header Section */}
            <header className="dashboard-header animate-fade-in">
                <div>
                    <h1 className="greeting-title">
                        {getGreeting().prefix} <span className="greeting-name">{getGreeting().name}</span>
                    </h1>
                    <h1 className={clsx('balance-amount', balance.total >= 0 ? 'balance-positive' : 'balance-negative')}>
                        {currencySymbol}{balance.total.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                    </h1>
                    <p className="balance-label">{t('dashboard.totalBalance')}</p>

                    {projection && (
                        <div className={clsx(
                            'projection-alert animate-fade-in delay-50',
                            projection.projectedSavings > 0 ? 'projection-success' : 'projection-warning'
                        )}>
                            <span className="projection-icon">
                                {projection.projectedSavings > 0 ? '🔮' : '⚠️'}
                            </span>
                            <span className="projection-text">
                                {projection.projectedSavings > 0 ? (
                                    <>At this rate, you'll save <span className="highlight">{currencySymbol}{projection.projectedSavings.toLocaleString('en-IN', { maximumFractionDigits: 0 })}</span> by month end 🎉</>
                                ) : (
                                    <>At this rate, you'll overspend by <span className="highlight-danger">{currencySymbol}{Math.abs(projection.projectedSavings).toLocaleString('en-IN', { maximumFractionDigits: 0 })}</span> 🛑</>
                                )}
                            </span>
                        </div>
                    )}
                </div>
                <div className="header-actions">
                    <Button
                        variant="success"
                        className="btn-add-txn"
                        onClick={handleAddIncome}
                    >
                        <TrendingUp size={18} /> {t('dashboard.income')}
                    </Button>
                    <Button
                        variant="danger"
                        className="btn-add-txn"
                        onClick={handleAddExpense}
                    >
                        <TrendingDown size={18} /> {t('dashboard.expenses')}
                    </Button>
                </div>
            </header >

            {/* Smart AI Input Section */}
            < div className="animate-fade-in delay-100" >
                <SmartAiInput onComplete={handleVoiceTransaction} currencySymbol={currencySymbol} />
            </div >

            {/* Recurring Transactions Section */}
            {
                recurringRules.length > 0 && (
                    <div className="animate-fade-in delay-150" style={{ marginBottom: '2rem' }}>
                        <FixedMonthlyStats rules={recurringRules} currencySymbol={currencySymbol} />
                    </div>
                )
            }



            {/* Category Type Breakdown */}
            <section className="category-breakdown animate-fade-in delay-250">
                <Card className="breakdown-card">
                    <div className="section-header">
                        <div className="title-group">
                            <h2>Expense Analysis</h2>
                            <p className="section-subtitle">Breakdown your spending</p>
                        </div>
                        <div className="range-toggle">
                            <button
                                className={clsx('toggle-btn', timeRange === 'week' && 'active')}
                                onClick={() => setTimeRange('week')}
                            >
                                This Week
                            </button>
                            <button
                                className={clsx('toggle-btn', timeRange === 'month' && 'active')}
                                onClick={() => setTimeRange('month')}
                            >
                                This Month
                            </button>
                            <button
                                className={clsx('toggle-btn', timeRange === 'all' && 'active')}
                                onClick={() => setTimeRange('all')}
                            >
                                All Time
                            </button>
                        </div>
                    </div>
                    <PieChart
                        data={rangeBreakdown}
                        income={rangeBalance.income}
                        currencySymbol={currencySymbol}
                    />
                </Card>
            </section>

            {/* Gamification Section */}
            <section className="animate-fade-in delay-200" style={{ marginBottom: '2rem' }}>
                <StreakCard
                    streak={streak}
                    userName={userProfile?.displayName || 'User'}
                />
            </section>

            {/* Main Grid: Activity & Budget */}
            <div className="main-grid animate-fade-in delay-300">
                {/* Recent Activity */}
                <section className="activity-section">
                    <div className="section-header">
                        <h2>Recent Activity</h2>
                        <Button variant="ghost" size="sm" onClick={() => navigate('/transactions')}>View All</Button>
                    </div>

                    <div className="transaction-list">
                        {recentTransactions.length === 0 ? (
                            <Card className="empty-state-small">
                                <p>No transactions yet</p>
                            </Card>
                        ) : (
                            recentTransactions.map(txn => {
                                const categoryInfo = txn.categoryType ? CATEGORY_TYPE_INFO[txn.categoryType] : null;
                                return (
                                    <TransactionItem
                                        key={txn.id}
                                        icon={categoryInfo ? categoryInfo.icon : '🛍️'}
                                        name={txn.category}
                                        categoryType={txn.categoryType}
                                        date={new Date(txn.date).toLocaleDateString('en-IN')}
                                        amount={txn.amount.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                                        type={txn.type}
                                        currencySymbol={currencySymbol}
                                    />
                                );
                            })
                        )}
                    </div>
                </section>

                {/* Budget Health */}
                <section className="budget-section">
                    <div className="section-header">
                        <h2>Budget Health</h2>
                    </div>
                    <Card className="budget-card">
                        <div className="budget-header">
                            <span>Monthly Budget</span>
                            <span className="budget-status warning">
                                {balance.expense > 0 ? 'Active' : 'Not Set'}
                            </span>
                        </div>
                        <div className="progress-bar-container">
                            <div className="progress-bar" style={{ width: '65%' }}></div>
                        </div>
                        <div className="budget-values">
                            <span>{currencySymbol}{balance.expense.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })} spent</span>
                            <span className="text-muted">this month</span>
                        </div>
                    </Card>
                </section>

                {/* Goals Reminder Widget - Only show if there are goals */}
                {goals.length > 0 && (
                    <div className="animate-fade-in delay-200 mb-6" style={{ gridColumn: '1 / -1' }}>
                        <GoalReminderWidget goals={goals} currencySymbol={currencySymbol} />
                    </div>
                )}
            </div>

            {
                showAddModal && (
                    <TransactionModal
                        onClose={() => setShowAddModal(false)}
                        userId={user!.uid}
                        initialType={modalType}
                        initialData={voiceData ? {
                            ...voiceData,
                            date: voiceData.date ? new Date(voiceData.date).toISOString().split('T')[0] : undefined
                        } : undefined}
                        currencySymbol={currencySymbol}
                    />
                )
            }

            {
                showReportModal && (
                    <div className="modal-overlay" onClick={() => setShowReportModal(false)}>
                        <Card className="report-modal" onClick={(e) => e.stopPropagation()}>
                            <h3 style={{ marginBottom: '1rem', fontSize: '1.25rem' }}>Generate PDF Report</h3>
                            <p style={{ color: 'var(--color-text-muted)', marginBottom: '1.5rem' }}>
                                Select a time period for your financial report:
                            </p>
                            <div style={{ display: 'flex', flexDirection: 'column', gap: '0.75rem' }}>
                                <Button
                                    variant="secondary"
                                    onClick={() => handleGenerateReport('week')}
                                    style={{ width: '100%', justifyContent: 'flex-start' }}
                                >
                                    📅 This Week
                                </Button>
                                <Button
                                    variant="secondary"
                                    onClick={() => handleGenerateReport('month')}
                                    style={{ width: '100%', justifyContent: 'flex-start' }}
                                >
                                    📆 This Month
                                </Button>
                                <Button
                                    variant="secondary"
                                    onClick={() => handleGenerateReport('all')}
                                    style={{ width: '100%', justifyContent: 'flex-start' }}
                                >
                                    📊 All Time
                                </Button>
                            </div>
                            <div style={{ marginTop: '1rem', textAlign: 'center' }}>
                                <Button
                                    variant="ghost"
                                    onClick={() => setShowReportModal(false)}
                                >
                                    Cancel
                                </Button>
                            </div>
                        </Card>
                    </div>
                )
            }
        </div >
    );
}

function TransactionItem({ icon, name, categoryType, date, amount, type, currencySymbol }: {
    icon: string;
    name: string;
    categoryType?: string;
    date: string;
    amount: string;
    type: 'income' | 'expense';
    currencySymbol: string;
}) {
    return (
        <Card className="transaction-item">
            <div className="txn-left">
                <div className="txn-icon">{icon}</div>
                <div className="txn-details">
                    <p className="txn-name">{name}</p>
                    <div style={{ display: 'flex', gap: '0.5rem', alignItems: 'center' }}>
                        <p className="txn-date">{date}</p>
                        {categoryType && type === 'expense' && (
                            <span className="txn-category-badge" style={{
                                fontSize: '0.7rem',
                                padding: '0.125rem 0.375rem',
                                borderRadius: '4px',
                                background: CATEGORY_TYPE_INFO[categoryType as keyof typeof CATEGORY_TYPE_INFO]?.color + '20',
                                color: CATEGORY_TYPE_INFO[categoryType as keyof typeof CATEGORY_TYPE_INFO]?.color,
                                fontWeight: '600'
                            }}>
                                {CATEGORY_TYPE_INFO[categoryType as keyof typeof CATEGORY_TYPE_INFO]?.label}
                            </span>
                        )}
                    </div>
                </div>
            </div>
            <p className={clsx('txn-amount', `text-${type}`)}>
                {type === 'income' ? '+' : '-'}{currencySymbol}{amount}
            </p>
        </Card>
    );
}
