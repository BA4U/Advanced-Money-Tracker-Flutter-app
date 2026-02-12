import { useMemo } from 'react';
import { Calendar, Pencil, Trash2, Target, PiggyBank, Sparkles } from 'lucide-react';
import type { Goal } from '../types';
import { calculateGoalTip } from '../utils/goalTips';
import './GoalCard.css';

type Props = {
    goal: Goal;
    currencySymbol: string;
    onEdit?: (goal: Goal) => void;
    onDelete?: (id: string) => void;
};

function formatDate(ts?: number) {
    if (!ts) return 'No date';
    return new Date(ts).toLocaleDateString(undefined, {
        day: '2-digit',
        month: 'short',
        year: 'numeric',
    });
}

export function GoalCard({ goal, currencySymbol, onEdit, onDelete }: Props) {
    const target = goal.targetAmount ?? 0;
    const saved = goal.currentSaved ?? 0;
    const percent = target > 0 ? Math.min(100, (saved / target) * 100) : 0;
    const remaining = Math.max(0, target - saved);

    const tip = useMemo(() => calculateGoalTip(goal, currencySymbol), [goal, currencySymbol]);

    return (
        <div className="goal-row-card">
            {/* LEFT */}
            <div>
                <div className="goal-row-title">
                    <span className="goal-row-name">{goal.name}</span>
                    <span className="goal-row-badge">{goal.category}</span>
                </div>

                <div className="goal-row-meta">
                    <span className="goal-row-meta-item meta-date"><Calendar size={14} /> {formatDate(goal.targetDate)}</span>
                    <span className="goal-row-meta-item meta-target"><Target size={14} /> {currencySymbol}{target.toLocaleString()}</span>
                    <span className="goal-row-meta-item meta-saved"><PiggyBank size={14} /> {currencySymbol}{saved.toLocaleString()}</span>
                </div>
            </div>

            {/* CENTER */}
            <div>
                <div className="goal-row-progress-top">
                    <span>Progress</span>
                    <span>{Math.round(percent)}%</span>
                </div>

                <div className="goal-row-progress-track">
                    <div
                        className="goal-row-progress-fill"
                        style={{ width: `${percent}%` }}
                    />
                </div>

                <div className="goal-row-progress-sub">
                    Remaining: {currencySymbol}{remaining.toLocaleString()}
                </div>
            </div>

            {/* TIP ROW - FULL WIDTH */}
            <div className="goal-row-tip">
                <div className="goal-row-tip-content">
                    <Sparkles size={14} className="tip-sparkle" />
                    <span>{tip}</span>
                </div>
            </div>

            {/* RIGHT - Only show if actions available */}
            {(onEdit || onDelete) && (
                <div className="goal-row-actions">
                    {onEdit && (
                        <button className="goal-row-action" onClick={() => onEdit(goal)} aria-label="Edit Goal">
                            <Pencil size={16} />
                        </button>
                    )}
                    {onDelete && (
                        <button className="goal-row-action" onClick={() => goal.id && onDelete(goal.id)} aria-label="Delete Goal">
                            <Trash2 size={16} />
                        </button>
                    )}
                </div>
            )}
        </div>
    );
}
