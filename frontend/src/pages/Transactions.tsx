import { useState, useEffect } from 'react';
import { useTranslation } from 'react-i18next';
import { Plus, Pencil, Trash2, ArrowUpDown, ArrowUp, ArrowDown, RefreshCw, MoreVertical } from 'lucide-react';
import { useAuth } from '../contexts/AuthContext';
import { Button } from '../components/Button';
import { TransactionModal } from '../components/TransactionModal';
import {
    subscribeToTransactions,
    deleteTransaction,
    getUserProfile,
    getCurrencySymbol
} from '../services/firestore';
import type { Transaction, UserProfile } from '../types';
import { CATEGORY_TYPE_INFO } from '../utils/categoryTypes';
import clsx from 'clsx';
import './Transactions.css';

export function Transactions() {
    const { t } = useTranslation();
    const { user } = useAuth();
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
    const [showModal, setShowModal] = useState(false);
    const [editingTxn, setEditingTxn] = useState<Transaction | null>(null);
    const [filterType, setFilterType] = useState<'all' | 'income' | 'expense'>('all');
    const [sortBy, setSortBy] = useState<'date' | 'amount' | 'description'>('date');
    const [sortOrder, setSortOrder] = useState<'asc' | 'desc'>('desc');
    const [activeTxnId, setActiveTxnId] = useState<string | null>(null);

    useEffect(() => {
        if (!user) return;

        getUserProfile(user.uid).then(setUserProfile);

        const unsubscribe = subscribeToTransactions(user.uid, (txns) => {
            setTransactions(txns);
        });

        return () => unsubscribe();
    }, [user]);

    const handleAdd = () => {
        setEditingTxn(null);
        setShowModal(true);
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

    const groupTransactionsByDate = (txns: Transaction[]) => {
        const groups: { [key: string]: Transaction[] } = {};
        const today = new Date().toLocaleDateString();
        const yesterday = new Date(Date.now() - 86400000).toLocaleDateString();

        txns.forEach(txn => {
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
    };

    const groupedTransactions = sortBy === 'date' ? groupTransactionsByDate(sortedTransactions) : null;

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
                        onChange={(e) => setSortBy(e.target.value as any)}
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

            <div className="transactions-list">
                {sortedTransactions.length === 0 ? (
                    <div className="empty-state">
                        <p>{t('dashboard.noTransactions')}</p>
                    </div>
                ) : groupedTransactions ? (
                    groupedTransactions.map(group => (
                        <div key={group.date} className="date-group">
                            <div className="date-group-header">
                                <span className="date-label">{group.date}</span>
                                <div className="header-actions-wrapper">
                                    <button className="header-icon-btn" title="Refresh">
                                        <RefreshCw size={16} />
                                    </button>
                                    <button className="header-icon-btn plus" title="Add" onClick={handleAdd}>
                                        <Plus size={16} />
                                    </button>
                                </div>
                                <span className="date-count">{group.items.length} {t('transactions.count', { count: group.items.length, defaultValue: group.items.length === 1 ? 'Transaction' : 'Transactions' })}</span>
                            </div>
                            {group.items.map(txn => (
                                <TransactionItem
                                    key={txn.id}
                                    txn={txn}
                                    currencySymbol={currencySymbol}
                                    isActive={activeTxnId === txn.id}
                                    onToggle={() => setActiveTxnId(activeTxnId === txn.id ? null : txn.id!)}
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
                            isActive={activeTxnId === txn.id}
                            onToggle={() => setActiveTxnId(activeTxnId === txn.id ? null : txn.id!)}
                            onEdit={() => handleEdit(txn)}
                            onDelete={() => handleDelete(txn.id!)}
                        />
                    ))
                )}
            </div>

            {showModal && (
                <TransactionModal
                    transaction={editingTxn}
                    onClose={() => setShowModal(false)}
                    userId={user!.uid}
                    currencySymbol={currencySymbol}
                />
            )}
        </div>
    );
}

interface TransactionItemProps {
    txn: Transaction;
    currencySymbol: string;
    isActive: boolean;
    onToggle: () => void;
    onEdit: () => void;
    onDelete: () => void;
}

function TransactionItem({ txn, currencySymbol, isActive, onToggle, onEdit, onDelete }: TransactionItemProps) {
    const { t } = useTranslation();

    return (
        <div className={clsx('transaction-row', isActive && 'active')}>
            <div className="txn-icon-col">
                <div className="txn-icon-wrapper" style={{
                    background: txn.categoryType && CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO]
                        ? `${CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO].color}22`
                        : 'rgba(255,255,255,0.05)',
                    color: txn.categoryType && CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO]
                        ? CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO].color
                        : 'inherit'
                }}>
                    {txn.categoryType && CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO]
                        ? CATEGORY_TYPE_INFO[txn.categoryType as keyof typeof CATEGORY_TYPE_INFO].icon
                        : '💸'}
                </div>
            </div>

            <div className="txn-info-section">
                <span className="info-label desktop-only">{t('transactions.category', { defaultValue: 'Category' })}</span>
                <span className="main-text">{txn.category}</span>
                <span className="sub-text">{txn.note || 'No note'}</span>
            </div>

            <div className="txn-time-section desktop-only">
                <span className="info-label">Time</span>
                <span className="info-value">{new Date(txn.date).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}</span>
            </div>

            <div className="txn-amount-section">
                <span className="info-label desktop-only">Income / Expense</span>
                <span className={clsx('amount-value', txn.type === 'income' ? 'income' : 'expense')}>
                    {txn.type === 'income' ? '+' : '-'}{currencySymbol}{txn.amount.toLocaleString('en-IN', { minimumFractionDigits: 0, maximumFractionDigits: 0 })}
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

            {/* Mobile Actions (Ellipsis) */}
            <div className="txn-actions-mobile mobile-only">
                <button className="ellipsis-btn" onClick={onToggle} title="Actions">
                    <MoreVertical size={20} />
                </button>
                {isActive && (
                    <div className="mobile-action-menu">
                        <button onClick={(e) => { e.stopPropagation(); onEdit(); }}>Edit</button>
                        <button className="delete" onClick={(e) => { e.stopPropagation(); onDelete(); }}>Delete</button>
                    </div>
                )}
            </div>
        </div>
    );
}
