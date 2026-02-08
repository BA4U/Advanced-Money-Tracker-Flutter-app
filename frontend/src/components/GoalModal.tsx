import React, { useEffect, useMemo, useState } from 'react';
import { X, Calendar, Tag, Target, PiggyBank } from 'lucide-react';
import { Button } from './Button';
import type { Goal } from '../types';

interface GoalModalProps {
  isOpen: boolean;
  onClose: () => void;
  onSave: (goal: Omit<Goal, 'id' | 'userId' | 'createdAt'>) => Promise<void>;
  initialGoal?: Goal;
  currencySymbol: string;
}

type FormState = {
  name: string;
  targetAmount: string;
  currentSaved: string;
  category: string;
  targetDate: string; // YYYY-MM-DD
};

function toYYYYMMDD(ts?: number) {
  if (!ts) return '';
  try {
    return new Date(ts).toISOString().split('T')[0];
  } catch {
    return '';
  }
}

function toTimestampFromYYYYMMDD(value: string) {
  // date input returns YYYY-MM-DD; create local date at 00:00
  const [y, m, d] = value.split('-').map(Number);
  if (!y || !m || !d) return null;
  const dt = new Date(y, m - 1, d, 0, 0, 0, 0);
  const ts = dt.getTime();
  return Number.isFinite(ts) ? ts : null;
}

function safeNumber(value: string) {
  // allow "", "  ", etc. to become NaN so validation can catch it
  const n = Number(String(value).trim());
  return Number.isFinite(n) ? n : NaN;
}

export function GoalModal({
  isOpen,
  onClose,
  onSave,
  initialGoal,
  currencySymbol,
}: GoalModalProps) {
  const [form, setForm] = useState<FormState>({
    name: '',
    targetAmount: '',
    currentSaved: '0',
    category: 'general',
    targetDate: '',
  });

  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const isEdit = Boolean(initialGoal?.id);

  useEffect(() => {
    if (!isOpen) return;

    if (initialGoal) {
      setForm({
        name: initialGoal.name || '',
        targetAmount:
          initialGoal.targetAmount === undefined || initialGoal.targetAmount === null
            ? ''
            : String(initialGoal.targetAmount),
        currentSaved:
          initialGoal.currentSaved === undefined || initialGoal.currentSaved === null
            ? '0'
            : String(initialGoal.currentSaved),
        category: (initialGoal.category || 'general').toLowerCase(),
        targetDate: toYYYYMMDD(initialGoal.targetDate),
      });
    } else {
      setForm({
        name: '',
        targetAmount: '',
        currentSaved: '0',
        category: 'general',
        targetDate: '',
      });
    }

    setError(null);
    setSubmitting(false);
  }, [initialGoal, isOpen]);

  useEffect(() => {
    if (!isOpen) return;

    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };

    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [isOpen, onClose]);

  const parsed = useMemo(() => {
    const target = safeNumber(form.targetAmount);
    const saved = safeNumber(form.currentSaved);

    return { target, saved };
  }, [form.targetAmount, form.currentSaved]);

  if (!isOpen) return null;

  const setField =
    (key: keyof FormState) =>
      (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => {
        setForm((prev) => ({ ...prev, [key]: e.target.value }));
      };

  const validate = () => {
    const name = form.name.trim();
    if (!name) return 'Goal name is required.';

    if (!Number.isFinite(parsed.target) || parsed.target <= 0) {
      return 'Target amount must be a valid number greater than 0.';
    }

    if (!Number.isFinite(parsed.saved) || parsed.saved < 0) {
      return 'Saved so far must be a valid number (0 or more).';
    }

    if (parsed.saved > parsed.target) {
      return 'Saved so far cannot be greater than the target amount.';
    }

    const ts = toTimestampFromYYYYMMDD(form.targetDate);
    if (!ts) return 'Target date is required.';

    return null;
  };


  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);

    const err = validate();
    if (err) {
      setError(err);
      return;
    }

    const targetDateTs = toTimestampFromYYYYMMDD(form.targetDate)!;

    setSubmitting(true);
    try {
      await onSave({
        name: form.name.trim(),
        targetAmount: Number(form.targetAmount),
        currentSaved: Number(form.currentSaved || 0),
        category: form.category as 'general' | 'trip' | 'emergency' | 'purchase',
        targetDate: targetDateTs,
        notes: '' // Optional
      });

      // close modal after successful save
      onClose();
    } catch {
      setError('Save failed. Please try again.');
    } finally {
      setSubmitting(false);
    }
  };

  const onBackdropClick = (e: React.MouseEvent<HTMLDivElement>) => {
    if (e.target === e.currentTarget) onClose();
  };

  return (
    <div
      className="goal-modal-overlay"
      onMouseDown={onBackdropClick}
      role="dialog"
      aria-modal="true"
      aria-label={isEdit ? 'Edit goal' : 'Create goal'}
    >
      <div className="goal-modal">
        <div className="goal-modal-header">
          <div>
            <h2>{isEdit ? 'Edit Financial Goal' : 'New Financial Goal'}</h2>
            <p>Set a target and track progress with clarity.</p>
          </div>

          <button className="goal-modal-close" onClick={onClose} aria-label="Close" type="button">
            <X size={18} />
          </button>
        </div>

        <div className="goal-modal-body">
          <form className="goal-form" onSubmit={handleSubmit}>
            {/* Goal name */}
            <div className="goal-field full">
              <label className="goal-label">
                <Target size={16} />
                Goal Name
              </label>
              <input
                className="goal-input"
                value={form.name}
                onChange={setField('name')}
                placeholder="e.g., Dream Vacation"
                maxLength={80}
                autoFocus
                required
              />
            </div>

            {/* Target amount */}
            <div className="goal-field">
              <label className="goal-label">
                <Target size={16} />
                Target Amount
              </label>

              <div className="goal-money-input">
                <span className="goal-currency">{currencySymbol}</span>
                <input
                  className="goal-input"
                  inputMode="decimal"
                  value={form.targetAmount}
                  onChange={setField('targetAmount')}
                  placeholder="0"
                  required
                />
              </div>

              <div className="goal-help">Total amount you want to reach</div>
            </div>

            {/* Saved so far */}
            <div className="goal-field">
              <label className="goal-label">
                <PiggyBank size={16} />
                Saved So Far
              </label>

              <div className="goal-money-input">
                <span className="goal-currency">{currencySymbol}</span>
                <input
                  className="goal-input"
                  inputMode="decimal"
                  value={form.currentSaved}
                  onChange={setField('currentSaved')}
                  placeholder="0"
                />
              </div>

              <div className="goal-help">How much you already saved</div>
            </div>

            {/* Category */}
            <div className="goal-field">
              <label className="goal-label">
                <Tag size={16} />
                Category
              </label>
              <select
                className="goal-select"
                value={form.category}
                onChange={setField('category')}
              >
                <option value="general">General</option>
                <option value="trip">Trip</option>
                <option value="emergency">Emergency</option>
                <option value="purchase">Purchase</option>
              </select>
            </div>

            {/* Target date */}
            <div className="goal-field">
              <label className="goal-label">
                <Calendar size={16} />
                Target Date
              </label>
              <input
                className="goal-input"
                type="date"
                value={form.targetDate}
                onChange={setField('targetDate')}
                required
              />
            </div>

            {/* Error */}
            {error && (
              <div className="goal-field full">
                <div className="goal-error">{error}</div>
              </div>
            )}

            {/* Footer */}
            <div className="goal-modal-footer full">
              <Button
                type="button"
                className="goal-btn-cancel"
                onClick={onClose}
                disabled={submitting}
              >
                Cancel
              </Button>

              <Button
                type="submit"
                className="goal-btn-save"
                disabled={submitting}
              >
                {submitting ? 'Saving…' : isEdit ? 'Save Changes' : 'Save Goal'}
              </Button>
            </div>
          </form>
        </div>
      </div>
    </div>
  );
}

export default GoalModal;
