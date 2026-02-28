import { useNavigate } from 'react-router-dom';
import { Target } from 'lucide-react';
import { Card } from './Card';
import { Button } from './Button';
import { GoalCard } from './GoalCard';
import type { Goal } from '../types';

interface GoalReminderWidgetProps {
    goals: Goal[];
    currencySymbol: string;
}

export function GoalReminderWidget({ goals, currencySymbol }: GoalReminderWidgetProps) {
    const navigate = useNavigate();

    // Filter active goals (not fully saved)
    const activeGoals = goals
        .filter(g => (g.currentSaved || 0) < g.targetAmount)
        .sort((a, b) => new Date(a.targetDate).getTime() - new Date(b.targetDate).getTime()) // Sort by urgency (date)
        .slice(0, 3); // Top 3

    if (activeGoals.length === 0) return null;

    return (
        <Card className="dashboard-card h-full">
            <div className="flex items-center justify-between mb-4" style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '1rem' }}>
                <div className="flex items-center gap-2" style={{ display: 'flex', alignItems: 'center', gap: '0.75rem' }}>
                    <div className="bg-blue-500/10 p-2 rounded-lg" style={{ background: 'rgba(59, 130, 246, 0.1)', padding: '0.5rem', borderRadius: '0.5rem', display: 'flex' }}>
                        <Target className="w-5 h-5 text-blue-500" style={{ color: '#3b82f6', width: '20px', height: '20px' }} />
                    </div>
                    <h3 className="font-bold text-white text-lg" style={{ fontWeight: 'bold', color: 'white', fontSize: '1.125rem', margin: 0 }}>Goal Reminders</h3>
                </div>
                <Button
                    variant="ghost"
                    size="sm"
                    onClick={() => navigate('/goals')}
                    className="text-gray-400 hover:text-white"
                >
                    View All
                </Button>
            </div>

            <div style={{ display: 'flex', flexDirection: 'column', gap: '12px', width: '100%' }}>
                {activeGoals.map(goal => (
                    <GoalCard
                        key={goal.id}
                        goal={goal}
                        currencySymbol={currencySymbol}
                    />
                ))}
            </div>
        </Card>
    );
}
