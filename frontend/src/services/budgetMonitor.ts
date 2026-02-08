import type { Transaction, Category, RecurringTransaction } from '../types';
import { getThisMonthTransactions, calculateBalance, getProjectedEOMBalance } from './firestore';
import { createNotification, getUserNotifications } from './notificationService';

export async function checkBudgetAlerts(
    userId: string,
    transactions: Transaction[],
    categories: Category[],
    recurringTransactions: RecurringTransaction[]
) {
    const thisMonthTransactions = getThisMonthTransactions(transactions);
    const existingNotifications = await getUserNotifications(userId, 50);

    // 1. Category Budget Checks
    for (const category of categories) {
        if (!category.budgetLimit || category.budgetLimit <= 0) continue;

        const categorySpending = thisMonthTransactions
            .filter(t => t.type === 'expense' && t.category === category.name)
            .reduce((sum, t) => sum + t.amount, 0);

        const usagePercent = (categorySpending / category.budgetLimit) * 100;

        // 80% Threshold
        if (usagePercent >= 80 && usagePercent < 100) {
            const alreadyNotified = existingNotifications.some(n => n.title.includes(category.name) && n.message.includes('80%'));

            if (!alreadyNotified) {
                await createNotification(
                    userId,
                    'alert',
                    `Budget Warning: ${category.name}`,
                    `You've used ${Math.round(usagePercent)}% of your ${category.name} budget (₹${categorySpending.toLocaleString()} / ₹${category.budgetLimit.toLocaleString()}).`,
                    '/dashboard'
                );
            }
        }

        // 100% Threshold
        if (usagePercent >= 100) {
            const alreadyNotified = existingNotifications.some(n => n.title.includes(category.name) && n.message.includes('exhausted'));

            if (!alreadyNotified) {
                await createNotification(
                    userId,
                    'alert',
                    `Budget Exhausted: ${category.name}`,
                    `You've reached your limit for ${category.name} this month. Try to minimize further spending in this category.`,
                    '/dashboard'
                );
            }
        }
    }

    // 2. Projected Balance Check (Forecasting Alert)
    const { total } = calculateBalance(transactions);
    const projection = getProjectedEOMBalance(total, transactions, recurringTransactions);

    if (projection.projectedBalance < 0) {
        const alreadyNotified = existingNotifications.some(n => n.title.includes('Projected Balance') && n.message.includes('negative'));

        if (!alreadyNotified) {
            await createNotification(
                userId,
                'alert',
                'Critical: Negative Projected Balance',
                `Warning: Based on your average spending, you are projected to end the month with ₹${Math.abs(projection.projectedBalance).toLocaleString()} in debt. We recommend reviewing your upcoming expenses.`,
                '/dashboard'
            );
        }
    }
}
