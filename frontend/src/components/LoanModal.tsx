import React, { useEffect, useState } from 'react';
import { X, Landmark, DollarSign, Calendar, Tag, Percent } from 'lucide-react';
import { Button } from './Button';
import type { Loan } from '../types';

interface LoanModalProps {
    isOpen: boolean;
    onClose: () => void;
    onSave: (loan: Omit<Loan, 'id' | 'userId' | 'createdAt'>) => Promise<void>;
    initialLoan?: Loan;
    currencySymbol: string;
}

type FormState = {
    name: string;
    bankName: string;
    category: string;
    totalAmount: string;
    remainingAmount: string;
    emiAmount: string;
    interestRate: string;
    startDate: string;
};

export function LoanModal({
    isOpen,
    onClose,
    onSave,
    initialLoan,
    currencySymbol,
}: LoanModalProps) {
    const [form, setForm] = useState<FormState>({
        name: '',
        bankName: '',
        category: 'Personal',
        totalAmount: '',
        remainingAmount: '',
        emiAmount: '',
        interestRate: '',
        startDate: new Date().toISOString().split('T')[0],
    });

    const [submitting, setSubmitting] = useState(false);
    const [error, setError] = useState<string | null>(null);

    const isEdit = Boolean(initialLoan?.id);

    useEffect(() => {
        if (!isOpen) return;

        if (initialLoan) {
            setForm({
                name: initialLoan.name || '',
                bankName: initialLoan.bankName || '',
                category: initialLoan.category || 'Personal',
                totalAmount: String(initialLoan.totalAmount),
                remainingAmount: String(initialLoan.remainingAmount),
                emiAmount: String(initialLoan.emiAmount),
                interestRate: String(initialLoan.interestRate),
                startDate: new Date(initialLoan.startDate).toISOString().split('T')[0],
            });
        } else {
            setForm({
                name: '',
                bankName: '',
                category: 'Personal',
                totalAmount: '',
                remainingAmount: '',
                emiAmount: '',
                interestRate: '',
                startDate: new Date().toISOString().split('T')[0],
            });
        }
        setError(null);
    }, [initialLoan, isOpen]);

    if (!isOpen) return null;

    const handleSubmit = async (e: React.FormEvent) => {
        e.preventDefault();
        setError(null);

        const total = parseFloat(form.totalAmount);
        const remaining = parseFloat(form.remainingAmount);
        const emi = parseFloat(form.emiAmount);
        const rate = parseFloat(form.interestRate);

        if (!form.name.trim()) return setError('Loan name is required.');
        if (isNaN(total) || total <= 0) return setError('Valid total amount is required.');
        if (isNaN(remaining) || remaining < 0) return setError('Valid remaining amount is required.');
        if (isNaN(emi) || emi <= 0) return setError('Valid EMI amount is required.');
        if (isNaN(rate) || rate < 0) return setError('Valid interest rate is required.');

        setSubmitting(true);
        try {
            await onSave({
                name: form.name.trim(),
                bankName: form.bankName.trim(),
                category: form.category as Loan['category'],
                totalAmount: total,
                remainingAmount: remaining,
                emiAmount: emi,
                interestRate: rate,
                startDate: new Date(form.startDate).getTime(),
                endDate: 0, // Simplified for now
                notes: ''
            });
            onClose();
        } catch (err) {
            console.error('Failed to save loan:', err);
            setError('Failed to save loan. Please try again.');
        } finally {
            setSubmitting(false);
        }
    };

    return (
        <div className="goal-modal-overlay" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
            <div className="goal-modal">
                <div className="goal-modal-header centered">
                    <div className="title-section">
                        <h1 className="main-title">{isEdit ? 'Edit Loan Details' : 'Track New Loan'}</h1>
                    </div>
                    <button className="goal-modal-close-icon" onClick={onClose} title="Close Modal"><X size={20} /></button>
                </div>

                <div className="goal-modal-body">
                    <form className="goal-form-vertical" onSubmit={handleSubmit}>
                        <div className="goal-field-v">
                            <label className="goal-label-centered"><Landmark size={18} /> Loan Name</label>
                            <input
                                className="goal-input-dark"
                                value={form.name}
                                onChange={e => setForm({ ...form, name: e.target.value })}
                                placeholder="e.g., Home Loan"
                                required
                            />
                        </div>

                        <div className="goal-field-v">
                            <label className="goal-label-centered"><Tag size={18} /> Bank Name</label>
                            <input
                                className="goal-input-dark"
                                value={form.bankName}
                                onChange={e => setForm({ ...form, bankName: e.target.value })}
                                placeholder="e.g., HDFC Bank"
                            />
                        </div>

                        <div className="goal-summary-grid" style={{ marginBottom: 0, gap: '1rem' }}>
                            <div className="goal-field-v">
                                <label className="goal-label-centered" htmlFor="totalAmount"><DollarSign size={18} /> Total Amount</label>
                                <div className="goal-input-wrapper-dark">
                                    <span className="goal-currency-prefix">{currencySymbol}</span>
                                    <input
                                        id="totalAmount"
                                        className="goal-input-inner"
                                        type="number"
                                        value={form.totalAmount}
                                        onChange={e => setForm({ ...form, totalAmount: e.target.value })}
                                        required
                                        placeholder="0.00"
                                    />
                                </div>
                            </div>
                            <div className="goal-field-v">
                                <label className="goal-label-centered" htmlFor="remainingAmount"><DollarSign size={18} /> Remaining</label>
                                <div className="goal-input-wrapper-dark">
                                    <span className="goal-currency-prefix">{currencySymbol}</span>
                                    <input
                                        id="remainingAmount"
                                        className="goal-input-inner"
                                        type="number"
                                        value={form.remainingAmount}
                                        onChange={e => setForm({ ...form, remainingAmount: e.target.value })}
                                        required
                                        placeholder="0.00"
                                    />
                                </div>
                            </div>
                        </div>

                        <div className="goal-summary-grid" style={{ marginBottom: 0, gap: '1rem' }}>
                            <div className="goal-field-v">
                                <label className="goal-label-centered"><Calendar size={18} /> Monthly EMI</label>
                                <div className="goal-input-wrapper-dark">
                                    <span className="goal-currency-prefix">{currencySymbol}</span>
                                    <input
                                        className="goal-input-inner"
                                        type="number"
                                        value={form.emiAmount}
                                        onChange={e => setForm({ ...form, emiAmount: e.target.value })}
                                        required
                                    />
                                </div>
                            </div>
                            <div className="goal-field-v">
                                <label className="goal-label-centered"><Percent size={18} /> Interest %</label>
                                <input
                                    className="goal-input-dark"
                                    type="number"
                                    step="0.1"
                                    value={form.interestRate}
                                    onChange={e => setForm({ ...form, interestRate: e.target.value })}
                                    required
                                />
                            </div>
                        </div>

                        <div className="goal-field-v">
                            <label className="goal-label-centered" htmlFor="category"><Tag size={18} /> Category</label>
                            <select
                                id="category"
                                className="goal-select-dark"
                                value={form.category}
                                onChange={e => setForm({ ...form, category: e.target.value })}
                                title="Select Category"
                            >
                                {['Housing', 'Vehicle', 'Education', 'Personal', 'Business', 'Other'].map(c => (
                                    <option key={c} value={c}>{c}</option>
                                ))}
                            </select>
                        </div>

                        <div className="goal-field-v">
                            <label className="goal-label-centered"><Calendar size={18} /> Start Date</label>
                            <input
                                className="goal-input-dark"
                                type="date"
                                value={form.startDate}
                                onChange={e => setForm({ ...form, startDate: e.target.value })}
                                required
                            />
                        </div>

                        {error && <div className="goal-error-centered">{error}</div>}

                        <div className="goal-modal-footer-centered">
                            <Button type="button" variant="secondary" onClick={onClose}>Cancel</Button>
                            <Button type="submit" disabled={submitting}>
                                {submitting ? 'Saving...' : (isEdit ? 'Update Loan' : 'Add Loan')}
                            </Button>
                        </div>
                    </form>
                </div>
            </div>
        </div>
    );
}
