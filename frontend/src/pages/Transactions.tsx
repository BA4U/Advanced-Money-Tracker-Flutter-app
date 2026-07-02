import { useState, useEffect, useMemo } from 'react';
import { useTranslation } from 'react-i18next';
import { Plus, ArrowUpDown, ArrowUp, ArrowDown, Receipt, MoreVertical, Pencil, Trash2 } from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { Button } from '../components/Button';
import { TransactionModal } from '../components/TransactionModal';
import {
    subscribeToTransactions,
    getUserProfile,
    getCurrencySymbol,
    addTransaction,
    calculateBalance,
    deleteTransaction
} from '../services/firestore';
import { SmartAiInput } from '../components/SmartAiInput';
import type { Transaction, UserProfile } from '../types';
import { CATEGORY_TYPE_INFO } from '../utils/categoryTypes';
import clsx from 'clsx';
import './Transactions.css';
import { NoData } from '../components/NoData';
import { ConfirmModal } from '../components/ConfirmModal';

export function Transactions() {
    const { t } = useTranslation();
    const { user } = useAuth();
    const { activeWorkspace, isEditor } = useWorkspace();
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
    const [showModal, setShowModal] = useState(false);
    const [editingTxn, setEditingTxn] = useState<Transaction | null>(null);
    const [filterType, setFilterType] = useState<'all' | 'income' | 'expense'>('all');
    const [filterCategory, setFilterCategory] = useState('all');
    const [sortBy, setSortBy] = useState<'date' | 'amount' | 'description'>('date');
    const [sortOrder, setSortOrder] = useState<'desc' | 'asc'>('desc');
    const [modalType, setModalType] = useState<'income' | 'expense' | undefined>(undefined);
    const [voiceData, setVoiceData] = useState<Partial<Transaction> | undefined>(undefined);
    const [openActionTxnId, setOpenActionTxnId] = useState<string | null>(null);
    const [txnPendingDelete, setTxnPendingDelete] = useState<Transaction | null>(null);
    const [loading, setLoading] = useState(true);

    useEffect(() => {
        const closeMenus = (event: MouseEvent) => {
            const target = event.target as HTMLElement;
            if (!target.closest('.txn-actions-wrapper')) {
                setOpenActionTxnId(null);
            }
        };

        document.addEventListener('click', closeMenus);
        return () => document.removeEventListener('click', closeMenus);
    }, []);

    useEffect(() => {
        if (!user) return;

        getUserProfile(user.uid).then(setUserProfile);

        const workspaceId = activeWorkspace?.id || user.uid;
        let firstLoad = true;
        const unsubscribe = subscribeToTransactions(workspaceId, (txns) => {
            setTransactions(txns);
            if (firstLoad) {
                setLoading(false);
                firstLoad = false;
            }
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
        setOpenActionTxnId(null);
        setShowModal(true);
    };

    const toggleActionMenu = (txnId?: string) => {
        if (!txnId) return;
        setOpenActionTxnId(prev => prev === txnId ? null : txnId);
    };

    const handleDelete = async () => {
        if (!txnPendingDelete?.id) return;
        try {
            await deleteTransaction(txnPendingDelete.id);
        } catch (error) {
            console.error('Failed to delete transaction:', error);
            alert('Could not delete this transaction. Please try again.');
        } finally {
            setTxnPendingDelete(null);
            setOpenActionTxnId(null);
        }
    };



    const usedCategories = [...new Set(transactions.map(t => t.category).filter(Boolean))].sort();

    const sortedTransactions = [...transactions]
        .filter(txn => filterType === 'all' || txn.type === filterType)
        .filter(txn => filterCategory === 'all' || txn.category === filterCategory)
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

    if (loading) {
        return (
            <div className="transactions-page">
                <div className="transactions-skeleton">
                    <div className="skeleton-header">
                        <div className="skeleton-title"></div>
                        <div className="skeleton-subtitle"></div>
                    </div>
                    <div className="skeleton-stats">
                        <div className="skeleton-stat-card"></div>
                        <div className="skeleton-stat-card"></div>
                        <div className="skeleton-stat-card"></div>
                    </div>
                    <div className="skeleton-list">
                        {[1, 2, 3].map(i => (
                            <div key={i} className="skeleton-transaction"></div>
                        ))}
                    </div>
                </div>
            </div>
        );
    }

    return (
        <div className="transactions-page">
            <div className="page-header">
                <div>
                    <p className="page-subtitle">{t('transactions.subtitle', { defaultValue: 'Your income & expenses' })}</p>
                </div>
                <Button variant="primary" onClick={handleAdd} disabled={!isEditor}>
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
                    <span className="filter-separator" />
                    <select
                        className="category-filter-select"
                        value={filterCategory}
                        onChange={(e) => setFilterCategory(e.target.value)}
                        aria-label="Filter by category"
                    >
                        <option value="all">All Categories</option>
                        {usedCategories.map(cat => (
                            <option key={cat} value={cat}>{cat}</option>
                        ))}
                    </select>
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
                                    onDelete={() => { setTxnPendingDelete(txn); setOpenActionTxnId(null); }}
                                    isMenuOpen={openActionTxnId === txn.id}
                                    onToggleMenu={() => toggleActionMenu(txn.id)}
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
                            onDelete={() => { setTxnPendingDelete(txn); setOpenActionTxnId(null); }}
                            isMenuOpen={openActionTxnId === txn.id}
                            onToggleMenu={() => toggleActionMenu(txn.id)}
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

            <ConfirmModal
                isOpen={Boolean(txnPendingDelete)}
                onClose={() => setTxnPendingDelete(null)}
                onConfirm={handleDelete}
                title="Delete transaction?"
                message="This will permanently remove the transaction. You cannot undo this action."
                confirmLabel="Delete"
                variant="danger"
            />
        </div >
    );
}

interface TransactionItemProps {
    txn: Transaction;
    isActive?: boolean;
    onEdit: () => void;
    onDelete: () => void;
    onToggleMenu: () => void;
    isMenuOpen?: boolean;
}

function TransactionItem({ txn, isActive, onEdit, onDelete, onToggleMenu, isMenuOpen }: TransactionItemProps) {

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
                <div className="txn-category-header">
                    <span className="txn-category-text">{txn.category}</span>
                    <span className="txn-category-type-tag" style={{
                        color: txn.categoryType && CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO]
                            ? CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO].color
                            : 'inherit',
                        background: txn.categoryType && CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO]
                            ? `${CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO].color}15`
                            : 'transparent'
                    }}>
                        {txn.categoryType && CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO]
                            ? CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO].label
                            : 'Other'}
                    </span>
                </div>
                <span className="txn-note-text">{txn.note || 'No notes added'}</span>
            </div>

            {/* Column 3: Amount */}
            <div className="txn-amount-col">
                <span className={clsx('txn-amount-text', txn.type === 'income' ? 'income' : 'expense')}>
                    {txn.amount.toLocaleString('en-IN', { minimumFractionDigits: 0, maximumFractionDigits: 0 })}
                </span>
            </div>

            {/* Column 4: Actions Menu (Ellipsis) */}
            <div className="txn-actions-col">
                <div className="txn-actions-wrapper">
                    <button
                        className="action-icon-btn-sm"
                        onClick={(e) => { e.stopPropagation(); onToggleMenu(); }}
                        title="More options"
                        aria-label="More options"
                    >
                        <MoreVertical size={20} />
                    </button>
                    {isMenuOpen && (
                        <div className="txn-action-menu" role="menu">
                            <button
                                className="txn-action-menu-item"
                                onClick={(e) => { e.stopPropagation(); onEdit(); }}
                                role="menuitem"
                            >
                                <Pencil size={16} />
                                Edit
                            </button>
                            <button
                                className="txn-action-menu-item danger"
                                onClick={(e) => { e.stopPropagation(); onDelete(); }}
                                role="menuitem"
                            >
                                <Trash2 size={16} />
                                Delete
                            </button>
                        </div>
                    )}
                </div>
            </div>
        </div>
    );
}
