import { useEffect, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Plus, Target, PiggyBank, Flag, Sparkles } from 'lucide-react';

import { useAuth } from '../contexts/AuthContext';
import { Card } from '../components/Card';
import { GoalCard } from '../components/GoalCard';
import { GoalModal } from '../components/GoalModal';

import { getGoals, addGoal, updateGoal, deleteGoal } from '../services/goals';
import { getUserProfile, getCurrencySymbol } from '../services/firestore';

import type { Goal, UserProfile } from '../types';
import './Goals.css';

type ModalMode = 'create' | 'edit';

export function Goals() {
  const { t } = useTranslation();
  const { user } = useAuth();

  const [goals, setGoals] = useState<Goal[]>([]);
  const [userProfile, setUserProfile] = useState<UserProfile | null>(null);

  const [loading, setLoading] = useState(true);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const [isModalOpen, setIsModalOpen] = useState(false);
  const [modalMode, setModalMode] = useState<ModalMode>('create');
  const [editingGoal, setEditingGoal] = useState<Goal | undefined>(undefined);

  // Sorting mode for goals list
  const [sortMode, setSortMode] = useState<'date' | 'target' | 'saved'>('date');

  const sortedGoals = useMemo(() => {
    const list = [...goals];

    list.sort((a, b) => {
      if (sortMode === 'date') {
        const ad = a.targetDate ?? Infinity;
        const bd = b.targetDate ?? Infinity;
        return ad - bd; // earliest date first
      }

      if (sortMode === 'target') {
        return (b.targetAmount ?? 0) - (a.targetAmount ?? 0);
      }

      return (b.currentSaved ?? 0) - (a.currentSaved ?? 0);
    });

    return list;
  }, [goals, sortMode]);

  const currencySymbol = useMemo(() => {
    return getCurrencySymbol(userProfile?.currency || 'INR');
  }, [userProfile?.currency]);

  const totals = useMemo(() => {
    const totalTarget = goals.reduce((sum, g) => sum + (Number(g.targetAmount) || 0), 0);
    const totalSaved = goals.reduce((sum, g) => sum + (Number(g.currentSaved) || 0), 0);
    const remaining = Math.max(totalTarget - totalSaved, 0);

    const pct = totalTarget > 0 ? Math.min((totalSaved / totalTarget) * 100, 100) : 0;

    const activeGoals = goals.filter(g => (Number(g.currentSaved) || 0) < (Number(g.targetAmount) || 0));
    const completedGoals = goals.length - activeGoals.length;

    return { totalTarget, totalSaved, remaining, pct, activeGoals: activeGoals.length, completedGoals };
  }, [goals]);

  const refreshGoals = async () => {
    if (!user) return;
    const data = await getGoals(user.uid);
    setGoals(data);
  };

  useEffect(() => {
    if (!user) return;

    let mounted = true;

    (async () => {
      setLoading(true);
      setErrorMsg(null);

      try {
        const [profile, goalsData] = await Promise.all([
          getUserProfile(user.uid),
          getGoals(user.uid),
        ]);

        if (!mounted) return;
        setUserProfile(profile);
        setGoals(goalsData);
      } catch (err) {
        console.error('Goals init error:', err);
        if (!mounted) return;
        setErrorMsg('Failed to load goals. Please try again.');
      } finally {
        if (!mounted) return;
        setLoading(false);
      }
    })();

    return () => {
      mounted = false;
    };
  }, [user]);

  const openCreate = () => {
    setModalMode('create');
    setEditingGoal(undefined);
    setIsModalOpen(true);
  };

  const openEdit = (goal: Goal) => {
    setModalMode('edit');
    setEditingGoal(goal);
    setIsModalOpen(true);
  };

  const handleCloseModal = () => {
    setIsModalOpen(false);
    setEditingGoal(undefined);
    setModalMode('create');
  };

  const handleSaveGoal = async (goalData: Omit<Goal, 'id' | 'userId' | 'createdAt'>) => {
    if (!user) return;

    setErrorMsg(null);

    try {
      if (modalMode === 'edit' && editingGoal?.id) {
        await updateGoal(editingGoal.id, goalData);
      } else {
        await addGoal(user.uid, goalData);
      }

      await refreshGoals();
      handleCloseModal();
    } catch (err) {
      console.error('Save goal error:', err);
      setErrorMsg('Could not save goal. Please try again.');
      // keep modal open so user doesn’t lose input
      throw err;
    }
  };

  const handleDeleteGoal = async (goalId: string) => {
    if (!user) return;

    const ok = window.confirm('Delete this goal permanently?');
    if (!ok) return;

    setErrorMsg(null);

    try {
      await deleteGoal(goalId);
      await refreshGoals();
    } catch (err) {
      console.error('Delete goal error:', err);
      setErrorMsg('Could not delete goal. Please try again.');
    }
  };

  return (
    <div className="goals-page animate-fade-in">
      <div className="goals-header">
        <div className="goals-title">
          <h1>{t('nav.goals')}</h1>
          <p>{t('goals.subtitle', { defaultValue: 'Plan targets. Track progress. Stay on pace.' })}</p>
        </div>

        <div className="goals-actions">
          <button className="goals-primary-btn" onClick={openCreate}>
            <Plus size={18} />
            {t('goals.newGoal', { defaultValue: 'New Goal' })}
          </button>
        </div>
      </div>

      {errorMsg ? (
        <Card className="goals-error-card">
          <div className="goals-error">
            <span className="goals-error-dot" />
            <p>{errorMsg}</p>
          </div>
        </Card>
      ) : null}

      {loading ? (
        <div className="goals-skeleton-grid">
          <div className="goals-skeleton-card" />
          <div className="goals-skeleton-card" />
          <div className="goals-skeleton-card" />
        </div>
      ) : goals.length === 0 ? (
        <Card className="goals-empty">
          <div className="goals-empty-icon">
            <Sparkles size={28} />
          </div>
          <h3>{t('goals.emptyTitle', { defaultValue: 'Start your first goal' })}</h3>
          <p>
            {t('goals.emptyDesc', { defaultValue: 'Create a target for a trip, emergency fund, or a big purchase. We’ll help you track progress cleanly.' })}
          </p>
          <button className="goals-secondary-btn" onClick={openCreate}>
            {t('goals.createFirst', { defaultValue: 'Create First Goal' })}
          </button>
        </Card>
      ) : (
        <>
          <div className="goals-summary-grid">
            <Card className="goals-summary-card">
              <div className="goals-summary-head">
                <div className="goals-summary-icon income">
                  <Flag size={18} />
                </div>
                <span>{t('goals.totalTarget', { defaultValue: 'Total Target' })}</span>
              </div>
              <div className="goals-summary-value">
                {currencySymbol}
                {totals.totalTarget.toLocaleString()}
              </div>
              <div className="goals-summary-sub">
                {goals.length} goal{goals.length === 1 ? '' : 's'}
              </div>
            </Card>

            <Card className="goals-summary-card">
              <div className="goals-summary-head">
                <div className="goals-summary-icon savings">
                  <PiggyBank size={18} />
                </div>
                <span>{t('goals.totalSaved', { defaultValue: 'Total Saved' })}</span>
              </div>
              <div className="goals-summary-value">
                {currencySymbol}
                {totals.totalSaved.toLocaleString()}
              </div>
              <div className="goals-progress">
                <div className="goals-progress-bar">
                  <div className="goals-progress-fill" style={{ width: `${totals.pct}%` }} />
                </div>
                <div className="goals-progress-meta">{Math.round(totals.pct)}%</div>
              </div>
            </Card>

            <Card className="goals-summary-card">
              <div className="goals-summary-head">
                <div className="goals-summary-icon target">
                  <Target size={18} />
                </div>
                <span>{t('goals.remaining', { defaultValue: 'Remaining' })}</span>
              </div>
              <div className="goals-summary-value">
                {currencySymbol}
                {totals.remaining.toLocaleString()}
              </div>
              <div className="goals-summary-sub">
                {totals.activeGoals} active, {totals.completedGoals} completed
              </div>
            </Card>
          </div>

          <div className="goals-toolbar">
            <label className="goals-toolbar-label">Sort by</label>
            <select
              className="goals-sort"
              value={sortMode}
              onChange={(e) => setSortMode(e.target.value as any)}
            >
              <option value="date">Target date (soonest)</option>
              <option value="target">Target amount (high → low)</option>
              <option value="saved">Saved amount (high → low)</option>
            </select>
          </div>

          <div className="goals-list">
            {sortedGoals.map((goal) => (
              <GoalCard
                key={goal.id}
                goal={goal}
                currencySymbol={currencySymbol}
                onEdit={openEdit}
                onDelete={handleDeleteGoal}
              />
            ))}
          </div>
        </>
      )}


      <GoalModal
        isOpen={isModalOpen}
        onClose={handleCloseModal}
        onSave={handleSaveGoal}
        initialGoal={editingGoal}
        currencySymbol={currencySymbol}
      />
    </div>
  );
}
