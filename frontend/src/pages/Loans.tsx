import { useState, useEffect, useMemo } from 'react';
import type { LucideIcon } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { useNavigate } from 'react-router-dom';
import {
    Plus,
    CreditCard,
    Home,
    Car,
    GraduationCap,
    Briefcase,
    DollarSign,
    Trash2,
    Sparkles,
    X,
    Info,
    Calendar,
    Landmark,
    MoreVertical
} from 'lucide-react';
import { LoanSmartAdvice } from '../components/LoanSmartAdvice';
import { Card } from '../components/Card';
import { NoData } from '../components/NoData';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { subscribeToLoans, deleteLoan, getCurrencySymbol, subscribeToTransactions, addLoan, updateLoan, subscribeToUserProfile } from '../services/firestore';
import { subscribeToGoals } from '../services/goals';
import { subscribeToRecurringTransactions } from '../services/automation';
import { getFinancialAdvice } from '../services/gemini';
import { LoanModal } from '../components/LoanModal';
import { ConfirmModal } from '../components/ConfirmModal';
import { useToast } from '../contexts/ToastContext';
import { getPlanEntitlements } from '../utils/subscription';
import ReactMarkdown from 'react-markdown';
import type { Loan, UserProfile, Transaction, Goal, RecurringTransaction } from '../types';
import './Loans.css';

const CATEGORY_ICONS: Record<string, LucideIcon> = {
    'Housing': Home,
    'Vehicle': Car,
    'Education': GraduationCap,
    'Personal': DollarSign,
    'Business': Briefcase,
    'Other': CreditCard
};

const LOAN_TAG_COLORS: Record<string, string> = {
    'Housing': '#3688FB',
    'Vehicle': '#10B981',
    'Education': '#8B5CF6',
    'Personal': '#F59E0B',
    'Business': '#EC4899',
    'Other': '#6B7280'
};

export function Loans() {
    const { t } = useTranslation();
    const { user } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const { showToast } = useToast();
    const navigate = useNavigate();
    const [loans, setLoans] = useState<Loan[]>([]);
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
    const [loading, setLoading] = useState(true);
    const [aiLoading, setAiLoading] = useState(false);
    const [aiResponse, setAiResponse] = useState<string | null>(null);
    const [showAiModal, setShowAiModal] = useState(false);
    const [isLoanModalOpen, setIsLoanModalOpen] = useState(false);
    const [editingLoan, setEditingLoan] = useState<Loan | undefined>(undefined);
    const [loanToDelete, setLoanToDelete] = useState<string | null>(null);

    // Context for AI
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [goals, setGoals] = useState<Goal[]>([]);
    const [recurring, setRecurring] = useState<RecurringTransaction[]>([]);
    const [showLoanSmartAdvice, setShowLoanSmartAdvice] = useState(false);

    useEffect(() => {
        if (!user) return;

        const workspaceId = activeWorkspace?.id || user.uid;

        const loaded = { loans: false, txns: false, recurring: false, goals: false };
        const allLoaded = () => {
            if (loaded.loans && loaded.txns && loaded.recurring && loaded.goals) {
                setLoading(false);
            }
        };

        const unsubLoans = subscribeToLoans(workspaceId, (data) => {
            setLoans(data);
            loaded.loans = true;
            allLoaded();
        });

        const unsubTxns = subscribeToTransactions(workspaceId, (data) => {
            setTransactions(data);
            loaded.txns = true;
            allLoaded();
        });
        const unsubRecurring = subscribeToRecurringTransactions(workspaceId, (data) => {
            setRecurring(data);
            loaded.recurring = true;
            allLoaded();
        });
        const unsubProfile = subscribeToUserProfile(user.uid, setUserProfile);
        const unsubGoals = subscribeToGoals(workspaceId, (data) => {
            setGoals(data);
            loaded.goals = true;
            allLoaded();
        });

        return () => {
            unsubLoans();
            unsubTxns();
            unsubRecurring();
            unsubProfile();
            unsubGoals();
        };
    }, [user, activeWorkspace?.id]);

    const currencySymbol = useMemo(() => {
        return getCurrencySymbol(userProfile?.currency || 'INR');
    }, [userProfile?.currency]);

    const totals = useMemo(() => {
        const totalDebt = loans.reduce((sum, l) => sum + l.remainingAmount, 0);
        const totalEMI = loans.reduce((sum, l) => sum + l.emiAmount, 0);
        return { totalDebt, totalEMI };
    }, [loans]);

    const handleDelete = async () => {
        if (!loanToDelete) return;
        try {
            await deleteLoan(loanToDelete);
            setLoanToDelete(null);
        } catch (error) {
            console.error('Failed to delete loan:', error);
        }
    };

    const handleSaveLoan = async (loanData: Omit<Loan, 'id' | 'userId' | 'createdAt'>) => {
        if (!user) return;
        try {
            if (editingLoan?.id) {
                await updateLoan(editingLoan.id, loanData);
            } else {
                // addLoan expects Omit<Loan, 'id' | 'userId'>, which includes createdAt
                // But the service adds createdAt automatically if not provided, 
                // However the type system wants it. Let's adjust the call or the type.
                const workspaceId = activeWorkspace?.id || user.uid;
                await addLoan(workspaceId, { ...loanData, createdAt: Date.now() });
            }
            setIsLoanModalOpen(false);
            setEditingLoan(undefined);
        } catch (error) {
            console.error('Failed to save loan:', error);
            throw error;
        }
    };

    const handleEdit = (loan: Loan) => {
        setEditingLoan(loan);
        setIsLoanModalOpen(true);
    };

    const handleAiAnalyze = async () => {
        if (!user) return;

        const entitlements = getPlanEntitlements(userProfile);
        if (!entitlements.canUseAiCoach) {
            showToast('AI Loan Analysis requires Savvy or Pro Max plan. Upgrade to unlock.', 'warning');
            return;
        }

        setAiLoading(true);
        setAiResponse(null);
        setShowAiModal(true);

        try {
            const balance = {
                income: transactions.filter(t => t.type === 'income').reduce((sum, t) => sum + t.amount, 0),
                expense: transactions.filter(t => t.type === 'expense').reduce((sum, t) => sum + t.amount, 0),
                total: 0
            };
            balance.total = balance.income - balance.expense;

            const advice = await getFinancialAdvice(
                "Analyze my current loans and EMIs. Tell me how much I should pay each month and how it affects my financial goals. Provide clear steps to clear my debt.",
                transactions,
                balance,
                goals,
                recurring,
                currencySymbol,
                userProfile?.language || 'en',
                loans
            );
            setAiResponse(advice);
        } catch (error) {
            console.error('AI Analysis failed:', error);
            setAiResponse("Sorry, I couldn't analyze your financials right now. Please try again later.");
        } finally {
            setAiLoading(false);
        }
    };

    return (
        <div className="loans-page animate-fade-in">
            <div className="loans-header">
                <div className="loans-title">
                    <p>{t('loans.subtitle')}</p>
                </div>

                <div className="loans-actions">
                    <button className="loans-ai-btn" onClick={handleAiAnalyze}>
                        <Sparkles size={18} />
                        {t('loans.aiAnalyze')}
                    </button>
                    <button className="loans-primary-btn" onClick={() => { setEditingLoan(undefined); setIsLoanModalOpen(true); }}>
                        <Plus size={18} />
                        {t('loans.addLoan')}
                    </button>
                </div>
            </div>

            <div className="loans-summary-grid">
                <Card className="loans-summary-card">
                    <div className="loans-summary-head">
                        <div className="loans-summary-icon debt">
                            <Landmark size={18} />
                        </div>
                        <span>{t('loans.totalDebt')}</span>
                    </div>
                    <div className="loans-summary-value">
                        {currencySymbol}{totals.totalDebt.toLocaleString()}
                    </div>
                    <div className="loans-summary-sub">
                        Across {loans.length} active loans
                    </div>
                </Card>

                <Card className="loans-summary-card">
                    <div className="loans-summary-head">
                        <div className="loans-summary-icon emi">
                            <Calendar size={18} />
                        </div>
                        <span>{t('loans.monthlyEMI')}</span>
                    </div>
                    <div className="loans-summary-value">
                        {currencySymbol}{totals.totalEMI.toLocaleString()}
                    </div>
                    <div className="loans-summary-sub">
                        Due every month
                    </div>
                </Card>
            </div>

            {loading ? (
                <div className="loans-skeleton-grid">
                    {[1, 2, 3].map(i => <div key={i} className="loan-skeleton-item" />)}
                </div>
            ) : loans.length === 0 ? (
                <NoData
                    icon={Landmark}
                    title={t('loans.title')}
                    description={t('loans.noLoans')}
                />
            ) : (
                <div className="loans-list">
                    {loans.map((loan) => {
                        const Icon = CATEGORY_ICONS[loan.category] || Landmark;
                        return (
                            <Card key={loan.id} className="loan-card">
                                <div className="loan-info">
                                    <div className="loan-icon">
                                        <Icon size={24} />
                                    </div>
                                    <div className="loan-details">
                                        <div className="loan-name-row">
                                            <h3>{loan.name}</h3>
                                            <span 
                                                className="loan-type-tag"
                                                style={{
                                                    background: `${LOAN_TAG_COLORS[loan.category] || LOAN_TAG_COLORS['Other']}22`,
                                                    color: LOAN_TAG_COLORS[loan.category] || LOAN_TAG_COLORS['Other'],
                                                    borderColor: LOAN_TAG_COLORS[loan.category] || LOAN_TAG_COLORS['Other']
                                                }}
                                            >
                                                {loan.category}
                                            </span>
                                        </div>
                                        <p>{loan.bankName}</p>
                                    </div>
                                </div>
                                <div className="loan-stats">
                                    <div className="loan-stat-item">
                                        <label className="label-emi">{t('loans.emiAmount')}</label>
                                        <span>{currencySymbol}{loan.emiAmount.toLocaleString()}</span>
                                    </div>
                                    <div className="loan-stat-item">
                                        <label className="label-remaining">{t('loans.remaining')}</label>
                                        <span>{currencySymbol}{loan.remainingAmount.toLocaleString()}</span>
                                    </div>
                                    <div className="loan-stat-item">
                                        <label className="label-interest">{t('loans.interest')}</label>
                                        <span>{loan.interestRate}%</span>
                                    </div>
                                </div>
                                <div className="late-payment-risk">
                                    {(() => {
                                        const lateFee = loan.emiAmount * 0.02;
                                        const penaltyInterest = loan.remainingAmount * 0.02;
                                        const totalImpact = lateFee + penaltyInterest;
                                        const isPremium = userProfile?.tier === 'premium' || userProfile?.tier === 'pro';
                                        return (
                                            <div
                                                className="late-payment-risk-card"
                                                onClick={() => {
                                                    if (isPremium) {
                                                        const context = `I have a loan of ${currencySymbol}${loan.remainingAmount.toLocaleString()} with EMI of ${currencySymbol}${loan.emiAmount.toLocaleString()}. Missing a payment would cost ${currencySymbol}${totalImpact.toLocaleString()} extra.`;
                                                        const question = 'Analyze my loan and suggest the fastest repayment strategy.';
                                                        navigate(`/ai-coach?context=${encodeURIComponent(context)}&question=${encodeURIComponent(question)}`);
                                                    } else {
                                                        navigate('/subscription');
                                                    }
                                                }}
                                            >
                                                <div className="late-payment-header">
                                                    <div className="late-payment-title">
                                                        <Info size={12} className="danger-icon" />
                                                        <span>{t('loans.latePaymentTitle', { defaultValue: 'If you miss this payment:' })}</span>
                                                    </div>
                                                    <span className="late-payment-impact">{currencySymbol}{totalImpact.toLocaleString(undefined, { minimumFractionDigits: 2 })}</span>
                                                </div>
                                                <div className="late-payment-suggestion">
                                                    {isPremium
                                                        ? t('loans.latePaymentSuggestionPremium', { defaultValue: 'Tap to get AI repayment strategy' })
                                                        : t('loans.latePaymentSuggestionFree', { defaultValue: 'Upgrade to unlock AI analysis' })}
                                                    <MoreVertical size={12} className="late-payment-arrow" />
                                                </div>
                                            </div>
                                        );
                                    })()}
                                </div>
                                <div className="loan-actions-menu">
                                    <button className="loan-action-btn" onClick={() => handleEdit(loan)} title="Edit Loan">
                                        <MoreVertical size={18} />
                                    </button>
                                    <button className="loan-action-btn delete" onClick={() => loan.id && setLoanToDelete(loan.id)} title="Delete Loan">
                                        <Trash2 size={18} />
                                    </button>
                                </div>
                            </Card>
                        );
                    })}
                </div>
            )}

            <LoanSmartAdvice
                loans={loans}
                transactions={transactions}
                goals={goals}
                currencySymbol={currencySymbol}
                userProfile={userProfile}
                onNavigateToCoach={(question) => {
                    const context = loans.length > 0
                        ? `I have ${loans.length} loan(s) with remaining ${loans.reduce((s, l) => s + l.remainingAmount, 0)} and total EMI of ${loans.reduce((s, l) => s + l.emiAmount, 0)}/month.`
                        : 'I want to learn about managing loans effectively.';
                    const finalQuestion = question || (loans.length > 0
                        ? 'Analyze my loans and suggest the fastest repayment strategy.'
                        : 'How should I manage loans wisely?');
                    navigate(`/ai-coach?context=${encodeURIComponent(context)}&question=${encodeURIComponent(finalQuestion)}`);
                }}
            />

            <LoanModal
                isOpen={isLoanModalOpen}
                onClose={() => setIsLoanModalOpen(false)}
                onSave={handleSaveLoan}
                initialLoan={editingLoan}
                currencySymbol={currencySymbol}
            />

            <ConfirmModal
                isOpen={Boolean(loanToDelete)}
                onClose={() => setLoanToDelete(null)}
                onConfirm={handleDelete}
                title="Delete Loan?"
                message="This will permanently remove this loan and its tracking history. This action cannot be undone."
                confirmLabel="Delete Loan"
                variant="danger"
            />

            {showAiModal && (
                <div className="ai-analysis-overlay" onClick={() => !aiLoading && setShowAiModal(false)}>
                    <div className="ai-analysis-modal" onClick={e => e.stopPropagation()}>
                        <div className="ai-analysis-header">
                            <h2><Sparkles size={20} /> AI Financial Analysis</h2>
                            <button className="loan-action-btn" onClick={() => setShowAiModal(false)} title="Close">
                                <X size={20} />
                            </button>
                        </div>
                        <div className="ai-analysis-body">
                            {aiLoading ? (
                                <div className="typing-indicator">
                                    <span>AI is analyzing your financials...</span>
                                    <div className="typing"><span></span><span></span><span></span></div>
                                </div>
                            ) : (
                                <>
                                    <div className="markdown-content">
                                        <ReactMarkdown>{aiResponse || ''}</ReactMarkdown>
                                    </div>
                                    <div className="ai-disclaimer">
                                        <Info size={14} style={{ marginRight: '8px' }} />
                                        {t('loans.aiDisclaimer')}
                                    </div>
                                </>
                            )}
                        </div>
                    </div>
                </div>
            )}
        </div>
    );
}
