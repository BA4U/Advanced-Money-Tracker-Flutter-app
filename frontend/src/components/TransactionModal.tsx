import { useState, useEffect } from 'react';
import { X, Camera, Loader2 } from 'lucide-react';
import { Button } from './Button';
import { Input } from './Input';
import { addTransaction, updateTransaction, getTrips, subscribeToCategoryTypes } from '../services/firestore';
import { scanReceipt } from '../services/gemini';
import type { Transaction, CategoryType, Trip, CategoryTypeConfig } from '../types';
import { useToast } from '../contexts/ToastContext';

import clsx from 'clsx';
import '../pages/Transactions.css';

interface TransactionModalProps {
    transaction?: Transaction | null;
    onClose: () => void;
    userId: string;
    initialType?: 'income' | 'expense';
    initialData?: {
        amount?: number;
        category?: string;
        note?: string;
        date?: string;
        type?: 'income' | 'expense';
        categoryType?: CategoryType;
    };
    currencySymbol: string;
    defaultTripId?: string;
    onSuccess?: () => void;
}

export function TransactionModal({ transaction, onClose, userId, initialType = 'expense', initialData, currencySymbol, defaultTripId, onSuccess }: TransactionModalProps) {
    const { showToast } = useToast();
    const now = new Date();

    // Initialize form data from transaction (edit), initialData (voice), or defaults (new)
    const [formData, setFormData] = useState({
        amount: transaction?.amount || initialData?.amount || 0,
        category: transaction?.category || initialData?.category || '',
        categoryType: transaction?.categoryType || initialData?.categoryType || (localStorage.getItem(`last_category_${transaction?.type || initialData?.type || initialType || 'expense'}`) as CategoryType) || 'need' as CategoryType,
        note: transaction?.note || initialData?.note || '',
        type: transaction?.type || initialData?.type || initialType || 'expense' as 'income' | 'expense',
        date: transaction?.date || (initialData?.date ? new Date(initialData.date).getTime() : now.getTime()),
        tripId: transaction?.tripId || defaultTripId || '' // NEW
    });

    const [trips, setTrips] = useState<Trip[]>([]);
    const [isScanning, setIsScanning] = useState(false);
    const [categoryTypes, setCategoryTypes] = useState<CategoryTypeConfig[]>([]);

    // Fetch active trips
    useEffect(() => {
        const fetchTrips = async () => {
            try {
                const userTrips = await getTrips(userId);
                // Only show active trips for selection, unless editing a transaction already in a completed trip
                const activeTrips = userTrips.filter(t => t.status === 'active' || t.id === formData.tripId);
                setTrips(activeTrips);
            } catch (error) {
                console.error('Error fetching trips:', error);
            }
        };
        fetchTrips();
    }, [userId, formData.tripId]);

    // Subscribe to category types from Firestore
    useEffect(() => {
        const unsubscribe = subscribeToCategoryTypes(userId, (types) => {
            setCategoryTypes(types);
        });
        return () => unsubscribe();
    }, [userId]);

    // Set default category type when categoryTypes are loaded
    useEffect(() => {
        if (categoryTypes.length > 0 && !transaction && !initialData?.categoryType) {
            const defaultType = categoryTypes.find(c => c.transactionType === formData.type);
            if (defaultType) {
                setFormData(prev => ({ ...prev, categoryType: defaultType.name as CategoryType }));
            }
        }
    }, [categoryTypes, transaction, initialData, formData.type]);

    // Update category type inference when category changes
    useEffect(() => {
        if (!transaction && initialData?.category && !formData.categoryType) {
            // Simple heuristic for new voice transactions
            const lowerCat = initialData.category.toLowerCase();
            if (['salary', 'freelance', 'investment'].some(k => lowerCat.includes(k))) {
                setFormData(prev => ({ ...prev, categoryType: 'income' as CategoryType }));
            } else if (['rent', 'bill', 'grocery', 'transport'].some(k => lowerCat.includes(k))) {
                setFormData(prev => ({ ...prev, categoryType: 'need' }));
            }
        }
    }, [transaction, initialData, formData.categoryType]);


    const handleScanReceipt = async (e: React.ChangeEvent<HTMLInputElement>) => {
        const file = e.target.files?.[0];
        if (!file) return;

        setIsScanning(true);
        try {
            const data = await scanReceipt(file);
            console.log('Scanned data:', data);
            if (data) {
                setFormData(prev => ({
                    ...prev,
                    amount: data.amount || prev.amount,
                    category: data.category || prev.category,
                    note: data.note || prev.note,
                    date: data.date ? new Date(data.date).getTime() : prev.date
                }));
            }
        } catch (error) {
            console.error('Scan failed:', error);
            showToast('Could not read receipt. Please try again or enter manually.', 'error');
        } finally {
            setIsScanning(false);
        }
    };

    const handleSubmit = async (e: React.FormEvent) => {
        e.preventDefault();

        if (!formData.category || formData.amount <= 0) {
            showToast('Please fill all required fields', 'warning');
            return;
        }


        const txnData: Omit<Transaction, 'id' | 'userId'> = {
            amount: formData.amount,
            category: formData.category,
            categoryType: formData.categoryType,
            note: formData.note,
            type: formData.type,
            date: formData.date,
            tripId: formData.tripId || null
        };
        
        // Save last used category for this type
        localStorage.setItem(`last_category_${formData.type}`, formData.categoryType);

        try {
            if (transaction?.id) {
                await updateTransaction(transaction.id, txnData);
            } else {
                await addTransaction(userId, txnData);
            }
            if (onSuccess) {
                onSuccess();
            } else {
                onClose();
            }
        } catch (error) {
            console.error('Error saving transaction:', error);
            showToast('Failed to save transaction', 'error');
        }
    };

    const dateValue = new Date(formData.date).toISOString().split('T')[0];
    const timeValue = new Date(formData.date).toTimeString().slice(0, 5);

    const handleDateChange = (newDate: string) => {
        const currentTime = new Date(formData.date);
        const [year, month, day] = newDate.split('-').map(Number);
        currentTime.setFullYear(year, month - 1, day);
        setFormData({ ...formData, date: currentTime.getTime() });
    };

    const handleTimeChange = (newTime: string) => {
        const currentDate = new Date(formData.date);
        const [hours, minutes] = newTime.split(':').map(Number);
        currentDate.setHours(hours, minutes);
        setFormData({ ...formData, date: currentDate.getTime() });
    };

    return (
        <div className="modal-overlay" onClick={onClose}>
            <div className="modal-card" onClick={(e) => e.stopPropagation()}>
                <div className="modal-header">
                    <h2>{transaction ? 'Edit Transaction' : 'Add Transaction'}</h2>
                    <div className="flex items-center gap-2">
                        {!transaction && (
                            <>
                                <input
                                    type="file"
                                    id="receipt-upload"
                                    accept="image/*"
                                    className="hidden"
                                    onChange={handleScanReceipt}
                                    disabled={isScanning}
                                />
                                <label
                                    htmlFor="receipt-upload"
                                    className={clsx(
                                        "flex items-center gap-2 px-3 py-1.5 rounded-full text-xs font-medium cursor-pointer transition-all",
                                        isScanning ? "bg-blue-500/20 text-blue-400" : "bg-white/10 hover:bg-white/20 text-white"
                                    )}
                                    aria-label="Scan Receipt"
                                >
                                    {isScanning ? <Loader2 size={14} className="animate-spin" /> : <Camera size={14} />}
                                    {isScanning ? 'Scanning...' : 'Scan Receipt'}
                                </label>
                            </>
                        )}
                        <button className="modal-close" onClick={onClose} aria-label="Close Modal">
                            <X size={24} />
                        </button>
                    </div>
                </div>

                <form onSubmit={handleSubmit} className="transaction-form">
                    <div className="input-wrapper">
                        <label className="input-label">Type</label>
                        <div className="type-selector">
                            <button
                                type="button"
                                className={clsx('type-option', formData.type === 'expense' && 'active expense')}
                                onClick={() => {
                                    const lastCat = localStorage.getItem('last_category_expense') as CategoryType;
                                    setFormData({ 
                                        ...formData, 
                                        type: 'expense',
                                        categoryType: lastCat || 'need'
                                    });
                                }}
                                aria-label="Select Expense Type"
                            >
                                Expense
                            </button>
                            <button
                                type="button"
                                className={clsx('type-option', formData.type === 'income' && 'active income')}
                                onClick={() => {
                                    const lastCat = localStorage.getItem('last_category_income') as CategoryType;
                                    setFormData({ 
                                        ...formData, 
                                        type: 'income',
                                        categoryType: lastCat || 'salary'
                                    });
                                }}
                                aria-label="Select Income Type"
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
                        <label className="input-label">Description (Optional)</label>
                        <Input
                            value={formData.category}
                            onChange={(e) => setFormData({ ...formData, category: e.target.value })}
                            placeholder={formData.type === 'income' ? "e.g., Monthly salary" : "e.g., Groceries"}
                            required
                        />
                    </div>

                    <div className="input-wrapper">
                        <label className="input-label">Category Type</label>
                        <select
                            value={formData.categoryType}
                            onChange={(e) => setFormData({ ...formData, categoryType: e.target.value as CategoryType })}
                            className="category-type-select"
                            aria-label="Select Category Type"
                        >
                            {categoryTypes
                                .filter(catType => catType.transactionType === formData.type)
                                .map(catType => (
                                    <option key={catType.id} value={catType.name}>
                                        {catType.name}
                                    </option>
                                ))}
                        </select>
                        <p className="category-type-desc">Choose a category type to organize your transaction</p>
                    </div>

                    {formData.type === 'expense' && trips.length > 0 && (
                        <div className="input-wrapper">
                            <label className="input-label">Link to Trip (Optional)</label>
                            <select
                                value={formData.tripId}
                                onChange={(e) => setFormData({ ...formData, tripId: e.target.value })}
                                className="w-full bg-gray-800 text-white rounded-lg px-4 py-2 border border-gray-700 outline-none focus:ring-2 focus:ring-blue-500"
                                aria-label="Select Trip"
                            >
                                <option value="">Select a trip...</option>
                                {trips.map(trip => (
                                    <option key={trip.id} value={trip.id}>
                                        {trip.name}
                                    </option>
                                ))}
                            </select>
                        </div>
                    )}

                    <div className="input-wrapper">
                        <label className="input-label">Note (Optional)</label>
                        <Input
                            value={formData.note}
                            onChange={(e) => setFormData({ ...formData, note: e.target.value })}
                            placeholder="Add a note..."
                        />
                    </div>

                    <div className="date-time-row">
                        <div className="input-wrapper">
                            <label className="input-label">Date</label>
                            <Input
                                type="date"
                                value={dateValue}
                                onChange={(e) => handleDateChange(e.target.value)}
                                required
                            />
                        </div>
                        <div className="input-wrapper">
                            <label className="input-label">Time</label>
                            <Input
                                type="time"
                                value={timeValue}
                                onChange={(e) => handleTimeChange(e.target.value)}
                                required
                            />
                        </div>
                    </div>

                    <div className="modal-actions">
                        <Button type="button" variant="ghost" onClick={onClose}>
                            Cancel
                        </Button>
                        <Button type="submit" variant="primary">
                            {transaction ? 'Update' : 'Add'}
                        </Button>
                    </div>
                </form>
            </div>
        </div>
    );
}
