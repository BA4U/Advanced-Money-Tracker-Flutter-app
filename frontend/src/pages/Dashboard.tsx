import { useState, useEffect, useRef } from 'react';
import { useTranslation } from 'react-i18next';
import { useNavigate } from 'react-router-dom';
import {
    TrendingUp,
    TrendingDown,
    Sparkles,
    Wallet,
    ArrowUpRight,
    ArrowDownRight,
    PiggyBank,
    Bell,
    User
} from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { Card } from '../components/Card';
import { Button } from '../components/Button';
import { PieChart } from '../components/PieChart';
import { TransactionModal } from '../components/TransactionModal';
import { SmartAiInput } from '../components/SmartAiInput';
import { GoalReminderWidget } from '../components/GoalReminderWidget';
import { ConfirmModal } from '../components/ConfirmModal';

import {
    addTransaction,
    getCategoryTypeBreakdown,
    getCurrencySymbol,
    getProjectedEOMBalance,
    subscribeToTransactions,
    calculateBalance,
    subscribeToCategories,
    subscribeToUserProfile,
    subscribeToCategoryTypes
} from '../services/firestore';
import {
    checkAndProcessRecurringTransactions,
    getRecurringTransactions
} from '../services/automation';
import { subscribeToGoals } from '../services/goals';
import { getDailyInsight } from '../services/gemini';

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
    const [timeRange, setTimeRange] = useState<'week' | 'month' | 'all'>('month');
    const [recurringRules, setRecurringRules] = useState<RecurringTransaction[]>([]);
    const [goals, setGoals] = useState<Goal[]>([]);
    const [categories, setCategories] = useState<Category[]>([]);
    const [categoryTypes, setCategoryTypes] = useState<CategoryTypeConfig[]>([]);
    const [projection, setProjection] = useState<{ projectedBalance: number; projectedSavings: number; daysRemaining: number } | null>(null);
    const [dailyInsight, setDailyInsight] = useState<{ title: string; message: string; type: string } | null>(null);
    const [loading, setLoading] = useState(true);
    const [alertMessage, setAlertMessage] = useState<{ title: string; message: string; variant?: string } | null>(null);
    const insightFetchedRef = useRef(false);

    // ── Month-filtered values for summary cards ──
    const now = new Date();
    const startOfMonth = new Date(now.getFullYear(), now.getMonth(), 1).getTime();
    const monthlyTxns = transactions.filter(t => t.date >= startOfMonth);
    const monthlyBalance = calculateBalance(monthlyTxns);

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
                setModalType(data.type as 'income' | 'expense');
                setShowAddModal(true);
            }
        } else {
            setVoiceData(data);
            setModalType(data.type as 'income' | 'expense' || 'expense');
            setShowAddModal(true);
        }
    };

    useEffect(() => {
        if (!user) return;
        const workspaceId = activeWorkspace?.id || user.uid;

        getRecurringTransactions(workspaceId).then(setRecurringRules);
        checkAndProcessRecurringTransactions(workspaceId).then(() => { });

        const unsubProfile = subscribeToUserProfile(user.uid, setUserProfile);
        const unsubGoals = subscribeToGoals(workspaceId, (data) => {
            setGoals(data);
            loaded.goals = true;
            allLoaded();
        });
        const unsubCategories = subscribeToCategories(workspaceId, (data) => {
            setCategories(data);
            loaded.cats = true;
            allLoaded();
        });
        const unsubCategoryTypes = subscribeToCategoryTypes(workspaceId, (data) => {
            setCategoryTypes(data);
            loaded.types = true;
            allLoaded();
        });

        const loaded = { txns: false, goals: false, cats: false, types: false };
        const allLoaded = () => {
            if (loaded.txns && loaded.goals && loaded.cats && loaded.types) {
                setLoading(false);
            }
        };

        const unsubTxns = subscribeToTransactions(workspaceId, (txns: Transaction[]) => {
            setTransactions(txns);
            setBalance(calculateBalance(txns));
            loaded.txns = true;
            allLoaded();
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
        if (transactions.length > 0) {
            const proj = getProjectedEOMBalance(balance.total, transactions, recurringRules);
            setProjection(proj);
        }
    }, [transactions, recurringRules, balance.total]);

    useEffect(() => {
        if (user && !loading && !insightFetchedRef.current) {
            insightFetchedRef.current = true;
            getDailyInsight(activeWorkspace?.id || user.uid, transactions, balance, goals, recurringRules, [], userProfile?.currency || 'en')
                .then(insight => {
                    if (insight) setDailyInsight(insight);
                });
        }
    }, [user, loading, transactions, balance, goals, recurringRules, activeWorkspace?.id, userProfile]);

    const recentTransactions = transactions.slice(0, 5);
    const currencySymbol = getCurrencySymbol(userProfile?.currency || 'INR');
    const netSavings = monthlyBalance.income - monthlyBalance.expense;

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
                    <div className="skeleton-header"></div>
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
        <div className="dashboard-container animate-fade-in" key={activeWorkspace?.id || 'personal'}>
            {/* ── Header ── */}
            <header className="stitch-header">
                <div className="stitch-header-left">
                    <h1 className="stitch-title">Dashboard</h1>
                </div>
                <div className="stitch-header-right">
                    <div className="range-toggle-modern">
                        <button className={clsx('toggle-btn', timeRange === 'week' && 'active')} onClick={() => setTimeRange('week')}>Week</button>
                        <button className={clsx('toggle-btn', timeRange === 'month' && 'active')} onClick={() => setTimeRange('month')}>Month</button>
                        <button className={clsx('toggle-btn', timeRange === 'all' && 'active')} onClick={() => setTimeRange('all')}>All</button>
                    </div>
                    <div className="stitch-actions">
                        <button className="icon-btn" aria-label="Notifications"><Bell size={20} /></button>
                        <div className="profile-avatar">
                            {user?.photoURL ? <img src={user.photoURL} alt="Profile" /> : <User size={20} />}
                        </div>
                    </div>
                </div>
            </header>

            {/* ── 4-Card Summary Header Row ── */}
            <div className="stitch-summary-grid">
                <Card className="stitch-summary-card total-balance-card">
                    <span className="stitch-card-label">Total Balance</span>
                    <h2 className="stitch-card-value massive">{currencySymbol}{balance.total.toLocaleString('en-IN', { minimumFractionDigits: 2 })}</h2>
                    <div className="stitch-card-footer">
                        <span className="trend-badge positive">
                            <ArrowUpRight size={14} /> +2.5% vs last month
                        </span>
                    </div>
                </Card>

                <Card className="stitch-summary-card">
                    <span className="stitch-card-label">This Month Income</span>
                    <h2 className="stitch-card-value income">{currencySymbol}{monthlyBalance.income.toLocaleString('en-IN')}</h2>
                    <div className="stitch-card-footer">
                        <span className="trend-badge positive">
                            <ArrowUpRight size={14} /> Expected
                        </span>
                    </div>
                </Card>

                <Card className="stitch-summary-card">
                    <span className="stitch-card-label">This Month Expenses</span>
                    <h2 className="stitch-card-value expense">{currencySymbol}{monthlyBalance.expense.toLocaleString('en-IN')}</h2>
                    <div className="stitch-card-footer">
                        <span className="trend-badge negative">
                            <ArrowDownRight size={14} /> Average
                        </span>
                    </div>
                </Card>

                <Card className="stitch-summary-card">
                    <span className="stitch-card-label">Net Savings</span>
                    <h2 className={clsx('stitch-card-value', netSavings >= 0 ? 'income' : 'expense')}>
                        {currencySymbol}{Math.abs(netSavings).toLocaleString('en-IN')}
                    </h2>
                    <div className="stitch-card-footer">
                        <span className={clsx('trend-badge', netSavings >= 0 ? 'positive' : 'negative')}>
                            <PiggyBank size={14} /> {netSavings >= 0 ? 'On Track' : 'Overspent'}
                        </span>
                    </div>
                </Card>
            </div>

            {/* ── 3-Column Main Grid ── */}
            <div className="stitch-main-grid">
                
                {/* Column 1: Spending Insights */}
                <div className="stitch-col stitch-col-chart">
                    <Card className="stitch-card-full">
                        <div className="stitch-card-header">
                            <h3>Expenses by Category</h3>
                            <button className="text-btn" onClick={() => navigate('/reports')}>Details</button>
                        </div>
                        <div className="stitch-chart-container">
                            <PieChart data={rangeBreakdown} income={rangeBalance.income} currencySymbol={currencySymbol} categoryTypes={categoryTypes} />
                        </div>
                    </Card>
                </div>

                {/* Column 2: Recent Transactions & Goals */}
                <div className="stitch-col stitch-col-center">
                    <Card className="stitch-card-full">
                        <div className="stitch-card-header">
                            <h3>Financial Goals</h3>
                            <button className="text-btn" onClick={() => navigate('/goals')}>Manage</button>
                        </div>
                        <div className="stitch-goals-container">
                            {goals.length > 0 ? (
                                <GoalReminderWidget goals={goals.slice(0, 3)} currencySymbol={currencySymbol} />
                            ) : (
                                <div className="empty-state-mini">No active goals. Set one up!</div>
                            )}
                        </div>
                    </Card>

                    <Card className="stitch-card-full mt-4">
                        <div className="stitch-card-header">
                            <h3>Recent Transactions</h3>
                            <button className="text-btn" onClick={() => navigate('/transactions')}>View All</button>
                        </div>
                        <div className="stitch-transactions-list">
                            {recentTransactions.map(txn => (
                                <TransactionItem
                                    key={txn.id}
                                    icon="💳"
                                    name={txn.category}
                                    categoryType={txn.categoryType}
                                    date={new Date(txn.date).toLocaleDateString('en-IN')}
                                    amount={txn.amount.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                                    type={txn.type}
                                    currencySymbol={currencySymbol}
                                />
                            ))}
                        </div>
                    </Card>
                </div>

                {/* Column 3: AI Coach Insight & Quick Add */}
                <div className="stitch-col stitch-col-right">
                    <Card className="stitch-card-full ai-insight-card" onClick={() => navigate('/ai-coach')}>
                        <div className="stitch-card-header">
                            <h3 className="gold-text"><Sparkles size={16} /> AI Coach Insight</h3>
                        </div>
                        <div className="ai-insight-content">
                            {dailyInsight ? (
                                <>
                                    <h4 className="ai-insight-title">{dailyInsight.title}</h4>
                                    <p>{dailyInsight.message}</p>
                                    <span className={clsx('ai-insight-badge', dailyInsight.type)}>{dailyInsight.type}</span>
                                </>
                            ) : (
                                <p className="text-muted">Analyzing your finances to generate personalized insights...</p>
                            )}
                        </div>
                        <div className="ai-insight-footer">Ask the Coach →</div>
                    </Card>

                    <Card className="stitch-card-full mt-4 quick-add-card">
                        <div className="stitch-card-header">
                            <h3>Quick Add</h3>
                        </div>
                        <div className="quick-add-buttons">
                            <Button variant="success" className="w-full mb-2" onClick={handleAddIncome}>
                                <TrendingUp size={16} /> Add Income
                            </Button>
                            <Button variant="danger" className="w-full mb-4" onClick={handleAddExpense}>
                                <TrendingDown size={16} /> Add Expense
                            </Button>
                        </div>
                        <div className="smart-input-container">
                            <span className="text-xs text-muted mb-2 block text-center">Or use Smart AI Input</span>
                            <SmartAiInput onComplete={handleVoiceTransaction} currencySymbol={currencySymbol} />
                        </div>
                    </Card>
                </div>

            </div>

            {/* ── Modals ── */}
            {showAddModal && (
                <TransactionModal
                    onClose={() => setShowAddModal(false)}
                    userId={activeWorkspace?.id || user!.uid}
                    initialType={modalType}
                    initialData={voiceData ? { ...voiceData, date: voiceData.date ? new Date(voiceData.date).toISOString().split('T')[0] : undefined } : undefined}
                    currencySymbol={currencySymbol}
                />
            )}

            <ConfirmModal
                isOpen={!!alertMessage}
                onClose={() => setAlertMessage(null)}
                onConfirm={() => setAlertMessage(null)}
                title={alertMessage?.title || ''}
                message={alertMessage?.message || ''}
                confirmLabel="OK"
                variant={(alertMessage?.variant === 'success' || alertMessage?.variant === 'info') ? 'primary' : 'primary'}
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
    const categoryIcons: Record<string, string> = {
        food: '🍔', restaurant: '🍽️', dining: '🍽️', grocery: '🛒', groceries: '🛒',
        transport: '🚗', travel: '✈️', entertainment: '🎬', shopping: '🛍️',
        health: '💊', medical: '🏥', rent: '🏠', housing: '🏠',
        salary: '💼', work: '💼', freelance: '💻', investment: '📈',
        default: icon
    };
    const nameKey = name?.toLowerCase() || 'default';
    const resolvedIcon = Object.keys(categoryIcons).find(k => nameKey.includes(k))
        ? categoryIcons[Object.keys(categoryIcons).find(k => nameKey.includes(k))!]
        : (type === 'income' ? '💰' : '💳');

    return (
        <div className="stitch-txn-item">
            <div className="txn-left">
                <div className="txn-icon">{resolvedIcon}</div>
                <div className="txn-details">
                    <div className="txn-name-row">
                        <p className="txn-name">{name}</p>
                    </div>
                    <p className="txn-date">{date}</p>
                </div>
            </div>
            <p className={clsx('txn-amount', type === 'income' ? 'text-income' : 'text-expense')}>
                {type === 'income' ? '+' : '-'}{currencySymbol}{amount}
            </p>
        </div>
    );
}
