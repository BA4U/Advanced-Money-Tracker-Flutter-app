import { useEffect, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useNavigate } from 'react-router-dom';
import { Plus, Target, PiggyBank, Flag, Sparkles, ExternalLink, Tag, Bot, ArrowRight } from 'lucide-react';
import ReactMarkdown from 'react-markdown';
import { getSmartAdvice } from '../services/gemini';
import { NoData } from '../components/NoData';

import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { Card } from '../components/Card';
import { GoalCard } from '../components/GoalCard';
import { GoalModal } from '../components/GoalModal';

import { addGoal, updateGoal, deleteGoal, subscribeToGoals } from '../services/goals';
import { getUserProfile, getCurrencySymbol } from '../services/firestore';

import type { Goal, UserProfile } from '../types';
import './Goals.css';

type ModalMode = 'create' | 'edit';

function SmartAdviceSection({ goals, userProfile }: { goals: Goal[], userProfile: UserProfile | null }) {
  const [advice, setAdvice] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const { user } = useAuth();
  const navigate = useNavigate();

  useEffect(() => {
    if (!user || goals.length === 0) return;

    const isPremium = userProfile?.tier === 'premium' || userProfile?.tier === 'pro';
    if (isPremium && userProfile?.smartAdvisor) {
      setLoading(true);
      const context = goals.map(g => `${g.name}: ${g.currentSaved}/${g.targetAmount}`).join(', ');
      getSmartAdvice(user.uid, context).then(res => {
        setAdvice(res);
        setLoading(false);
      });
    }
  }, [user, userProfile, goals]);

  if (loading) return <div className="smart-advice-loading">Analyzing goals...</div>;
  if (!advice) return null;

  const hasDeal = advice.toLowerCase().includes('macbook') || advice.toLowerCase().includes('laptop');

  const totalTarget = goals.reduce((sum, g) => sum + (Number(g.targetAmount) || 0), 0);
  const totalSaved = goals.reduce((sum, g) => sum + (Number(g.currentSaved) || 0), 0);
  const goalContext = goals.length > 0
    ? `I have ${goals.length} goal(s) with total target ${totalTarget}, currently saved ${totalSaved}.`
    : 'I want to start setting financial goals.';
  const goalQuestion = goals.length > 0
    ? 'Analyze my goals and tell me how to reach them faster.'
    : 'Help me set my first financial goal.';

  const handleAskCoach = () => {
    navigate(`/ai-coach?context=${encodeURIComponent(goalContext)}&question=${encodeURIComponent(goalQuestion)}`);
  };

  return (
    <Card className="smart-advice-card">
      <div className="smart-advice-header">
        <Sparkles className="sparkle-icon" size={18} />
        <span>STRATEGIC ADVISOR</span>
      </div>
      <div className="markdown-content advice-body">
        <ReactMarkdown>{advice}</ReactMarkdown>
      </div>
      {hasDeal && (
        <a href="https://amazon.com" target="_blank" rel="noopener noreferrer" className="smart-deal-link">
          <Tag size={14} />
          <span>MacBook Air M3: Current Offer - 15% OFF</span>
          <ExternalLink size={12} />
        </a>
      )}
      <button className="loan-coach-nav-btn" onClick={handleAskCoach} style={{ marginTop: 12, width: '100%' }}>
        <Bot size={16} />
        <span>Ask AI Coach for detailed analysis</span>
        <ArrowRight size={16} />
      </button>
    </Card>
  );
}

export function Goals() {
  const { t } = useTranslation();
  const { user } = useAuth();
  const { activeWorkspace, isEditor } = useWorkspace();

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

  // No longer needed with subscriptions, but keeping a simple refresh for manual fallback if needed
  // (though it's safer to just rely on the subscription)
  useEffect(() => {
    if (!user) return;

    let mounted = true;

    const workspaceId = activeWorkspace?.id || user.uid;

    // 1. Subscribe to goals immediately for real-time updates
    const unsubscribeGoals = subscribeToGoals(
      workspaceId,
      (goalsData) => {
        if (mounted) {
          setGoals(goalsData);
          setLoading(false); // Success! Hide loading state
        }
      },
      (error) => {
        console.error('Subscription error:', error);
        if (mounted) {
          setErrorMsg('Failed to sync goals. Please check your connection.');
          setLoading(false);
        }
      }
    );

    // 2. Fetch profile in parallel
    (async () => {
      try {
        const profile = await getUserProfile(user.uid);
        if (mounted) {
          setUserProfile(profile);
        }
      } catch (err) {
        console.error('Profile fetch error:', err);
        // Profile is not critical for showing the goals themselves, 
        // so we don't necessarily need to block or error the whole page.
      }
    })();

    return () => {
      mounted = false;
      unsubscribeGoals();
    };
  }, [user, activeWorkspace?.id]);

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
        const workspaceId = activeWorkspace?.id || user.uid;
        await addGoal(workspaceId, goalData);
      }

      // refreshGoals() is not needed anymore as subscription handles it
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
      // refreshGoals() is not needed anymore
    } catch (err) {
      console.error('Delete goal error:', err);
      setErrorMsg('Could not delete goal. Please try again.');
    }
  };

  return (
    <div className="goals-page animate-fade-in">
      <div className="goals-header">
        <div className="goals-title">
          <p>{t('goals.subtitle', { defaultValue: 'Set and track financial goals' })}</p>
        </div>

        <div className="goals-actions">
          {isEditor && (
            <button className="goals-primary-btn" onClick={openCreate}>
              <Plus size={18} />
              {t('goals.newGoal', { defaultValue: 'New Goal' })}
            </button>
          )}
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
        <NoData
          icon={Target}
          title={t('goals.emptyTitle', { defaultValue: 'No Goals Found' })}
          description={t('goals.emptyDesc', { defaultValue: 'Create a target for a trip, emergency fund, or a big purchase. We’ll help you track progress cleanly.' })}
          actionLabel={t('goals.createFirst', { defaultValue: 'Create New Goal' })}
          onAction={openCreate}
        />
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

          <SmartAdviceSection goals={goals} userProfile={userProfile} />

          <div className="goals-toolbar">
            <label className="goals-toolbar-label">Sort by</label>
            <select
              className="goals-sort"
              value={sortMode}
              onChange={(e) => setSortMode(e.target.value as 'date' | 'target' | 'saved')}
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
