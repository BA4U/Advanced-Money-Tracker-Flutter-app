import { useState, useEffect, useMemo } from 'react';
import { useAuth } from '../hooks/useAuth';
import ReactMarkdown from 'react-markdown';
import { Sparkles, ArrowRight, TrendingUp } from 'lucide-react';
import { getSmartAdvice } from '../services/gemini';

type Props = {
  loans: any[];
  transactions: any[];
  goals: any[];
  currencySymbol: string;
  userProfile: any;
  onNavigateToCoach?: (question: string) => void;
};

export function LoanSmartAdvice({ loans, transactions, goals, currencySymbol, userProfile, onNavigateToCoach }: Props) {
  const [advice, setAdvice] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const { user } = useAuth();

  const loanContext = useMemo(() => loans.map(l =>
    `${l.name || 'Unnamed Loan'}: Principal: ${currencySymbol}${l.principal || 0}, EMI: ${currencySymbol}${l.currentEMI || 0}, Interest: ${(l.interestRate || 0).toFixed(1)}%, Remaining: ${currencySymbol}${l.remainingBalance || 0}, Category: ${l.category || 'Other'}${l.tenureMonths ? `, Tenure: ${l.tenureMonths} months` : ''}${l.status ? `, Status: ${l.status}` : ''}`
  ).join('\n'), [loans, currencySymbol]);

  useEffect(() => {
    if (!user || loans.length === 0) return;

    const isPremium = userProfile?.tier === 'premium' || userProfile?.tier === 'pro';
    if (isPremium && userProfile?.smartAdvisor) {
      setLoading(true);
      setError(null);

      // Format goal context
      const goalContext = goals.map(g =>
        `${g.name}: Target: ${currencySymbol}${g.targetAmount || 0}, Saved: ${currencySymbol}${g.currentSaved || 0}, Progress: ${((g.currentSaved || 0) / (g.targetAmount || 1) * 100).toFixed(1)}%`
      ).join('\n');

      // Format transaction summary
      const income = transactions.filter(t => t.type === 'income').reduce((sum, t) => sum + t.amount, 0);
      const expense = transactions.filter(t => t.type === 'expense').reduce((sum, t) => sum + t.amount, 0);

      const context = `LOANS:\n${loanContext}\n\nGOALS:\n${goalContext}\n\nFINANCIAL SUMMARY:\nIncome: ${currencySymbol}${income.toLocaleString()}, Expenses: ${currencySymbol}${expense.toLocaleString()}, Net Savings: ${currencySymbol}${(income - expense).toLocaleString()}`;

      getSmartAdvice(user.uid, context).then((res: string) => {
        setAdvice(res);
        setLoading(false);
      }).catch((err: unknown) => {
        console.error('Failed to load loan insights:', err);
        setError('Unable to load financial insights. Try again later.');
        setLoading(false);
      });
    }
  }, [user, userProfile, loans, transactions, goals, currencySymbol]);

  if (loading) {
    return (
      <div className="loan-smart-advice-container">
        <div className="loan-smart-advice-loading">
          <div className="loading-spinner"></div>
          <p>Analyzing your loans and financial goals...</p>
        </div>
      </div>
    );
  }

  if (error) {
    return (
      <div className="loan-smart-advice-container">
        <div className="loan-smart-advice-error">
          <p>{error}</p>
        </div>
      </div>
    );
  }

  if (!advice) return null;

  // Extract key insights for the tip
  const insightLines = advice.split('\n').filter(line => line.trim() && !line.includes('---') && !line.includes('Smart tip delivered'));
  const primaryInsight = insightLines[0] || 'Focus on high-interest loan optimization for maximum savings.';
  const secondaryInsight = insightLines[1] || 'Consider refinancing strategies to reduce your monthly EMI burden.';

  const handleNavigateToCoach = () => {
    if (onNavigateToCoach) {
      // Prepare a loan-specific question for AI coach
      const question = `Analyze my current loan situation: ${loanContext}. What strategies should I use to optimize my loan payments and reduce interest costs?`;
      onNavigateToCoach(question);
    }
  };

  return (
    <div className="loan-smart-advice-container">
      <div className="loan-smart-advice-header">
        <div className="loan-smart-advice-icon">
          <TrendingUp size={18} />
        </div>
        <div className="loan-smart-advice-title">
          <h4>Loan Financial Insights</h4>
          <span className="premium-badge">Premium Feature</span>
        </div>
      </div>

      <div className="loan-smart-advice-content">
        <div className="loan-insight-primary">
          <span className="insight-marker">💡</span>
          <p>{primaryInsight}</p>
        </div>

        <div className="loan-insight-secondary">
          <span className="insight-marker">📊</span>
          <p>{secondaryInsight}</p>
        </div>

        <div className="loan-insight-full">
          <details>
            <summary>View full analysis for detailed recommendations</summary>
            <div className="loan-insight-markdown">
              <ReactMarkdown>{advice}</ReactMarkdown>
            </div>
          </details>
        </div>
      </div>

      <div className="loan-smart-advice-footer">
        <button
          className="loan-coach-nav-btn"
          onClick={handleNavigateToCoach}
          title="Discuss with AI Coach"
        >
          <Sparkles size={16} />
          <span>Ask AI Coach</span>
          <ArrowRight size={16} />
        </button>
      </div>
    </div>
  );
}
