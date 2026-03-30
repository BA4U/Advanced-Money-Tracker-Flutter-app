import { useState } from 'react';
import { X } from 'lucide-react';
import { Button } from './Button';
import { Input } from './Input';
import { addRecurringTransaction, updateRecurringTransaction, checkAndProcessRecurringTransactions } from '../services/automation';
import type { RecurringTransaction } from '../types';
import { useToast } from '../contexts/ToastContext';
import clsx from 'clsx';
import '../pages/Transactions.css'; // Reuse existing styles

interface RecurringModalProps {
    rule?: RecurringTransaction | null;
    onClose: () => void;
    userId: string;
    currencySymbol: string;
}

export function RecurringModal({ rule, onClose, userId, currencySymbol }: RecurringModalProps) {
    const { showToast } = useToast();
    const [formData, setFormData] = useState({
        amount: rule?.amount || 0,
        category: rule?.category || '',
        description: rule?.description || '',
        type: rule?.type || 'expense' as 'income' | 'expense',
        frequency: rule?.frequency || 'monthly' as 'daily' | 'weekly' | 'monthly' | 'yearly',
        startDate: rule?.nextDueDate ? new Date(rule.nextDueDate).toISOString().split('T')[0] : new Date().toISOString().split('T')[0]
    });

    const handleSubmit = async (e: React.FormEvent) => {
        e.preventDefault();

        let nextDueDate = new Date(formData.startDate).getTime();

        // Validation to prevent NaN errors
        if (isNaN(nextDueDate)) {
            // Fallback to today if invalid
            nextDueDate = Date.now();
        }

        if (!formData.amount || isNaN(formData.amount)) {
            showToast("Please enter a valid amount", 'warning');
            return;
        }

        const data = {
            amount: formData.amount,
            category: formData.category || 'General',
            description: formData.description || 'Recurring Payment',
            type: formData.type,
            frequency: formData.frequency,
            nextDueDate: nextDueDate,
            startDate: new Date(formData.startDate).getTime(),
            active: true
        };

        try {
            if (rule?.id) {
                await updateRecurringTransaction(rule.id, data);
            } else {
                await addRecurringTransaction(userId, { ...data, lastProcessed: 0 });
            }

            // Check immediately so it appears significantly faster
            await checkAndProcessRecurringTransactions(userId);

            onClose();
        } catch (error: unknown) {
            console.error('Error saving scheduled item:', error);
            // Show the actual error message from Firestore
            const errorMessage = error instanceof Error ? error.message : 'Unknown error';
            showToast(`Failed to save scheduled item: ${errorMessage}`, 'error');
        }
    };

    return (
        <div className="modal-overlay" onClick={onClose}>
            <div className="modal-card" onClick={(e) => e.stopPropagation()}>
                <div className="modal-header">
                    <h2>{rule ? 'Edit Scheduled Item' : 'New Scheduled Item'}</h2>
                    <button className="modal-close" onClick={onClose} aria-label="Close Modal">
                        <X size={24} />
                    </button>
                </div>

                <form onSubmit={handleSubmit} className="transaction-form">
                    <div className="input-wrapper">
                        <label className="input-label">Type</label>
                        <div className="type-selector">
                            <button
                                type="button"
                                className={clsx('type-option', formData.type === 'expense' && 'active expense')}
                                onClick={() => setFormData({ ...formData, type: 'expense' })}
                            >
                                Expense
                            </button>
                            <button
                                type="button"
                                className={clsx('type-option', formData.type === 'income' && 'active income')}
                                onClick={() => setFormData({ ...formData, type: 'income' })}
                            >
                                Income
                            </button>
                        </div>
                    </div>

                    <div className="input-wrapper">
                        <label className="input-label">Amount ({currencySymbol})</label>
                        <Input
                            type="number"
                            step="0.01"
                            value={formData.amount || ''}
                            onChange={(e) => setFormData({ ...formData, amount: parseFloat(e.target.value) || 0 })}
                            placeholder="0.00"
                            required
                        />
                    </div>

                    <div className="input-wrapper">
                        <label className="input-label">Description</label>
                        <Input
                            value={formData.description}
                            onChange={(e) => setFormData({ ...formData, description: e.target.value })}
                            placeholder="e.g. Rent, Netflix, Salary"
                            required
                        />
                    </div>

                    <div className="input-wrapper">
                        <label className="input-label">Category</label>
                        <Input
                            value={formData.category}
                            onChange={(e) => setFormData({ ...formData, category: e.target.value })}
                            placeholder="e.g. Housing, Entertainment"
                            required
                        />
                    </div>

                    <div className="input-wrapper">
                        <label className="input-label">Frequency</label>
                        <select
                            className="input-field"
                            aria-label="Select Frequency"
                            value={formData.frequency}
                            onChange={(e) => setFormData({ ...formData, frequency: e.target.value as 'daily' | 'weekly' | 'monthly' | 'yearly' })}
                            style={{ width: '100%', padding: '12px', background: 'rgba(255,255,255,0.05)', border: '1px solid rgba(255,255,255,0.1)', color: 'white', borderRadius: '12px' }}
                        >
                            <option value="weekly">Weekly</option>
                            <option value="monthly">Monthly</option>
                            <option value="yearly">Yearly</option>
                        </select>
                    </div>

                    <div className="input-wrapper">
                        <label className="input-label">Next Due Date</label>
                        <Input
                            type="date"
                            value={formData.startDate}
                            onChange={(e) => setFormData({ ...formData, startDate: e.target.value })}
                            required
                        />
                    </div>

                    <div className="modal-actions">
                        <Button type="button" variant="ghost" onClick={onClose}>
                            Cancel
                        </Button>
                        <Button type="submit" variant="primary">
                            {rule ? 'Save Changes' : 'Create Scheduled'}
                        </Button>
                    </div>
                </form>
            </div>
        </div>
    );
}
