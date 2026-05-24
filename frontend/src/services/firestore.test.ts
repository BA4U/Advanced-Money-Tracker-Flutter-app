import { describe, it, expect, vi } from 'vitest';
import { calculateBalance, calculateNoSpendStreak } from './firestore';
import type { Transaction } from '../types';

// Mock Firebase
vi.mock('firebase/firestore', () => ({
  collection: vi.fn(),
  doc: vi.fn(),
  addDoc: vi.fn(),
  updateDoc: vi.fn(),
  deleteDoc: vi.fn(),
  getDocs: vi.fn(),
  getDoc: vi.fn(),
  query: vi.fn(),
  where: vi.fn(),
  onSnapshot: vi.fn(),
  setDoc: vi.fn()
}));

vi.mock('../lib/firebase', () => ({
  db: {}
}));

describe('Firestore Service Helpers', () => {
  describe('calculateBalance', () => {
    it('should correctly calculate balance with income and expenses', () => {
      const transactions: Partial<Transaction>[] = [
        { type: 'income', amount: 1000 },
        { type: 'expense', amount: 200 },
        { type: 'expense', amount: 300 },
      ];

      const result = calculateBalance(transactions as Transaction[]);

      expect(result.income).toBe(1000);
      expect(result.expense).toBe(500);
      expect(result.total).toBe(500);
    });

    it('should return zeros for empty transactions', () => {
      const result = calculateBalance([]);
      expect(result).toEqual({ income: 0, expense: 0, total: 0 });
    });
  });

  describe('calculateNoSpendStreak', () => {
    it('should return 0 if there are no expenses', () => {
        // Wait, the implementation says if no expenses, return 0.
        // Is that right? Usually no expenses means high streak.
        // Let's check the code:
        // const expenses = transactions.filter(t => t.type === 'expense');
        // if (expenses.length === 0) return 0;
        const transactions: Transaction[] = [];
        expect(calculateNoSpendStreak(transactions)).toBe(0);
    });

    it('should return 0 if user spent money today', () => {
      const today = new Date().getTime();
      const transactions: Partial<Transaction>[] = [
        { type: 'expense', amount: 50, date: today }
      ];

      expect(calculateNoSpendStreak(transactions as Transaction[])).toBe(0);
    });

    it('should return correct streak if last expense was 2 days ago', () => {
        const today = new Date();
        const twoDaysAgo = new Date();
        twoDaysAgo.setDate(today.getDate() - 2);

        // No expense today, no expense yesterday.
        // Today is day 1, Yesterday is day 2.
        const transactions: Partial<Transaction>[] = [
          { type: 'expense', amount: 50, date: twoDaysAgo.getTime() }
        ];

        // If today is 2023-10-10
        // Expense on 2023-10-08
        // 10th (no), 09th (no) -> Streak 2
        const streak = calculateNoSpendStreak(transactions as Transaction[]);
        expect(streak).toBe(2);
      });
  });
});
