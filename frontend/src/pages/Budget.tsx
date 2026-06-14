import { useState, useEffect } from 'react';
import { Plus, Pencil, Trash2, Target, CheckCircle } from 'lucide-react';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { Card } from '../components/Card';
import { Button } from '../components/Button';
import { Input } from '../components/Input';
import {
    subscribeToCategories,
    subscribeToTransactions,
    addCategory,
    updateCategory,
    deleteCategory,
    getUserProfile,
    updateUserProfile,
    getCurrencySymbol
} from '../services/firestore';
import type { Category, Transaction, UserProfile } from '../types';
import clsx from 'clsx';
import './Budget.css';

export function Budget() {
    const { user } = useAuth();
    const { isEditor } = useWorkspace();
    const [categories, setCategories] = useState<Category[]>([]);
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [profile, setProfile] = useState<UserProfile | null>(null);
    const [showModal, setShowModal] = useState(false);
    const [editingCat, setEditingCat] = useState<Category | null>(null);
    const [goalInputs, setGoalInputs] = useState({
        monthlySavingsGoal: 0,
        monthlyEarningGoal: 0
    });
    const [loading, setLoading] = useState(true);

    useEffect(() => {
        if (!user) return;

        getUserProfile(user.uid).then(p => {
            setProfile(p);
            if (p) {
                setGoalInputs({
                    monthlySavingsGoal: p.monthlySavingsGoal || 0,
                    monthlyEarningGoal: p.monthlyEarningGoal || 0
                });
            }
            setLoading(false);
        }).catch(() => {
            setLoading(false);
        });

        const unsubCats = subscribeToCategories(user.uid, setCategories);
        const unsubTxns = subscribeToTransactions(user.uid, setTransactions);

        return () => {
            unsubCats();
            unsubTxns();
        };
    }, [user]);

    const currencySymbol = getCurrencySymbol(profile?.currency || 'INR');

    const handleSaveGoals = async () => {
        if (!user) return;
        try {
            await updateUserProfile(user.uid, goalInputs);
            setProfile(prev => prev ? { ...prev, ...goalInputs } : null);
            // Goals saved
        } catch (error) {
            console.error('Error saving goals:', error);
        }
    };

    const balance = transactions.reduce((acc, t) => {
        if (t.type === 'income') acc.income += t.amount;
        else acc.expense += t.amount;
        acc.total = acc.income - acc.expense;
        return acc;
    }, { income: 0, expense: 0, total: 0 });

    const handleAdd = () => {
        setEditingCat(null);
        setShowModal(true);
    };

    const handleEdit = (cat: Category) => {
        setEditingCat(cat);
        setShowModal(true);
    };

    const handleDelete = async (catId: string) => {
        if (confirm('Delete this category?')) {
            await deleteCategory(catId);
        }
    };

    const getCategorySpending = (categoryName: string) => {
        return transactions
            .filter(t => t.category === categoryName && t.type === 'expense')
            .reduce((sum, t) => sum + t.amount, 0);
    };

    if (loading) {
        return (
            <div className="budget-page">
                <div className="budget-skeleton">
                    <div className="skeleton-header">
                        <div className="skeleton-title"></div>
                        <div className="skeleton-subtitle"></div>
                    </div>
                    <div className="skeleton-goals">
                        <div className="skeleton-goal-card"></div>
                        <div className="skeleton-goal-card"></div>
                    </div>
                    <div className="skeleton-categories">
                        {[1, 2, 3].map(i => (
                            <div key={i} className="skeleton-category-card"></div>
                        ))}
                    </div>
                </div>
            </div>
        );
    }

    return (
        <div className="budget-page">
            <div className="page-header">
                <div>
                    <h1>Budget & Categories</h1>
                    <p className="page-subtitle">Track your spending by category</p>
                </div>
                {isEditor && (
                    <Button variant="primary" onClick={handleAdd}>
                        <Plus size={18} /> Add Category
                    </Button>
                )}
            </div>

            {/* Financial Goals Section */}
            <section className="goals-section animate-fade-in delay-100">
                <Card className="goals-card">
                    <div className="section-header">
                        <div className="title-group">
                            <Target size={20} className="text-primary" />
                            <h2>Financial Goals</h2>
                        </div>
                        <Button
                            variant="primary"
                            size="sm"
                            onClick={handleSaveGoals}
                        >
                            <CheckCircle size={18} /> Update Goals
                        </Button>
                    </div>

                    <div className="goals-grid">
                        <div className="goal-item">
                            <div className="goal-info">
                                <span className="goal-label">Monthly Earning Goal</span>
                                <Input
                                    type="number"
                                    value={goalInputs.monthlyEarningGoal}
                                    onChange={(e) => setGoalInputs({ ...goalInputs, monthlyEarningGoal: parseFloat(e.target.value) || 0 })}
                                    className="goal-input"
                                />
                            </div>
                            <div className="goal-progress-container">
                                <div className="goal-progress-bar">
                                    <div
                                        className="goal-progress-fill income"
                                        style={{ width: `${Math.min(((balance?.income) || 0) / (goalInputs.monthlyEarningGoal || 1) * 100, 100)}%` }}
                                    ></div>
                                </div>
                                <div className="goal-stats">
                                    <span>{currencySymbol}{((balance?.income) || 0).toLocaleString()} earned</span>
                                    <span>{(((balance?.income) || 0) / (goalInputs.monthlyEarningGoal || 1) * 100).toFixed(0)}%</span>
                                </div>
                            </div>
                        </div>

                        <div className="goal-item">
                            <div className="goal-info">
                                <span className="goal-label">Monthly Savings Goal</span>
                                <Input
                                    type="number"
                                    value={goalInputs.monthlySavingsGoal}
                                    onChange={(e) => setGoalInputs({ ...goalInputs, monthlySavingsGoal: parseFloat(e.target.value) || 0 })}
                                    className="goal-input"
                                />
                            </div>
                            <div className="goal-progress-container">
                                <div className="goal-progress-bar">
                                    <div
                                        className="goal-progress-fill savings"
                                        style={{ width: `${Math.min(((balance?.total) || 0) / (goalInputs.monthlySavingsGoal || 1) * 100, 100)}%` }}
                                    ></div>
                                </div>
                                <div className="goal-stats">
                                    <span>{currencySymbol}{Math.max(0, (balance?.total) || 0).toLocaleString()} saved</span>
                                    <span>{((Math.max(0, (balance?.total) || 0) / (goalInputs.monthlySavingsGoal || 1)) * 100).toFixed(0)}%</span>
                                </div>
                            </div>
                        </div>
                    </div>
                </Card>
            </section>

            <div className="categories-grid animate-fade-in delay-200">
                {categories.length === 0 ? (
                    <Card className="empty-state">
                        <p>No categories yet. Create your first budget category!</p>
                    </Card>
                ) : (
                    categories.map(cat => {
                        const spent = getCategorySpending(cat.name);
                        const percentage = cat.budgetLimit > 0 ? (spent / cat.budgetLimit) * 100 : 0;
                        const isOverBudget = percentage > 100;

                        return (
                            <Card key={cat.id} className="category-card">
                                <div className="category-header">
                                    <div className="category-info">
                                        <div className="category-color" style={{ background: cat.color }}></div>
                                        <h3>{cat.name}</h3>
                                    </div>
                                    {isEditor && (
                                        <div className="category-actions">
                                            <button onClick={() => handleEdit(cat)} className="icon-btn" title="Edit category" aria-label="Edit category">
                                                <Pencil size={16} />
                                            </button>
                                            <button onClick={() => handleDelete(cat.id!)} className="icon-btn" title="Delete category" aria-label="Delete category">
                                                <Trash2 size={16} />
                                            </button>
                                        </div>
                                    )}
                                </div>

                                <div className="category-stats">
                                    <div className="stat-row">
                                        <span>Spent:</span>
                                        <span className={clsx('amount', isOverBudget && 'over-budget')}>
                                            {currencySymbol}{spent.toFixed(2)}
                                        </span>
                                    </div>
                                    <div className="stat-row">
                                        <span>Budget:</span>
                                        <span>{currencySymbol}{cat.budgetLimit.toFixed(2)}</span>
                                    </div>
                                </div>

                                <div className="progress-container">
                                    <div
                                        className={clsx('progress-fill', isOverBudget && 'over-budget')}
                                        style={{ width: `${Math.min(percentage, 100)}%` }}
                                    ></div>
                                </div>
                                <p className="progress-text">
                                    {percentage.toFixed(0)}% used
                                    {isOverBudget && <span className="over-text"> (Over budget!)</span>}
                                </p>
                            </Card>
                        );
                    })
                )}
            </div>

            {showModal && (
                <CategoryModal
                    category={editingCat}
                    onClose={() => setShowModal(false)}
                    userId={user!.uid}
                    currencySymbol={currencySymbol}
                />
            )}
        </div>
    );
}

function CategoryModal({
    category,
    onClose,
    userId,
    currencySymbol
}: {
    category: Category | null;
    onClose: () => void;
    userId: string;
    currencySymbol: string;
}) {
    const [formData, setFormData] = useState({
        name: category?.name || '',
        budgetLimit: category?.budgetLimit || 0,
        color: category?.color || '#00A3FF'
    });

    const handleSubmit = async (e: React.FormEvent) => {
        e.preventDefault();

        if (category?.id) {
            await updateCategory(category.id, formData);
        } else {
            await addCategory(userId, formData);
        }

        onClose();
    };

    return (
        <div className="modal-overlay" onClick={onClose}>
            <Card className="modal-card" onClick={(e) => e.stopPropagation()}>
                <h2>{category ? 'Edit' : 'Add'} Category</h2>

                <form onSubmit={handleSubmit} className="category-form">
                    <Input
                        label="Category Name"
                        placeholder="e.g. Groceries, Transport"
                        required
                        value={formData.name}
                        onChange={(e) => setFormData({ ...formData, name: e.target.value })}
                    />

                    <Input
                        label={`Monthly Budget Limit (${currencySymbol})`}
                        type="number"
                        step="0.01"
                        required
                        value={formData.budgetLimit}
                        onChange={(e) => setFormData({ ...formData, budgetLimit: parseFloat(e.target.value) || 0 })}
                    />

                    <div className="input-wrapper">
                        <label className="input-label">Color</label>
                        <input
                            type="color"
                            className="color-picker"
                            value={formData.color}
                            onChange={(e) => setFormData({ ...formData, color: e.target.value })}
                        />
                    </div>

                    <div className="modal-actions">
                        <Button type="button" variant="ghost" onClick={onClose}>
                            Cancel
                        </Button>
                        <Button type="submit" variant="primary">
                            {category ? 'Update' : 'Add'}
                        </Button>
                    </div>
                </form>
            </Card>
        </div>
    );
}
