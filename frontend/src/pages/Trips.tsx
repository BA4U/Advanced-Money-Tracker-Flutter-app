import { useState, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { Plus, MapPin, Search } from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { Card } from '../components/Card';
import { Button } from '../components/Button';
import { TripCard } from '../components/TripCard';
import { TripModal } from '../components/TripModal';
import {
    deleteTrip,
    subscribeToTrips,
    subscribeToTransactions,
    calculateBalance
} from '../services/firestore';
import type { Trip, Transaction } from '../types';

export function Trips() {
    const { user } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const navigate = useNavigate();

    const [trips, setTrips] = useState<Trip[]>([]);
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [loading, setLoading] = useState(true);
    const [searchQuery, setSearchQuery] = useState('');

    const [isModalOpen, setIsModalOpen] = useState(false);
    const [editingTrip, setEditingTrip] = useState<Trip | null>(null);

    const currencySymbol = '$';

    useEffect(() => {
        if (!user) return;

        const workspaceId = activeWorkspace?.id || user.uid;

        // Subscribe to trips
        const unsubscribeTrips = subscribeToTrips(workspaceId, (data) => {
            setTrips(data);
            setLoading(false);
        });

        // Subscribe to transactions to calculate spent amounts
        const unsubscribeTransactions = subscribeToTransactions(workspaceId, (data) => {
            setTransactions(data);
        });

        return () => {
            unsubscribeTrips();
            unsubscribeTransactions();
        };
    }, [user, activeWorkspace?.id]);

    const handleDeleteTrip = async (id: string) => {
        if (window.confirm('Are you sure you want to delete this trip and its associations?')) {
            await deleteTrip(id);
        }
    };

    const getSpentForTrip = (tripId: string) => {
        const tripTxns = transactions.filter(t => t.tripId === tripId);
        const { expense } = calculateBalance(tripTxns);
        return expense;
    };

    const filteredTrips = trips.filter(trip =>
        trip.name.toLowerCase().includes(searchQuery.toLowerCase())
    );

    return (
        <div className="p-6">
            <div className="flex justify-between items-center mb-8">
                <div>
                    <h1 className="text-2xl font-bold text-white mb-2">My Trips</h1>
                    <p className="text-gray-400">Plan and track your travel budgets</p>
                </div>
                <Button onClick={() => setIsModalOpen(true)} className="flex items-center gap-2">
                    <Plus size={20} />
                    New Trip
                </Button>
            </div>

            <div className="mb-6 relative">
                <Search className="absolute left-3 top-1/2 -translate-y-1/2 text-gray-400" size={20} />
                <input
                    type="text"
                    placeholder="Search trips..."
                    className="w-full bg-gray-900 border border-gray-800 rounded-xl py-3 pl-12 pr-4 text-white focus:outline-none focus:border-blue-500 transition-colors"
                    value={searchQuery}
                    onChange={(e) => setSearchQuery(e.target.value)}
                />
            </div>

            {loading ? (
                <div className="flex items-center justify-center h-64">
                    <div className="animate-spin rounded-full h-8 w-8 border-b-2 border-blue-500" />
                </div>
            ) : filteredTrips.length === 0 ? (
                <Card className="p-12 text-center bg-gray-900 border-gray-800">
                    <div className="inline-flex items-center justify-center w-16 h-16 rounded-full bg-gray-800 text-gray-400 mb-4">
                        <MapPin size={32} />
                    </div>
                    <h3 className="text-xl font-bold text-white mb-2">No trips found</h3>
                    <p className="text-gray-400 mb-6">Start planning your next adventure by creating a trip budget.</p>
                    <Button onClick={() => setIsModalOpen(true)}>Create First Trip</Button>
                </Card>
            ) : (
                <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
                    {filteredTrips.map(trip => (
                        <TripCard
                            key={trip.id}
                            trip={trip}
                            spent={getSpentForTrip(trip.id!)}
                            currencySymbol={currencySymbol}
                            onEdit={(t) => {
                                setEditingTrip(t);
                                setIsModalOpen(true);
                            }}
                            onDelete={handleDeleteTrip}
                            onViewDetails={(t) => navigate(`/trips/${t.id}`)}
                        />
                    ))}
                </div>
            )}

            {isModalOpen && user && (
                <TripModal
                    trip={editingTrip}
                    onClose={() => {
                        setIsModalOpen(false);
                        setEditingTrip(null);
                    }}
                    userId={activeWorkspace?.id || user.uid}
                    onSuccess={() => {
                        // subscribe handles updates
                    }}
                />
            )}
        </div>
    );
}
