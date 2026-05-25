import { useState, useEffect } from 'react';
import { useTranslation } from 'react-i18next';
import { useNavigate } from 'react-router-dom';
import {
    TrendingUp,
    TrendingDown,
    Shield,
    Users
} from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { Card } from '../components/Card';
import { Button } from '../components/Button';
import { PieChart } from '../components/PieChart';
import { TransactionModal } from '../components/TransactionModal';
import { FixedMonthlyStats } from '../components/FixedMonthlyStats';
import { SmartAiInput } from '../components/SmartAiInput';
import { GoalReminderWidget } from '../components/GoalReminderWidget';
import { StreakCard } from '../components/StreakCard';
import { ConfirmModal } from '../components/ConfirmModal';

import {
    addTransaction,
    getCategoryTypeBreakdown,
    getCurrencySymbol,
    getProjectedEOMBalance,
    subscribeToTransactions,
    calculateBalance,
    subscribeToCategories,
    calculateNoSpendStreak,
    subscribeToUserProfile,
    subscribeToCategoryTypes
} from '../services/firestore';
import {
    checkAndProcessRecurringTransactions,
    getRecurringTransactions
} from '../services/automation';
import { subscribeToGoals } from '../services/goals';
import { checkBudgetAlerts } from '../services/budgetMonitor';

import type { Transaction, UserProfile, RecurringTransaction, Goal, Category, CategoryTypeConfig } from '../types';
import clsx from 'clsx';
import './Dashboard.css';
import '../components/PieChart.css';

export function Dashboard() {
    const { t } = useTranslation();
    const { user } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const navigate = useNavigate();
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [balance, setBalance] = useState({ income: 0, expense: 0, total: 0 });
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
    const [showAddModal, setShowAddModal] = useState(false);
    const [modalType, setModalType] = useState<'income' | 'expense' | undefined>(undefined);
    const [voiceData, setVoiceData] = useState<Partial<Transaction> | undefined>(undefined);
    const [showReportModal, setShowReportModal] = useState(false);
    const [timeRange, setTimeRange] = useState<'week' | 'month' | 'all'>('month');
    const [recurringRules, setRecurringRules] = useState<RecurringTransaction[]>([]);
    const [goals, setGoals] = useState<Goal[]>([]);
    const [categories, setCategories] = useState<Category[]>([]);
    const [categoryTypes, setCategoryTypes] = useState<CategoryTypeConfig[]>([]);
    const [projection, setProjection] = useState<{ projectedBalance: number; projectedSavings: number; daysRemaining: number } | null>(null);
    const [streak, setStreak] = useState(0);
    const [alertMessage, setAlertMessage] = useState<{ title: string; message: string; variant?: 'danger' | 'warning' | 'primary' | 'success' | 'info' } | null>(null);
    const [loading, setLoading] = useState(true);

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
        if (data.amount && data.category && data.type) {
            try {
                const newTxn = {
                    amount: data.amount,
                    category: data.category,
                    type: data.type as 'income' | 'expense',
                    categoryType: 'need' as const,
                    note: data.note || '',
                    date: data.date ? new Date(data.date).getTime() : Date.now()
                };
                const workspaceId = activeWorkspace?.id || user!.uid;
                await addTransaction(workspaceId, newTxn);
                setVoiceData(undefined);
                setModalType(undefined);
                setShowAddModal(false);
            } catch (error) {
                console.error("Auto-save failed:", error);
                setVoiceData(data);
                setModalType(data.type || 'expense');
                setShowAddModal(true);
            }
        } else {
            setVoiceData(data);
            setModalType(data.type || 'expense');
            setShowAddModal(true);
        }
    };

    const handleGenerateReport = async (period: 'week' | 'month' | 'all') => {
        setShowReportModal(false);
        try {
            const { generatePDF } = await import('../utils/pdfExport');
            generatePDF(transactions, userProfile, currencySymbol, period);
        } catch (error) {
            console.error('Error generating report:', error);
            setAlertMessage({
                title: 'Export Failed',
                message: 'Failed to generate report. Please try again.',
                variant: 'danger'
            });
        }
    };

    useEffect(() => {
        if (!user) return;

        const workspaceId = activeWorkspace?.id || user.uid;

        getRecurringTransactions(workspaceId).then(setRecurringRules);
        checkAndProcessRecurringTransactions(workspaceId).then(() => { });

        const unsubProfile = subscribeToUserProfile(user.uid, setUserProfile); // Profile remains user-specific
        const unsubGoals = subscribeToGoals(workspaceId, setGoals);
        const unsubCategories = subscribeToCategories(workspaceId, setCategories);
        const unsubCategoryTypes = subscribeToCategoryTypes(workspaceId, setCategoryTypes);

        let firstLoad = true;
        const unsubTxns = subscribeToTransactions(workspaceId, (txns: Transaction[]) => {
            setTransactions(txns);
            const newBalance = calculateBalance(txns);
            setBalance(newBalance);
            if (firstLoad) {
                setLoading(false);
                firstLoad = false;
            }
        });

        return () => {
            unsubProfile();
            unsubGoals();
            unsubCategories();
            unsubCategoryTypes();
            unsubTxns();
        };
    }, [user, activeWorkspace?.id]);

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

    useEffect(() => {
        if (user && transactions.length > 0 && categories.length > 0) {
            const workspaceId = activeWorkspace?.id || user.uid;
            checkBudgetAlerts(workspaceId, transactions, categories, recurringRules);
        }
    }, [user, activeWorkspace?.id, transactions, categories, recurringRules]);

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

    const getGreeting = () => {
        const hour = new Date().getHours();
        let prefix = 'Hello';
        if (hour < 12) prefix = 'Good morning';
        else if (hour < 18) prefix = 'Good afternoon';
        else prefix = 'Good evening';

        const name = user?.displayName ? user.displayName.split(' ')[0] : 'User';
        return { prefix: `${prefix},`, name };
    };

    const rangeTransactions = timeRange === 'all'
        ? transactions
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

    if (loading) {
        return (
            <div className="dashboard-container">
                <div className="dashboard-skeleton">
                    <div className="skeleton-header">
                        <div className="skeleton-title"></div>
                        <div className="skeleton-subtitle"></div>
                    </div>
                    <div className="skeleton-balance"></div>
                    <div className="skeleton-grid">
                        <div className="skeleton-card"></div>
                        <div className="skeleton-card"></div>
                        <div className="skeleton-card"></div>
                    </div>
                </div>
            </div>
        );
    }

    return (
        <div className="dashboard-container" key={activeWorkspace?.id || 'personal'}>
            <header className="dashboard-header">
                <div>
                    <h1 className="greeting-title">
                        {getGreeting().prefix} <span className="greeting-name">{getGreeting().name}</span>
                    </h1>
                    {activeWorkspace && activeWorkspace.id !== user?.uid && currentUserRole === 'admin' && (
                        <div className="admin-quick-action" onClick={() => navigate('/settings?tab=workspace')}>
                            <Shield size={14} />
                            <span>Manage Team</span>
                        </div>
                    )}
                    <h1 className={clsx('balance-amount', balance.total >= 0 ? 'balance-positive' : 'balance-negative')}>
                        {currencySymbol}{balance.total.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                    </h1>
                    <div className="balance-stats">
                        <div className="balance-stat-item income">
                            <TrendingUp size={16} />
                            <div className="stat-content">
                                <span className="stat-label">Income</span>
                                <span className="stat-value">{currencySymbol}{balance.income.toLocaleString()}</span>
                            </div>
                        </div>
                        <div className="balance-stat-divider" />
                        <div className="balance-stat-item expense">
                            <TrendingDown size={16} />
                            <div className="stat-content">
                                <span className="stat-label">Expenses</span>
                                <span className="stat-value">{currencySymbol}{balance.expense.toLocaleString()}</span>
                            </div>
                        </div>
                    </div>
                    <p className="balance-label">Total Net Balance</p>
                </div>
                <div className="header-actions">
                    <Button variant="success" className="btn-add-txn" onClick={handleAddIncome}>
                        <TrendingUp size={18} /> {t('dashboard.income')}
                    </Button>
                    <Button variant="danger" className="btn-add-txn" onClick={handleAddExpense}>
                        <TrendingDown size={18} /> {t('dashboard.expenses')}
                    </Button>
                </div>
            </header>

            {recurringRules.length > 0 && (
                <div className="animate-fade-in delay-150 dashboard-section-mb">
                    <FixedMonthlyStats rules={recurringRules} currencySymbol={currencySymbol} />
                </div>
            )}

            <section className="dashboard-hero-section">
                <Card className="dashboard-card main-chart-card premium-card">
                    <div className="section-header">
                        <div className="title-group">
                            <h2>Spending Insights</h2>
                            <p className="section-subtitle">Visual breakdown of your expenses</p>
                        </div>
                        <div className="range-toggle">
                            <button className={clsx('toggle-btn', timeRange === 'week' && 'active')} onClick={() => setTimeRange('week')}>This Week</button>
                            <button className={clsx('toggle-btn', timeRange === 'month' && 'active')} onClick={() => setTimeRange('month')}>This Month</button>
                        </div>
                    </div>
                    <div className="hero-chart-wrapper">
                        <PieChart data={rangeBreakdown} income={rangeBalance.income} currencySymbol={currencySymbol} categoryTypes={categoryTypes} />
                    </div>
                </Card>
            </section>

            <section className="animate-fade-in delay-200 dashboard-section-mb">
                <StreakCard streak={streak} userName={userProfile?.displayName || 'User'} />
            </section>

            <div className="main-grid">
                <section className="activity-section">
                    <div className="section-header">
                        <h2>Recent Activity</h2>
                        <Button variant="ghost" size="sm" onClick={() => navigate('/transactions')}>View All</Button>
                    </div>
                    <div className="transaction-list">
                        {recentTransactions.length === 0 ? (
                            <Card className="dashboard-card empty-state-small"><p>No transactions yet</p></Card>
                        ) : (
                            recentTransactions.map(txn => (
                                <TransactionItem
                                    key={txn.id}
                                    icon="🛍️"
                                    name={txn.category}
                                    categoryType={txn.categoryType}
                                    date={new Date(txn.date).toLocaleDateString('en-IN')}
                                    amount={txn.amount.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                                    type={txn.type}
                                    currencySymbol={currencySymbol}
                                />
                            ))
                        )}
                    </div>
                </section>
            </div>

            {/* Goals - Outside main-grid for full width */}
            {goals.length > 0 && (
                <div className="goals-widget-full animate-fade-in delay-200">
                    <GoalReminderWidget goals={goals} currencySymbol={currencySymbol} />
                </div>
            )}

            <section className="quick-add-section-bottom centered animate-fade-in delay-300">
                <Card className="dashboard-card smart-input-card centered-content">
                    <div className="card-header-simple">
                        <h3>Quick Add with AI</h3>
                        <p className="text-secondary text-sm">Tap mic or type to add transactions instantly</p>
                    </div>
                    <div className="smart-input-wrapper">
                        <SmartAiInput onComplete={handleVoiceTransaction} currencySymbol={currencySymbol} />
                    </div>
                    {projection && (
                        <div className={clsx(
                            'projection-alert-subtle',
                            projection.projectedSavings > 0 ? 'projection-success' : 'projection-warning'
                        )}>
                            <span className="projection-icon">
                                {projection.projectedSavings > 0 ? '✨' : '⚡'}
                            </span>
                            <span className="projection-text">
                                {projection.projectedSavings > 0 ? (
                                    <>Month-end estimate: <span className="highlight">+{currencySymbol}{projection.projectedSavings.toLocaleString()}</span></>
                                ) : (
                                    <>Projected overspend: <span className="highlight-danger">-{currencySymbol}{Math.abs(projection.projectedSavings).toLocaleString()}</span></>
                                )}
                            </span>
                        </div>
                    )}
                </Card>
            </section>

            {showAddModal && (
                <TransactionModal
                    onClose={() => setShowAddModal(false)}
                    userId={activeWorkspace?.id || user!.uid}
                    initialType={modalType}
                    initialData={voiceData ? { ...voiceData, date: voiceData.date ? new Date(voiceData.date).toISOString().split('T')[0] : undefined } : undefined}
                    currencySymbol={currencySymbol}
                />
            )}

            {showReportModal && (
                <div className="modal-overlay" onClick={() => setShowReportModal(false)}>
                    <Card className="report-modal" onClick={(e) => e.stopPropagation()}>
                        <h3 className="report-modal-title">Generate PDF Report</h3>
                        <p className="report-modal-desc">Select a time period for your financial report:</p>
                        <div className="report-modal-btn-group">
                            <Button variant="secondary" onClick={() => handleGenerateReport('week')} className="report-modal-btn">📅 This Week</Button>
                            <Button variant="secondary" onClick={() => handleGenerateReport('month')} className="report-modal-btn">📆 This Month</Button>
                            <Button variant="secondary" onClick={() => handleGenerateReport('all')} className="report-modal-btn">📊 All Time</Button>
                        </div>
                        <div className="report-modal-actions">
                            <Button variant="ghost" onClick={() => setShowReportModal(false)}>Cancel</Button>
                        </div>
                    </Card>
                </div>
            )}

            <ConfirmModal
                isOpen={!!alertMessage}
                onClose={() => setAlertMessage(null)}
                onConfirm={() => setAlertMessage(null)}
                title={alertMessage?.title || ''}
                message={alertMessage?.message || ''}
                confirmLabel="OK"
                variant={(alertMessage?.variant === 'success' || alertMessage?.variant === 'info') ? 'primary' : (alertMessage?.variant || 'primary')}
            />
        </div>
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
                    <div className="txn-name-row">
                        <p className="txn-name">{name}</p>
                        {categoryType && type === 'expense' && <span className="category-tag">{categoryType}</span>}
                    </div>
                    <p className="txn-date">{date}</p>
                </div>
            </div>
            <p className={clsx('txn-amount', `text-${type}`)}>
                {type === 'income' ? '+' : '-'}{currencySymbol}{amount}
            </p>
        </Card>
    );
}
