import { useState, useEffect, useMemo } from 'react';
import { useTranslation } from 'react-i18next';
import { Plus, ArrowUpDown, ArrowUp, ArrowDown, Receipt, MoreVertical } from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { Button } from '../components/Button';
import { TransactionModal } from '../components/TransactionModal';
import {
    subscribeToTransactions,
    getUserProfile,
    getCurrencySymbol,
    addTransaction,
    calculateBalance
} from '../services/firestore';
import { SmartAiInput } from '../components/SmartAiInput';
import type { Transaction, UserProfile } from '../types';
import { CATEGORY_TYPE_INFO } from '../utils/categoryTypes';
import clsx from 'clsx';
import './Transactions.css';
import { NoData } from '../components/NoData';

export function Transactions() {
    const { t } = useTranslation();
    const { user } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
    const [showModal, setShowModal] = useState(false);
    const [editingTxn, setEditingTxn] = useState<Transaction | null>(null);
    const [filterType, setFilterType] = useState<'all' | 'income' | 'expense'>('all');
    const [sortBy, setSortBy] = useState<'date' | 'amount' | 'description'>('date');
    const [sortOrder, setSortOrder] = useState<'desc' | 'asc'>('desc');
    const [modalType, setModalType] = useState<'income' | 'expense' | undefined>(undefined);
    const [voiceData, setVoiceData] = useState<Partial<Transaction> | undefined>(undefined);

    useEffect(() => {
        if (!user) return;

        getUserProfile(user.uid).then(setUserProfile);

        const workspaceId = activeWorkspace?.id || user.uid;
        const unsubscribe = subscribeToTransactions(workspaceId, (txns) => {
            setTransactions(txns);
        });

        return () => unsubscribe();
    }, [user, activeWorkspace?.id]);

    const handleAdd = () => {
        setModalType(undefined);
        setVoiceData(undefined);
        setEditingTxn(null);
        setShowModal(true);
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
                setShowModal(false);
            } catch (error) {
                console.error("Auto-save failed:", error);
                setVoiceData(data);
                setModalType(data.type as 'income' | 'expense' || 'expense');
                setShowModal(true);
            }
        } else {
            setVoiceData(data);
            setModalType(data.type as 'income' | 'expense' || 'expense');
            setShowModal(true);
        }
    };

    const handleEdit = (txn: Transaction) => {
        setEditingTxn(txn);
        setShowModal(true);
    };



    const sortedTransactions = [...transactions]
        .filter(txn => filterType === 'all' || txn.type === filterType)
        .sort((a, b) => {
            let comparison = 0;
            if (sortBy === 'date') {
                comparison = new Date(a.date).getTime() - new Date(b.date).getTime();
            } else if (sortBy === 'amount') {
                comparison = a.amount - b.amount;
            } else if (sortBy === 'description') {
                comparison = (a.category || '').localeCompare(b.category || '');
            }
            return sortOrder === 'desc' ? -comparison : comparison;
        });

    const groupedTransactions = useMemo(() => {
        if (sortBy !== 'date') return null;

        const groups: { [key: string]: Transaction[] } = {};
        const now = new Date();
        const today = now.toLocaleDateString();
        const yesterday = new Date(now.getTime() - 86400000).toLocaleDateString();

        sortedTransactions.forEach(txn => {
            const date = new Date(txn.date).toLocaleDateString();
            let label = date;
            if (date === today) label = t('common.today', { defaultValue: 'Today' });
            else if (date === yesterday) label = t('common.yesterday', { defaultValue: 'Yesterday' });

            if (!groups[label]) groups[label] = [];
            groups[label].push(txn);
        });

        return Object.entries(groups).map(([date, items]) => ({
            date,
            items
        }));
    }, [sortedTransactions, sortBy, t]);

    const currencySymbol = getCurrencySymbol(userProfile?.currency || 'INR');

    return (
        <div className="transactions-page">
            <div className="page-header">
                <div>
                    <h1>{t('nav.transactions')}</h1>
                    <p className="page-subtitle">{t('transactions.subtitle', { defaultValue: 'Manage your income and expenses' })}</p>
                </div>
                <Button variant="primary" onClick={handleAdd}>
                    <Plus size={18} /> {t('transactions.addTransaction', { defaultValue: 'Add Transaction' })}
                </Button>
            </div>

            <div className="smart-input-section">
                <SmartAiInput onComplete={handleVoiceTransaction} currencySymbol={currencySymbol} />
            </div>

            {/* Overview Stats for current filtered view */}
            <div className="overview-stats-grid">
                <div className="stat-card">
                    <span className="stat-label">Total Income</span>
                    <span className="stat-value income">+{currencySymbol}{calculateBalance(sortedTransactions).income.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}</span>
                </div>
                <div className="stat-card">
                    <span className="stat-label">Total Expense</span>
                    <span className="stat-value expense">-{currencySymbol}{calculateBalance(sortedTransactions).expense.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}</span>
                </div>
                <div className="stat-card">
                    <span className="stat-label">Net Balance</span>
                    <span className={clsx('stat-value', calculateBalance(sortedTransactions).total >= 0 ? 'income' : 'expense')}>
                        {calculateBalance(sortedTransactions).total >= 0 ? '+' : '-'}{currencySymbol}{Math.abs(calculateBalance(sortedTransactions).total).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                    </span>
                </div>
            </div>

            <div className="filter-bar-enhanced">
                <div className="transactions-filters">
                    <Button
                        variant={filterType === 'all' ? 'primary' : 'ghost'}
                        size="sm"
                        onClick={() => setFilterType('all')}
                    >
                        {t('nav.dashboard', { defaultValue: 'All' })}
                    </Button>
                    <Button
                        variant={filterType === 'income' ? 'primary' : 'ghost'}
                        size="sm"
                        onClick={() => setFilterType('income')}
                    >
                        {t('dashboard.income')}
                    </Button>
                    <Button
                        variant={filterType === 'expense' ? 'primary' : 'ghost'}
                        size="sm"
                        onClick={() => setFilterType('expense')}
                    >
                        {t('dashboard.expenses')}
                    </Button>
                </div>

                <div className="sort-controls">
                    <ArrowUpDown size={16} className="text-muted" />
                    <select
                        className="sort-select"
                        value={sortBy}
                        onChange={(e) => setSortBy(e.target.value as 'date' | 'amount' | 'description')}
                        aria-label="Sort transactions"
                    >
                        <option value="date">{t('transactions.date', { defaultValue: 'Date' })}</option>
                        <option value="amount">{t('transactions.amount', { defaultValue: 'Amount' })}</option>
                        <option value="description">{t('transactions.category', { defaultValue: 'Category' })}</option>
                    </select>
                    <button
                        className="sort-order-btn"
                        onClick={() => setSortOrder(prev => prev === 'asc' ? 'desc' : 'asc')}
                    >
                        {sortOrder === 'asc' ? <ArrowUp size={16} /> : <ArrowDown size={16} />}
                    </button>
                </div>
            </div>

            {/* Boxed Container Layout */}
            <div className="transactions-container-box">
                {/* Desktop Table Header */}
                <div className="transactions-table-header desktop-only">
                    <div className="th-icon"></div>
                    <div className="th-category">{t('transactions.category', { defaultValue: 'Category' })}</div>
                    <div className="th-amount">{t('transactions.incomeExpense', { defaultValue: 'Income / Expense' })}</div>
                    <div className="th-actions"></div>
                </div>

                {sortedTransactions.length === 0 ? (
                    <NoData
                        icon={Receipt}
                        title={t('transactions.emptyTitle', { defaultValue: 'No Transactions Found' })}
                        description={t('transactions.emptyDesc', { defaultValue: 'Start tracking your money by adding your first income or expense.' })}
                        actionLabel={t('transactions.addTransaction', { defaultValue: 'Add Transaction' })}
                        onAction={handleAdd}
                    />
                ) : groupedTransactions ? (
                    groupedTransactions.map(group => (
                        <div key={group.date} className="date-group">
                            <div className="date-group-header">
                                <span className="date-label">{group.date}</span>
                                <span className="date-count">{group.items.length} {t('transactions.count', { count: group.items.length, defaultValue: group.items.length === 1 ? 'Transaction' : 'Transactions' })}</span>
                            </div>
                            {group.items.map(txn => (
                                <TransactionItem
                                    key={txn.id}
                                    txn={txn}
                                    isActive={false}
                                    onEdit={() => handleEdit(txn)}
                                />
                            ))}
                        </div>
                    ))
                ) : (
                    sortedTransactions.map(txn => (
                        <TransactionItem
                            key={txn.id}
                            txn={txn}
                            isActive={false}
                            onEdit={() => handleEdit(txn)}
                        />
                    ))
                )}
            </div>

            {
                showModal && (
                    <TransactionModal
                        transaction={editingTxn}
                        initialType={modalType}
                        initialData={voiceData ? { ...voiceData, date: voiceData.date ? new Date(voiceData.date).toISOString().split('T')[0] : undefined } : undefined}
                        onClose={() => setShowModal(false)}
                        userId={activeWorkspace?.id || user!.uid}
                        currencySymbol={currencySymbol}
                    />
                )
            }
        </div >
    );
}

interface TransactionItemProps {
    txn: Transaction;
    isActive?: boolean;
    onEdit: () => void;
}

function TransactionItem({ txn, isActive, onEdit }: TransactionItemProps) {

    return (
        <div className={clsx('transaction-row', isActive && 'active')}>
            {/* Column 1: Icon */}
            <div className="txn-icon-col">
                <div className="txn-icon-wrapper" style={{
                    background: txn.categoryType && CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO]
                        ? `${CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO].color}22`
                        : 'rgba(255,255,255,0.05)',
                    color: txn.categoryType && CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO]
                        ? CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO].color
                        : 'inherit'
                } as React.CSSProperties}>
                    {txn.categoryType && CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO]
                        ? CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO].icon
                        : '💸'}
                </div>
            </div>

            {/* Column 2: Category & Note */}
            <div className="txn-details-col">
                <span className="txn-category-text">{txn.category}</span>
                <span className="txn-note-text">{txn.note || 'write full notes here'}</span>
            </div>

            {/* Column 3: Amount */}
            <div className="txn-amount-col">
                <span className={clsx('txn-amount-text', txn.type === 'income' ? 'income' : 'expense')}>
                    {txn.amount.toLocaleString('en-IN', { minimumFractionDigits: 0, maximumFractionDigits: 0 })}
                </span>
            </div>

            {/* Column 4: Actions Menu (Ellipsis) */}
            <div className="txn-actions-col">
                <button className="action-icon-btn-sm" onClick={() => onEdit()} title="More options" aria-label="More options">
                    <MoreVertical size={20} />
                </button>
            </div>
        </div>
    );
}
