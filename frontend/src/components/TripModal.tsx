import { useState, useEffect } from 'react';
import { X, Calendar } from 'lucide-react';
import { Button } from './Button';
import { Input } from './Input';
import { addTrip, updateTrip } from '../services/firestore';
import type { Trip } from '../types';

interface TripModalProps {
    trip?: Trip | null;
    onClose: () => void;
    userId: string;
    onSuccess: () => void;
}

export function TripModal({ trip, onClose, userId, onSuccess }: TripModalProps) {
    const [name, setName] = useState('');
    const [budget, setBudget] = useState('');
    const [startDate, setStartDate] = useState('');
    const [endDate, setEndDate] = useState('');
    const [loading, setLoading] = useState(false);
    const [error, setError] = useState('');

    useEffect(() => {
        if (trip) {
            setName(trip.name);
            setBudget(trip.budget.toString());
            // Convert timestamps back to YYYY-MM-DD for input
            setStartDate(new Date(trip.startDate).toISOString().split('T')[0]);
            setEndDate(new Date(trip.endDate).toISOString().split('T')[0]);
        } else {
            setName('');
            setBudget('');
            setStartDate('');
            setEndDate('');
        }
    }, [trip]);

    const handleSubmit = async (e: React.FormEvent) => {
        e.preventDefault();
        setError('');
        setLoading(true);

        try {
            if (!name || !budget || !startDate || !endDate) {
                throw new Error('Please fill in all fields');
            }

            const budgetNum = parseFloat(budget);
            if (isNaN(budgetNum) || budgetNum <= 0) {
                throw new Error('Please enter a valid budget amount');
            }

            const startTimestamp = new Date(startDate).getTime();
            const endTimestamp = new Date(endDate).getTime();

            if (endTimestamp < startTimestamp) {
                throw new Error('End date cannot be before start date');
            }

            if (trip?.id) {
                await updateTrip(trip.id, {
                    name,
                    budget: budgetNum,
                    startDate: startTimestamp,
                    endDate: endTimestamp,
                });
            } else {
                await addTrip(userId, {
                    name,
                    budget: budgetNum,
                    startDate: startTimestamp,
                    endDate: endTimestamp,
                    status: 'active',
                    createdAt: Date.now()
                });
            }

            onSuccess();
            onClose();
        } catch (err: unknown) {
            console.error('Error saving trip:', err);
            const error = err as { message?: string };
            setError(error.message || 'Failed to save trip');
        } finally {
            setLoading(false);
        }
    };

    return (
        <div className="fixed inset-0 bg-black/80 backdrop-blur-sm z-50 flex items-center justify-center p-4">
            <div className="bg-gray-900 border border-gray-800 rounded-2xl w-full max-w-md overflow-hidden shadow-xl animate-in fade-in zoom-in duration-200">
                <div className="flex justify-between items-center p-4 border-b border-gray-800 bg-gray-900/50">
                    <h2 className="text-lg font-bold text-white">
                        {trip ? 'Edit Trip' : 'New Trip'}
                    </h2>
                    <button
                        onClick={onClose}
                        className="p-2 text-gray-400 hover:text-white rounded-lg hover:bg-gray-800 transition-colors"
                    >
                        <X size={20} />
                    </button>
                </div>

                <form onSubmit={handleSubmit} className="p-4 space-y-4">
                    {error && (
                        <div className="p-3 bg-red-500/10 border border-red-500/20 rounded-lg text-red-400 text-sm">
                            {error}
                        </div>
                    )}

                    <Input
                        label="Trip Name"
                        value={name}
                        onChange={(e) => setName(e.target.value)}
                        placeholder="e.g., Summer Vacation, Paris Trip"
                        required
                    />

                    <Input
                        label="Budget"
                        type="number"
                        value={budget}
                        onChange={(e) => setBudget(e.target.value)}
                        placeholder="0.00"
                        min="0"
                        step="0.01"
                        required
                    />

                    <div className="grid grid-cols-2 gap-4">
                        <div>
                            <label className="block text-sm font-medium text-gray-300 mb-1">
                                Start Date
                            </label>
                            <div className="relative">
                                <input
                                    type="date"
                                    value={startDate}
                                    onChange={(e) => setStartDate(e.target.value)}
                                    className="w-full bg-gray-800 text-white rounded-lg pl-10 pr-4 py-2 border border-gray-700 focus:ring-2 focus:ring-blue-500 focus:border-transparent outline-none transition-all placeholder-gray-500"
                                    required
                                />
                                <Calendar size={16} className="absolute left-3 top-1/2 -translate-y-1/2 text-gray-500" />
                            </div>
                        </div>
                        <div>
                            <label className="block text-sm font-medium text-gray-300 mb-1">
                                End Date
                            </label>
                            <div className="relative">
                                <input
                                    type="date"
                                    value={endDate}
                                    onChange={(e) => setEndDate(e.target.value)}
                                    className="w-full bg-gray-800 text-white rounded-lg pl-10 pr-4 py-2 border border-gray-700 focus:ring-2 focus:ring-blue-500 focus:border-transparent outline-none transition-all placeholder-gray-500"
                                    required
                                />
                                <Calendar size={16} className="absolute left-3 top-1/2 -translate-y-1/2 text-gray-500" />
                            </div>
                        </div>
                    </div>

                    <div className="pt-4 flex gap-3">
                        <Button
                            type="button"
                            variant="secondary"
                            className="flex-1"
                            onClick={onClose}
                        >
                            Cancel
                        </Button>
                        <Button
                            type="submit"
                            className="flex-1"
                            isLoading={loading}
                        >
                            {trip ? 'Save Changes' : 'Create Trip'}
                        </Button>
                    </div>
                </form>
            </div>
        </div>
    );
}
