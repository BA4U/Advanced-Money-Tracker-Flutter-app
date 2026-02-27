import { useState, useEffect, useCallback } from 'react';
import { useParams, useNavigate } from 'react-router-dom';
import { ArrowLeft, Plus, Calendar, Wallet } from 'lucide-react';
import { Button } from '../components/Button';
import { Card } from '../components/Card';
import { PieChart } from '../components/PieChart';
import { TransactionModal } from '../components/TransactionModal';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { getTrips, getTripTransactions, calculateBalance, getCategoryTypeBreakdown, getUserProfile } from '../services/firestore';
import type { Trip, Transaction, UserProfile } from '../types';

export function TripDetail() {
    const { id } = useParams<{ id: string }>();
    const { user } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const navigate = useNavigate();

    const [trip, setTrip] = useState<Trip | null>(null);
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [loading, setLoading] = useState(true);
    const [isTransactionModalOpen, setIsTransactionModalOpen] = useState(false);
    const [editingTransaction, setEditingTransaction] = useState<Transaction | null>(null);
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
    const [now] = useState(() => Date.now());

    const currencySymbol = userProfile?.currency ? (userProfile.currency === 'INR' ? '₹' : '$') : '$';

    const fetchData = useCallback(async () => {
        if (!user || !id) return;
        try {
            const workspaceId = activeWorkspace?.id || user.uid;

            // Fetch trip details - somewhat inefficient but accurate. optimizing later if needed
            const allTrips = await getTrips(workspaceId);
            const currentTrip = allTrips.find(t => t.id === id);

            if (!currentTrip) {
                navigate('/trips');
                return;
            }
            setTrip(currentTrip);

            // Fetch transactions
            const tripTransactions = await getTripTransactions(workspaceId, id);
            setTransactions(tripTransactions);
        } catch (error) {
            console.error('Error fetching trip details:', error);
        } finally {
            setLoading(false);
        }
    }, [user, id, navigate, activeWorkspace?.id]);

    useEffect(() => {
        if (user) {
            getUserProfile(user.uid).then(setUserProfile);
            fetchData();
        }
    }, [user, id, fetchData]);

    const handleTransactionSuccess = () => {
        fetchData(); // Refresh data
        setIsTransactionModalOpen(false);
        setEditingTransaction(null);
    };

    if (loading || !trip) {
        return (
            <div className="flex items-center justify-center h-64">
                <div className="animate-spin rounded-full h-8 w-8 border-b-2 border-blue-500" />
            </div>
        );
    }

    const { expense: totalSpent } = calculateBalance(transactions);
    const remainingBudget = trip.budget - totalSpent;
    const isOverBudget = remainingBudget < 0;
    const percentUsed = Math.min(100, (totalSpent / trip.budget) * 100);

    // Analytics
    const categoryBreakdown = getCategoryTypeBreakdown(transactions);
    const pieChartData = [
        { name: 'Need', value: categoryBreakdown.need, color: '#EF4444' },
        { name: 'Want', value: categoryBreakdown.want, color: '#F59E0B' },
        { name: 'Investment', value: categoryBreakdown.investment, color: '#10B981' },
        { name: 'Savings', value: categoryBreakdown.savings, color: '#3B82F6' },
    ].filter(item => item.value > 0);

    return (
        <div className="p-6">
            <div className="mb-6">
                <button
                    onClick={() => navigate('/trips')}
                    className="flex items-center text-gray-400 hover:text-white mb-4 transition-colors"
                >
                    <ArrowLeft size={20} className="mr-2" />
                    Back to Trips
                </button>

                <div className="flex justify-between items-start">
                    <div>
                        <h1 className="text-2xl font-bold text-white mb-2">{trip.name}</h1>
                        <div className="flex gap-4 text-sm text-gray-400">
                            <span className="flex items-center gap-1">
                                <Calendar size={14} />
                                {new Date(trip.startDate).toLocaleDateString()} - {new Date(trip.endDate).toLocaleDateString()}
                            </span>
                            <span className="flex items-center gap-1">
                                <Wallet size={14} />
                                Budget: {currencySymbol}{trip.budget.toLocaleString()}
                            </span>
                        </div>
                    </div>
                    <Button onClick={() => setIsTransactionModalOpen(true)} className="flex items-center gap-2">
                        <Plus size={20} />
                        Add Expense
                    </Button>
                </div>
            </div>

            {/* Overview Cards */}
            <div className="grid grid-cols-1 md:grid-cols-3 gap-6 mb-8">
                <Card className="p-4 bg-gray-900 border-gray-800">
                    <div className="text-sm text-gray-400 mb-1">Total Spent</div>
                    <div className={`text-2xl font-bold ${isOverBudget ? 'text-red-400' : 'text-white'}`}>
                        {currencySymbol}{totalSpent.toLocaleString()}
                    </div>
                    <div className="mt-2 text-xs text-gray-500">
                        {transactions.length} transactions
                    </div>
                </Card>

                <Card className="p-4 bg-gray-900 border-gray-800">
                    <div className="text-sm text-gray-400 mb-1">Remaining Budget</div>
                    <div className={`text-2xl font-bold ${isOverBudget ? 'text-red-400' : 'text-green-400'}`}>
                        {currencySymbol}{remainingBudget.toLocaleString()}
                    </div>
                    <div className="w-full bg-gray-800 h-1.5 rounded-full mt-3 overflow-hidden">
                        <div
                            className={`h-full rounded-full ${isOverBudget ? 'bg-red-500' : 'bg-blue-500'}`}
                            style={{ width: `${percentUsed}%` } as React.CSSProperties}
                        />
                    </div>
                </Card>

                <Card className="p-4 bg-gray-900 border-gray-800">
                    <div className="text-sm text-gray-400 mb-1">Daily Average</div>
                    <div className="text-2xl font-bold text-blue-400">
                        {currencySymbol}{(totalSpent / Math.max(1, (now - trip.startDate) / (1000 * 60 * 60 * 24))).toFixed(0)}
                    </div>
                    <div className="mt-2 text-xs text-gray-500">
                        per day so far
                    </div>
                </Card>
            </div>

            {/* Chart & Transactions */}
            <div className="grid grid-cols-1 lg:grid-cols-3 gap-8">
                {/* Analytics */}
                <div className="lg:col-span-1 space-y-6">
                    <Card className="p-6 bg-gray-900 border-gray-800">
                        <h3 className="text-lg font-bold text-white mb-4">Spending Breakdown</h3>
                        {pieChartData.length > 0 ? (
                            <div className="h-64">
                                <PieChart data={categoryBreakdown} income={trip.budget} currencySymbol={currencySymbol} />
                            </div>
                        ) : (
                            <div className="h-64 flex items-center justify-center text-gray-500">
                                No expenses yet
                            </div>
                        )}
                    </Card>
                </div>

                {/* Transactions List */}
                <div className="lg:col-span-2">
                    <h3 className="text-lg font-bold text-white mb-4">Trip Transactions</h3>
                    <div className="space-y-4">
                        {transactions.length === 0 ? (
                            <div className="text-center py-8 text-gray-500 bg-gray-900 rounded-xl border border-gray-800">
                                No transactions added to this trip yet.
                            </div>
                        ) : (
                            transactions.map(t => (
                                <Card key={t.id} className="p-4 bg-gray-900 border-gray-800 flex justify-between items-center hover:bg-gray-800/50 transition-colors">
                                    <div className="flex items-center gap-4">
                                        <div className="w-10 h-10 rounded-full bg-gray-800 flex items-center justify-center text-xl">
                                            {/* We could use category icon here if available */}
                                            Easy
                                        </div>
                                        <div>
                                            <div className="font-medium text-white">{t.category}</div>
                                            <div className="text-xs text-gray-400">
                                                {new Date(t.date).toLocaleDateString()} • {t.note || 'No note'}
                                            </div>
                                        </div>
                                    </div>
                                    <div className="text-right">
                                        <div className="font-bold text-red-400">
                                            -{currencySymbol}{t.amount.toLocaleString()}
                                        </div>
                                        <div className="text-xs text-gray-500 capitalize">
                                            {t.categoryType}
                                        </div>
                                    </div>
                                </Card>
                            ))
                        )}
                    </div>
                </div>
            </div>

            {isTransactionModalOpen && user && (
                <TransactionModal
                    transaction={editingTransaction}
                    onClose={() => {
                        setIsTransactionModalOpen(false);
                        setEditingTransaction(null);
                    }}
                    userId={activeWorkspace?.id || user.uid}
                    defaultTripId={trip.id} // We will add this prop to TransactionModal
                    currencySymbol={currencySymbol}
                    onSuccess={handleTransactionSuccess}
                />
            )}
        </div>
    );
}
