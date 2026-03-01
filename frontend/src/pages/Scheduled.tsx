import { useState, useEffect, useCallback } from 'react';
import { useTranslation } from 'react-i18next';
import { Plus, Trash2, Pencil, RefreshCw } from 'lucide-react';
import { Button } from '../components/Button';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { getRecurringTransactions, deleteRecurringTransaction } from '../services/automation';
import { getCurrencySymbol, getUserProfile } from '../services/firestore';
import { RecurringModal } from '../components/RecurringModal';
import type { RecurringTransaction } from '../types';
import './Transactions.css'; // Reusing styles

export function Scheduled() {
    const { t } = useTranslation();
    const { user } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const [rules, setRules] = useState<RecurringTransaction[]>([]);
    const [showModal, setShowModal] = useState(false);
    const [editingRule, setEditingRule] = useState<RecurringTransaction | null>(null);
    const [currencySymbol, setCurrencySymbol] = useState('₹');

    const loadRules = useCallback(async () => {
        if (!user) return;
        const workspaceId = activeWorkspace?.id || user.uid;
        const data = await getRecurringTransactions(workspaceId);
        setRules(data);
    }, [user, activeWorkspace?.id]);

    useEffect(() => {
        const init = async () => {
            if (user) {
                await loadRules();
                const p = await getUserProfile(user.uid);
                if (p) setCurrencySymbol(getCurrencySymbol(p.currency));
            }
        };
        init();
    }, [user, loadRules]);

    const handleDelete = async (id: string) => {
        if (confirm('Are you sure you want to delete this scheduled item?')) {
            await deleteRecurringTransaction(id);
            loadRules(); // Refresh
        }
    };

    const handleEdit = (rule: RecurringTransaction) => {
        setEditingRule(rule);
        setShowModal(true);
    };

    const handleCloseModal = () => {
        setEditingRule(null);
        setShowModal(false);
        loadRules();
    };

    return (
        <div className="transactions-page">
            <div className="page-header">
                <div>
                    <h1>{t('nav.automation', { defaultValue: 'Scheduled' })}</h1>
                    <p className="page-subtitle">{t('automation.subtitle', { defaultValue: 'Manage your recurring income and expenses' })}</p>
                </div>
                {rules.length > 0 && (
                    <Button onClick={() => setShowModal(true)} variant="primary">
                        <Plus size={20} /> {t('automation.newAutomation', { defaultValue: 'New Scheduled' })}
                    </Button>
                )}
            </div>

            <div className="transactions-list animate-fade-in delay-100">
                {rules.length === 0 ? (
                    <div className="empty-state">
                        <div className="empty-icon">📅</div>
                        <h3>{t('automation.emptyTitle', { defaultValue: 'No Active Scheduled Items' })}</h3>
                        <p>{t('automation.emptyDesc', { defaultValue: 'Set up recurring payments like Rent or Netflix to track them automatically.' })}</p>
                        <Button onClick={() => setShowModal(true)} variant="primary" className="btn">
                            <Plus size={18} /> {t('automation.newAutomation', { defaultValue: 'New Scheduled' })}
                        </Button>
                    </div>
                ) : (
                    rules.map(rule => (
                        <div key={rule.id} className="automation-row">
                            <div className="automation-col">
                                <div className="automation-icon-wrapper">
                                    <RefreshCw size={24} />
                                </div>
                            </div>

                            <div className="automation-col">
                                <span className="main-text">{rule.description}</span>
                                <span className="sub-text">{rule.category}</span>
                            </div>

                            <div className="automation-col center">
                                <span className="freq-value">{rule.frequency}</span>
                                <span className="sub-text">Next due: {new Date(rule.nextDueDate).toLocaleDateString()}</span>
                            </div>

                            <div className="automation-col center">
                                <span className="type-value">{rule.type === 'income' ? 'Income' : 'Expense'}</span>
                                <span className={`amount-value ${rule.type}`}>
                                    {rule.type === 'income' ? '+' : '-'}{currencySymbol}{rule.amount}
                                </span>
                            </div>

                            <div className="automation-actions-vertical">
                                <button className="icon-btn-minimal" onClick={() => handleEdit(rule)}>
                                    <Pencil size={20} />
                                </button>
                                <button className="icon-btn-minimal delete" onClick={() => handleDelete(rule.id!)}>
                                    <Trash2 size={20} />
                                </button>
                            </div>
                        </div>
                    ))
                )}
            </div>

            {showModal && (
                <RecurringModal
                    rule={editingRule}
                    onClose={handleCloseModal}
                    userId={activeWorkspace?.id || user!.uid}
                    currencySymbol={currencySymbol}
                />
            )}
        </div>
    );
}
