import { useState, useEffect, useMemo } from 'react';
import { useTranslation } from 'react-i18next';
import { Plus, Pencil, Trash2, ArrowUpDown, ArrowUp, ArrowDown, Receipt } from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { Button } from '../components/Button';
import { TransactionModal } from '../components/TransactionModal';
import {
    subscribeToTransactions,
    deleteTransaction,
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

    const handleDelete = async (txnId: string) => {
        if (confirm('Delete this transaction?')) {
            await deleteTransaction(txnId);
        }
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

            <div className="smart-input-section-txn">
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
                    <div className="th-category">{t('transactions.category', { defaultValue: 'CATEGORY' })}</div>
                    <div className="th-note">{t('transactions.note', { defaultValue: 'MERCHANT / NOTE' })}</div>
                    <div className="th-date">{t('transactions.date', { defaultValue: 'DATE' })}</div>
                    <div className="th-amount">{t('transactions.amount', { defaultValue: 'AMOUNT' })}</div>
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
                                    currencySymbol={currencySymbol}
                                    isActive={false}
                                    onEdit={() => handleEdit(txn)}
                                    onDelete={() => handleDelete(txn.id!)}
                                />
                            ))}
                        </div>
                    ))
                ) : (
                    sortedTransactions.map(txn => (
                        <TransactionItem
                            key={txn.id}
                            txn={txn}
                            currencySymbol={currencySymbol}
                            isActive={false}
                            onEdit={() => handleEdit(txn)}
                            onDelete={() => handleDelete(txn.id!)}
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
    currencySymbol: string;
    isActive?: boolean;
    onEdit: () => void;
    onDelete: () => void;
}

function TransactionItem({ txn, currencySymbol, isActive, onEdit, onDelete }: TransactionItemProps) {

    return (
        <div className={clsx('transaction-row', isActive && 'active')}>
            {/* Column 1: Category */}
            <div className="txn-col-category">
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
                <span className="main-text">{txn.category}</span>
            </div>

            {/* Column 2: Merchant / Note */}
            <div className="txn-col-note">
                <span className="main-text-note">{txn.note || txn.category}</span>
                {txn.categoryType && (
                    <span className="sub-text-category">
                        {CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO]?.label || txn.categoryType}
                    </span>
                )}
            </div>

            {/* Column 3: Date */}
            <div className="txn-col-date desktop-only">
                <span className="sub-text">
                    {new Date(txn.date).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })}
                </span>
            </div>

            {/* Column 4: Amount */}
            <div className="txn-col-amount">
                <span className={clsx('amount-value', txn.type === 'income' ? 'income' : 'expense')}>
                    {txn.type === 'income' ? '+' : '-'}{currencySymbol}{((txn.amount) || 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                </span>
            </div>

            {/* Desktop Actions */}
            <div className="txn-actions-desktop desktop-only">
                <button className="action-icon-btn" onClick={() => onEdit()} title="Edit">
                    <Pencil size={18} />
                </button>
                <button className="action-icon-btn delete" onClick={() => onDelete()} title="Delete">
                    <Trash2 size={18} />
                </button>
            </div>
        </div>
    );
}
