import { useMemo } from 'react';
import { Card } from './Card';
import type { RecurringTransaction } from '../types';

interface FixedMonthlyStatsProps {
    rules: RecurringTransaction[];
    currencySymbol: string;
}

export function FixedMonthlyStats({ rules, currencySymbol }: FixedMonthlyStatsProps) {
    const stats = useMemo(() => {
        let fixedIncome = 0;
        let fixedExpense = 0;

        rules.forEach(rule => {
            if (!rule.active) return;

            // Normalize to monthly
            let monthlyAmount = rule.amount;
            if (rule.frequency === 'weekly') monthlyAmount *= 4;
            if (rule.frequency === 'yearly') monthlyAmount /= 12;
            if (rule.frequency === 'daily') monthlyAmount *= 30;

            if (rule.type === 'income') {
                fixedIncome += monthlyAmount;
            } else {
                fixedExpense += monthlyAmount;
            }
        });

        return { fixedIncome, fixedExpense };
    }, [rules]);

    return (
        <Card className="fixed-stats-card" style={{ marginTop: '1rem', background: 'linear-gradient(135deg, rgba(255,255,255,0.05) 0%, rgba(255,255,255,0.02) 100%)' }}>
            <h3 style={{ fontSize: '1.1rem', marginBottom: '1rem', color: '#e2e8f0' }}>📅 Fixed Monthly Forecast</h3>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '1rem' }}>
                <div style={{ padding: '1rem', borderRadius: '12px', background: 'rgba(34, 197, 94, 0.1)', border: '1px solid rgba(34, 197, 94, 0.2)' }}>
                    <div style={{ fontSize: '0.9rem', color: '#86efac', marginBottom: '0.25rem' }}>Fixed Income</div>
                    <div style={{ fontSize: '1.5rem', fontWeight: 'bold', color: '#4ade80' }}>
                        {currencySymbol}{stats.fixedIncome.toFixed(0)}
                    </div>
                </div>
                <div style={{ padding: '1rem', borderRadius: '12px', background: 'rgba(239, 68, 68, 0.1)', border: '1px solid rgba(239, 68, 68, 0.2)' }}>
                    <div style={{ fontSize: '0.9rem', color: '#fca5a5', marginBottom: '0.25rem' }}>Fixed Needs</div>
                    <div style={{ fontSize: '1.5rem', fontWeight: 'bold', color: '#f87171' }}>
                        {currencySymbol}{stats.fixedExpense.toFixed(0)}
                    </div>
                </div>
            </div>
            <div style={{ marginTop: '1rem', fontSize: '0.85rem', color: '#94a3b8', textAlign: 'center' }}>
                You have <strong>{currencySymbol}{(stats.fixedIncome - stats.fixedExpense).toFixed(0)}</strong> remaining after fixed costs.
            </div>
        </Card>
    );
}
