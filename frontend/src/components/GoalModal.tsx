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
      const defaultDate = new Date();
      defaultDate.setDate(defaultDate.getDate() + 30);
      const yyyy = defaultDate.getFullYear();
      const mm = String(defaultDate.getMonth() + 1).padStart(2, '0');
      const dd = String(defaultDate.getDate()).padStart(2, '0');
      setForm({
        name: '',
        targetAmount: '',
        currentSaved: '0',
        category: 'general',
        targetDate: `${yyyy}-${mm}-${dd}`,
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
        <div className="goal-modal-header centered">
          <div className="title-section">
            <h1 className="main-title">{isEdit ? 'Edit financial goal' : 'New financial goal'}</h1>
          </div>

          <button className="goal-modal-close-icon" onClick={onClose} aria-label="Close" type="button">
            <X size={20} />
          </button>
        </div>

        <div className="goal-modal-body">
          <form className="goal-form-vertical" onSubmit={handleSubmit}>
            {/* Goal name */}
            <div className="goal-field-v">
              <label className="goal-label-centered" htmlFor="goal-name">
                <Target size={18} /> Goal name
              </label>
              <input
                id="goal-name"
                className="goal-input-dark"
                value={form.name}
                onChange={setField('name')}
                placeholder="e.g., Dream Vacation"
                maxLength={80}
                autoFocus
                required
              />
            </div>

            {/* Target amount */}
            <div className="goal-field-v">
              <label className="goal-label-centered" htmlFor="target-amount">
                <Target size={18} /> Target amount
              </label>
              <div className="goal-input-wrapper-dark full-w">
                <span className="goal-currency-prefix">{currencySymbol}</span>
                <input
                  id="target-amount"
                  className="goal-input-inner"
                  inputMode="decimal"
                  placeholder="1000"
                  value={form.targetAmount}
                  onChange={setField('targetAmount')}
                  required
                />
              </div>
            </div>

            {/* Saved so far */}
            <div className="goal-field-v">
              <label className="goal-label-centered" htmlFor="saved-amount">
                <PiggyBank size={18} /> saved amount
              </label>
              <div className="goal-input-wrapper-dark full-w">
                <span className="goal-currency-prefix">{currencySymbol}</span>
                <input
                  id="saved-amount"
                  className="goal-input-inner"
                  inputMode="decimal"
                  placeholder="0.00"
                  value={form.currentSaved}
                  onChange={setField('currentSaved')}
                />
              </div>
            </div>

            {/* Category */}
            <div className="goal-field-v">
              <label className="goal-label-centered" htmlFor="goal-category">
                <Tag size={18} /> Category
              </label>
              <select
                id="goal-category"
                className="goal-select-dark"
                value={form.category}
                onChange={setField('category')}
              >
                <option value="general">General</option>
                <option value="trip">Trip</option>
                <option value="emergency">Emergency</option>
                <option value="purchase">Purchase</option>
              </select>
            </div>

            {/* Target Date */}
            <div className="goal-field-v">
              <label className="goal-label-centered" htmlFor="target-date">
                <Calendar size={18} /> Target date
              </label>
              <input
                id="target-date"
                className="goal-input-dark"
                type="date"
                value={form.targetDate}
                onChange={setField('targetDate')}
                required
              />
            </div>

            {/* Error */}
            {error && (
              <div className="goal-field-v">
                <div className="goal-error-centered">{error}</div>
              </div>
            )}

            {/* Footer Buttons */}
            <div className="goal-modal-footer-centered">
              <Button
                type="button"
                className="goal-btn-yellow"
                onClick={onClose}
                disabled={submitting}
              >
                Cancel
              </Button>

              <Button
                type="submit"
                className="goal-btn-yellow"
                disabled={submitting}
              >
                {submitting ? 'Saving…' : isEdit ? 'Update Goal' : 'Save Goal'}
              </Button>
            </div>
          </form>
        </div>
      </div>
    </div>
  );
}

export default GoalModal;
