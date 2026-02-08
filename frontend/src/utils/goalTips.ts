import type { Goal } from '../types';

export function calculateGoalTip(goal: Goal, currencySymbol: string): string {
    const target = Number(goal.targetAmount) || 0;
    const saved = Number(goal.currentSaved) || 0;
    const remaining = Math.max(0, target - saved);

    if (remaining <= 0) {
        return 'Goal achieved! You reached your target. 🎉';
    }

    if (!goal.targetDate) {
        return 'Set a target date to get a personalized savings plan.';
    }

    const today = new Date();
    today.setHours(0, 0, 0, 0);
    const targetDate = new Date(goal.targetDate);
    targetDate.setHours(0, 0, 0, 0);

    const diffTime = targetDate.getTime() - today.getTime();
    const diffDays = Math.ceil(diffTime / (1000 * 60 * 60 * 24));

    if (diffDays <= 0) {
        return 'The target date has passed. Time to review your goal!';
    }

    // Formatting for currency
    const format = (val: number) => {
        return `${currencySymbol}${val.toLocaleString(undefined, { maximumFractionDigits: 0 })}`;
    };

    // Logic based on urgency
    if (diffDays < 7) {
        // Very urgent: Daily target
        const perDay = Math.ceil(remaining / diffDays);
        return `To reach your goal in ${diffDays} day${diffDays === 1 ? '' : 's'}, save about ${format(perDay)} each day.`;
    }

    if (diffDays < 30) {
        // Medium term: Weekly target
        const weeks = Math.ceil(diffDays / 7);
        const perWeek = Math.ceil(remaining / weeks);
        return `Save about ${format(perWeek)} this week to stay on track for your target.`;
    }

    // Long term: Monthly target
    const months = Math.ceil(diffDays / 30);
    const perMonth = Math.ceil(remaining / months);

    const suggestions = [
        `Save ${format(perMonth)} per month to reach your goal by ${targetDate.toLocaleDateString(undefined, { month: 'short', year: 'numeric' })}.`,
        `To hit this target, aim for ${format(perMonth)} in savings each month.`,
        `A monthly contribution of ${format(perMonth)} will get you to the finish line!`
    ];

    // Pick one based on goal ID for a bit of static "variety"
    const index = goal.id ? goal.id.length % suggestions.length : 0;
    return suggestions[index];
}
