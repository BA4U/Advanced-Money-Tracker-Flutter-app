import { useMemo, useState } from 'react';
import { Trash2, Edit2, MapPin, Calendar } from 'lucide-react';
import { Card } from './Card';
import type { Trip } from '../types';

interface TripCardProps {
    trip: Trip;
    spent: number;
    currencySymbol: string;
    onEdit: (trip: Trip) => void;
    onDelete: (id: string) => void;
    onViewDetails: (trip: Trip) => void;
}

export function TripCard({ trip, spent, currencySymbol, onEdit, onDelete, onViewDetails }: TripCardProps) {
    const progress = useMemo(() => {
        if (trip.budget <= 0) return 0;
        return Math.min(100, (spent / trip.budget) * 100);
    }, [trip.budget, spent]);

    const remaining = trip.budget - spent;
    const isOverBudget = remaining < 0;

    // Fix: Move Date.now() to state to keep render pure
    const [now] = useState(() => Date.now());

    const daysLeft = useMemo(() => {
        const end = trip.endDate;
        if (now > end) return 0;
        const diff = end - now;
        return Math.ceil(diff / (1000 * 60 * 60 * 24));
    }, [trip.endDate, now]);

    return (
        <Card className="relative group bg-gray-900 border-gray-800 hover:border-gray-700 transition-all">
            <div className="absolute top-4 right-4 flex gap-2 opacity-100 md:opacity-0 md:group-hover:opacity-100 transition-opacity z-10">
                <button
                    onClick={(e) => { e.stopPropagation(); onEdit(trip); }}
                    className="p-2 bg-gray-800 rounded-lg text-gray-400 hover:text-white hover:bg-gray-700"
                    aria-label="Edit Trip"
                >
                    <Edit2 size={14} />
                </button>
                <button
                    onClick={(e) => { e.stopPropagation(); if (trip.id) onDelete(trip.id); }}
                    className="p-2 bg-gray-800 rounded-lg text-red-400 hover:text-red-300 hover:bg-red-900/20"
                    aria-label="Delete Trip"
                >
                    <Trash2 size={14} />
                </button>
            </div>

            <div
                className="cursor-pointer"
                onClick={() => onViewDetails(trip)}
            >
                <div className="flex items-start justify-between mb-4">
                    <div>
                        <h3 className="text-lg font-bold text-white flex items-center gap-2">
                            <MapPin size={18} className="text-blue-400" />
                            {trip.name}
                        </h3>
                        <div className="flex items-center gap-2 text-xs text-gray-500 mt-1">
                            <Calendar size={12} />
                            {new Date(trip.startDate).toLocaleDateString()} - {new Date(trip.endDate).toLocaleDateString()}
                        </div>
                    </div>
                </div>

                <div className="grid grid-cols-2 gap-4 mb-4">
                    <div className="bg-gray-800/50 p-3 rounded-lg border border-gray-800">
                        <div className="text-xs text-gray-400 mb-1">Budget</div>
                        <div className="text-lg font-bold text-white">
                            {currencySymbol}{trip.budget.toLocaleString()}
                        </div>
                    </div>
                    <div className="bg-gray-800/50 p-3 rounded-lg border border-gray-800">
                        <div className="text-xs text-gray-400 mb-1">Spent</div>
                        <div className={`text-lg font-bold ${isOverBudget ? 'text-red-400' : 'text-green-400'}`}>
                            {currencySymbol}{spent.toLocaleString()}
                        </div>
                    </div>
                </div>

                <div className="space-y-2">
                    <div className="flex justify-between text-xs">
                        <span className="text-gray-400">
                            {isOverBudget ? 'Over Budget' : 'Remaining'}
                        </span>
                        <span className={`font-bold ${isOverBudget ? 'text-red-400' : 'text-blue-400'}`}>
                            {currencySymbol}{Math.abs(remaining).toLocaleString()}
                        </span>
                    </div>

                    <div className="h-2 bg-gray-800 rounded-full overflow-hidden">
                        <div
                            className={`h-full rounded-full transition-all duration-500 ${isOverBudget ? 'bg-red-500' : 'bg-blue-500'
                                }`}
                            style={{ width: `${progress}%` }}
                        />
                    </div>
                </div>

                {daysLeft > 0 ? (
                    <div className="mt-4 flex justify-end">
                        <span className="text-xs text-blue-400 bg-blue-400/10 px-2 py-1 rounded-full">
                            {daysLeft} days left
                        </span>
                    </div>
                ) : (
                    <div className="mt-4 flex justify-end">
                        <span className="text-xs text-gray-500 bg-gray-800 px-2 py-1 rounded-full">
                            Completed
                        </span>
                    </div>
                )}
            </div>
        </Card>
    );
}
