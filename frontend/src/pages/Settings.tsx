import { useState, useEffect, useRef } from 'react';
import clsx from 'clsx';
import { useTranslation } from 'react-i18next';
import { useLocation, useNavigate } from 'react-router-dom';
import { Card } from '../components/Card';
import { Input } from '../components/Input';
import { Button } from '../components/Button';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { InviteTeamModal } from '../components/InviteTeamModal';
import {
    getUserProfile,
    updateUserProfile,
    createUserProfile,
    subscribeToCategoryTypes,
    initializeCategoryTypes,
    addCategoryType,
    updateCategoryType,
    deleteCategoryType,
    deleteUserAccount
} from '../services/firestore';
import { updateProfile, sendPasswordResetEmail, deleteUser, signOut } from 'firebase/auth';
import { auth } from '../lib/firebase';
import { useToast } from '../contexts/ToastContext';
import {
    Bell, Check, Languages, Play, UserPlus, DollarSign, Building2, Crown,
    Eye, Edit3, Shield, Volume2, Plus, Trash2, Tag,
    X, RefreshCw, XCircle, User, Settings as SettingsIcon,
    Users, Layers, Lock, Camera, LogOut, FileText, MessageCircle
} from 'lucide-react';
import './Settings.css';
import type { CategoryTypeConfig } from '../types';


type SettingsTab = 'profile' | 'preferences' | 'workspace' | 'categories';

export function Settings() {
    const { i18n } = useTranslation();
    const location = useLocation();
    const navigate = useNavigate();
    const { user } = useAuth();
    const {
        activeWorkspace,
        workspaces,
        currentUserRole,
        sentWorkspaceInvites,
        acceptWorkspaceInvitation,
        resendInvitation,
        cancelInvitation,
        removeMember,
        leaveWorkspace,
        updateMemberRole
    } = useWorkspace();
    const [displayName, setDisplayName] = useState('');
    const [photoURL, setPhotoURL] = useState('');
    const [currency, setCurrency] = useState<'USD' | 'EUR' | 'GBP' | 'INR' | 'JPY' | 'AUD' | 'CAD' | 'CNY'>('INR');
    const [budgetAlerts, setBudgetAlerts] = useState(true);
    const [language, setLanguage] = useState('en');
    const [preferredVoiceURI, setPreferredVoiceURI] = useState('');
    const [availableVoices, setAvailableVoices] = useState<SpeechSynthesisVoice[]>([]);
    const [loading, setLoading] = useState(false);
    const [saved, setSaved] = useState(false);
    const [isPlaying, setIsPlaying] = useState(false);
    const [showInviteModal, setShowInviteModal] = useState(false);
    const [acceptingInviteId, setAcceptingInviteId] = useState<string | null>(null);
    const [categoryTypes, setCategoryTypes] = useState<CategoryTypeConfig[]>([]);
    const [categoryTypesLoading, setCategoryTypesLoading] = useState(true);
    const [newCategoryTypeName, setNewCategoryTypeName] = useState('');
    const [newCategoryTypeColor, setNewCategoryTypeColor] = useState('#EF4444');
    const [editName, setEditName] = useState('');
    const [removingMemberId, setRemovingMemberId] = useState<string | null>(null);
    const fileInputRef = useRef<HTMLInputElement>(null);
    const processedInviteRef = useRef<string | null>(null);
    const [updatingInviteId, setUpdatingInviteId] = useState<string | null>(null);
    const [activeTab, setActiveTab] = useState<SettingsTab>('profile');
    const [memberSince, setMemberSince] = useState<string>('');
    const [hasChanges, setHasChanges] = useState(false);
    const [planExpiresAt, setPlanExpiresAt] = useState<number | null>(null);
    const [userTier, setUserTier] = useState<string>('free');
    const [showAddCategoryType, setShowAddCategoryType] = useState(false);
    const [newCategoryTypeTransaction, setNewCategoryTypeTransaction] = useState<'income' | 'expense'>('expense');
    const [editingCategoryTypeId, setEditingCategoryTypeId] = useState<string | null>(null);

    // Account Deletion States
    const [showDeleteModal, setShowDeleteModal] = useState(false);
    const [showFeedbackModal, setShowFeedbackModal] = useState(false);
    const [feedbackText, setFeedbackText] = useState('');
    const [feedbackSent, setFeedbackSent] = useState(false);
    const [deleteConfirmationName, setDeleteConfirmationName] = useState('');
    const [isDeleting, setIsDeleting] = useState(false);
    const [showSecurityModal, setShowSecurityModal] = useState(false);
    const [deletionBlockedData, setDeletionBlockedData] = useState<{
        ownedShared: any[],
        memberOfOthers: any[]
    } | null>(null);

    const TABS: { id: SettingsTab; label: string; icon: React.ReactNode }[] = [
        { id: 'profile', label: 'Profile', icon: <User size={18} /> },
        { id: 'preferences', label: 'Preferences', icon: <SettingsIcon size={18} /> },
        { id: 'workspace', label: 'Workspace', icon: <Users size={18} /> },
        { id: 'categories', label: 'Categories', icon: <Layers size={18} /> },
    ];

    const formatMemberSince = (value?: number | string | null) => {
        if (!value) return '';
        const parsedDate = typeof value === 'number' ? new Date(value) : new Date(value);
        if (Number.isNaN(parsedDate.getTime())) return '';
        return parsedDate.toLocaleDateString('en-US', { month: 'long', year: 'numeric' });
    };

    const getInitials = (value: string) => {
        if (!value) return 'U';
        const parts = value.trim().split(' ').filter(Boolean);
        if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
        return `${parts[0][0] ?? ''}${parts[1][0] ?? ''}`.toUpperCase();
    };

    const handleLogout = async () => {
        try {
            await signOut(auth);
            navigate('/login');
        } catch (error) {
            console.error('Logout failed:', error);
        }
    };

    const handleDeleteAccountRequest = () => {
        if (!user) return;

        // 1. Strict Workspace Check
        const ownedShared = workspaces.filter(ws =>
            ws.ownerId === user.uid &&
            ws.id !== user.uid &&
            Object.keys(ws.members || {}).length > 1
        );

        const memberOfOthers = workspaces.filter(ws =>
            ws.ownerId !== user.uid
        );

        if (ownedShared.length > 0 || memberOfOthers.length > 0) {
            setDeletionBlockedData({ ownedShared, memberOfOthers });
            return;
        }

        setShowDeleteModal(true);
    };

    const handleFinalDelete = async () => {
        const targetName = displayName || user?.displayName || user?.email?.split('@')[0];
        if (!user || deleteConfirmationName.trim() !== targetName) return;

        setIsDeleting(true);
        const uid = user.uid;

        try {
            // Delete Auth User First (Safety First)
            await deleteUser(user);

            // Success! Auth is gone, now clean up Firestore
            try {
                await deleteUserAccount(uid);
            } catch (err) {
                console.error("Firestore cleanup failed after auth deletion:", err);
            }

            showToast("Account and data deleted successfully.", "success");
            navigate("/login");
        } catch (error: any) {
            console.error("Delete account error:", error);
            setIsDeleting(false);
            setShowDeleteModal(false);

            if (error.code === 'auth/requires-recent-login') {
                setShowSecurityModal(true);
            } else {
                showToast(`Deletion failed: ${error.message}`, "error");
            }
        }
    };

    useEffect(() => {
        const loadVoices = () => {
            const voices = window.speechSynthesis.getVoices();
            setAvailableVoices(voices);
        };
        loadVoices();
        if (window.speechSynthesis.onvoiceschanged !== undefined) {
            window.speechSynthesis.onvoiceschanged = loadVoices;
        }
    }, []);

    useEffect(() => {
        if (!user) return;
        let cancelled = false;
        let unsubscribe: (() => void) | undefined;
        
        const workspaceId = activeWorkspace?.id || user.uid;
        setCategoryTypesLoading(true);

        const setupCategories = async () => {
            try {
                await initializeCategoryTypes(workspaceId);
                if (cancelled) return;
                unsubscribe = subscribeToCategoryTypes(workspaceId, (types) => {
                    if (cancelled) return;
                    setCategoryTypes(types);
                    setCategoryTypesLoading(false);
                });
            } catch (error) {
                console.error('[Settings] Failed to setup categories:', error);
                if (!cancelled) setCategoryTypesLoading(false);
            }
        };
        
        setupCategories();
        return () => {
            cancelled = true;
            if (unsubscribe) unsubscribe();
        };
    }, [user, activeWorkspace?.id]);

    const handleAddCategoryType = async () => {
        if (!newCategoryTypeName.trim() || !user) return;
        const workspaceId = activeWorkspace?.id || user.uid;
        try {
            await addCategoryType(workspaceId, {
                name: newCategoryTypeName.trim(),
                color: newCategoryTypeColor,
                transactionType: newCategoryTypeTransaction
            });
            setNewCategoryTypeName('');
            setNewCategoryTypeColor('#EF4444');
            setShowAddCategoryType(false);
            showToast('Category type added successfully', 'success');
        } catch (error) {
            console.error('Error adding category type:', error);
            showToast('Failed to add category type', 'error');
        }
    };

    const handleUpdateCategoryType = async (id: string) => {
        if (!editName.trim()) return;
        try {
            await updateCategoryType(id, { name: editName.trim() });
            setEditingCategoryTypeId(null);
            setEditName('');
            showToast('Category type updated', 'success');
        } catch (error) {
            console.error('Error updating category type:', error);
            showToast('Failed to update category type', 'error');
        }
    };

    const handleDeleteCategoryType = async (id: string) => {
        if (!confirm('Are you sure you want to delete this category type?')) return;
        try {
            await deleteCategoryType(id);
            showToast('Category type deleted', 'success');
        } catch (error) {
            console.error('Error deleting category type:', error);
            showToast('Failed to delete category type', 'error');
        }
    };

    const startEditing = (catType: CategoryTypeConfig) => {
        setEditingCategoryTypeId(catType.id || null);
        setEditName(catType.name);
    };

    useEffect(() => {
        if (!user) return;
        getUserProfile(user.uid).then(p => {
            if (p) {
                setDisplayName(p.displayName || '');
                setPhotoURL(p.photoURL || '');
                setCurrency(p.currency);
                setBudgetAlerts(p.budgetAlerts);
                setLanguage(p.language || 'en');
                setPreferredVoiceURI(p.preferredVoiceURI || '');
                setMemberSince(formatMemberSince(p.createdAt || user.metadata?.creationTime || null));
                setUserTier(p.tier || 'free');
                setPlanExpiresAt(p.planExpiresAt || null);
                if (p.language) i18n.changeLanguage(p.language);
            } else {
                createUserProfile(user.uid, user.email || '', user.displayName || '').then(newProfile => {
                    setDisplayName(newProfile.displayName || '');
                    setPhotoURL(newProfile.photoURL || '');
                    setCurrency(newProfile.currency);
                    setBudgetAlerts(newProfile.budgetAlerts);
                    setLanguage(newProfile.language || 'en');
                    setPreferredVoiceURI(newProfile.preferredVoiceURI || '');
                    setMemberSince(formatMemberSince(newProfile.createdAt || user.metadata?.creationTime || null));
                });
            }
        });
    }, [user, i18n]);

    // Track changes for floating save button
    type CurrencyType = 'USD' | 'EUR' | 'GBP' | 'INR' | 'JPY' | 'AUD' | 'CAD' | 'CNY';
    const [initialValues, setInitialValues] = useState<{
        displayName: string;
        photoURL: string;
        currency: CurrencyType;
        budgetAlerts: boolean;
        language: string;
        preferredVoiceURI: string;
    }>({
        displayName: '',
        photoURL: '',
        currency: 'INR',
        budgetAlerts: true,
        language: 'en',
        preferredVoiceURI: ''
    });

    useEffect(() => {
        const changed =
            displayName !== initialValues.displayName ||
            photoURL !== initialValues.photoURL ||
            currency !== initialValues.currency ||
            budgetAlerts !== initialValues.budgetAlerts ||
            language !== initialValues.language ||
            preferredVoiceURI !== initialValues.preferredVoiceURI;
        setHasChanges(changed);
    }, [displayName, photoURL, currency, budgetAlerts, language, preferredVoiceURI, initialValues]);

    useEffect(() => {
        if (displayName || photoURL || currency || language) {
            setInitialValues({
                displayName,
                photoURL,
                currency,
                budgetAlerts,
                language,
                preferredVoiceURI
            });
        }
    }, [displayName, photoURL, currency, budgetAlerts, language, preferredVoiceURI]);

    const handleFileChange = (e: React.ChangeEvent<HTMLInputElement>) => {
        const file = e.target.files?.[0];
        if (file) {
            const reader = new FileReader();
            reader.onloadend = () => {
                setPhotoURL(reader.result as string);
            };
            reader.readAsDataURL(file);
        }
    };

    const handleSave = async () => {
        if (!user) return;
        setLoading(true);
        setSaved(false);
        try {
            await updateUserProfile(user.uid, {
                displayName,
                photoURL,
                currency,
                budgetAlerts,
                language,
                preferredVoiceURI,
            });
            await i18n.changeLanguage(language);
            if (displayName && displayName !== user.displayName) {
                await updateProfile(user, { displayName });
            }
            setSaved(true);
            setInitialValues({ displayName, photoURL, currency, budgetAlerts, language, preferredVoiceURI });
            setTimeout(() => setSaved(false), 3000);
        } catch (error) {
            console.error('Error saving settings:', error);
            showToast('Failed to save settings. Please try again.', 'error');
        } finally {
            setLoading(false);
        }
    };

    const handlePreviewVoice = () => {
        if (isPlaying) {
            window.speechSynthesis.cancel();
            setIsPlaying(false);
            return;
        }
        const voice = availableVoices.find(v => v.voiceURI === preferredVoiceURI);
        const utterance = new SpeechSynthesisUtterance(
            language === 'hi'
                ? "नमस्ते, मैं आपका AI कोच हूँ। मैं आपकी वित्तीय लक्ष्यों को प्राप्त करने में मदद करूँगा।"
                : "Hello, I am your AI Coach. I will help you achieve your financial goals."
        );
        if (voice) utterance.voice = voice;
        utterance.lang = language === 'hi' ? 'hi-IN' : 'en-US';
        utterance.onstart = () => setIsPlaying(true);
        utterance.onend = () => setIsPlaying(false);
        utterance.onerror = () => setIsPlaying(false);
        window.speechSynthesis.speak(utterance);
    };

    const { showToast } = useToast();

    const handleResendInvite = async (inviteId: string) => {
        setUpdatingInviteId(inviteId);
        try {
            await resendInvitation(inviteId);
            showToast('Invitation resent successfully', 'success');
        } catch (error) {
            console.error('Error resending invite:', error);
            showToast('Failed to resend invitation', 'error');
        } finally {
            setUpdatingInviteId(null);
        }
    };

    const handleCancelInvite = async (inviteId: string) => {
        try {
            setUpdatingInviteId(inviteId);
            await cancelInvitation(inviteId);
            showToast('Invitation cancelled', 'success');
        } catch (error) {
            console.error('Error cancelling invite:', error);
            showToast('Failed to cancel invitation', 'error');
        } finally {
            setUpdatingInviteId(null);
        }
    };

    const getRoleIcon = (role: string) => {
        switch (role) {
            case 'owner': return <Crown size={14} />;
            case 'admin': return <Shield size={14} />;
            case 'editor': return <Edit3 size={14} />;
            case 'viewer': return <Eye size={14} />;
            default: return null;
        }
    };

    const getRoleLabel = (role: string) => {
        switch (role) {
            case 'owner': return 'Owner';
            case 'admin': return 'Admin';
            case 'editor': return 'Editor';
            case 'viewer': return 'Viewer';
            default: return 'Unknown';
        }
    };

    const getRoleDescription = (role: string) => {
        switch (role) {
            case 'owner': return 'Full control including billing, invites, and workspace settings.';
            case 'admin': return 'Manage the team, resend invites, and edit all workspace data.';
            case 'editor': return 'Create and edit transactions, goals, and loans.';
            case 'viewer': return 'View-only access. Editing and inviting are disabled.';
            default: return 'Limited access.';
        }
    };

    const handleAcceptInvitation = async (inviteReference: string) => {
        try {
            setAcceptingInviteId(inviteReference);
            await acceptWorkspaceInvitation(inviteReference);
            showToast('Invitation accepted. You can now switch to this workspace.', 'success');
        } catch (error) {
            console.error('Failed to accept invitation:', error);
            const message = error instanceof Error && error.message
                ? error.message
                : 'Failed to accept invitation. Please try again.';
            showToast(message, 'error');
            processedInviteRef.current = null;
        } finally {
            setAcceptingInviteId(null);
            navigate(location.pathname, { replace: true });
        }
    };

    useEffect(() => {
        const params = new URLSearchParams(location.search);
        const inviteId = params.get('inviteId') || params.get('inviteWorkspace');
        if (!inviteId || acceptingInviteId || processedInviteRef.current === inviteId) return;
        if (!user) return; // wait for authentication before auto-accepting
        processedInviteRef.current = inviteId;
        handleAcceptInvitation(inviteId);
    }, [location.search, acceptingInviteId, user]);

    // Auto-switch to workspace tab if there are pending invites from URL
    useEffect(() => {
        const params = new URLSearchParams(location.search);
        if (params.get('inviteId') || params.get('inviteWorkspace')) {
            setActiveTab('workspace');
        }
    }, [location.search]);

    const CURRENCY_OPTIONS = [
        { value: 'USD', label: 'USD', symbol: '$' },
        { value: 'EUR', label: 'EUR', symbol: '€' },
        { value: 'GBP', label: 'GBP', symbol: '£' },
        { value: 'INR', label: 'INR', symbol: '₹' },
        { value: 'JPY', label: 'JPY', symbol: '¥' },
        { value: 'AUD', label: 'AUD', symbol: 'A$' },
        { value: 'CAD', label: 'CAD', symbol: 'C$' },
        { value: 'CNY', label: 'CNY', symbol: '¥' },
    ];

    const memberSinceDisplay = memberSince || formatMemberSince(user?.metadata?.creationTime || null);
    const heroName = displayName || user?.displayName || (user?.email ? user.email.split('@')[0] : 'New User');
    const heroAvatar = photoURL || user?.photoURL || '';
    const canInviteMembers = currentUserRole === 'owner' || currentUserRole === 'admin';
    const workspaceName = activeWorkspace?.name || 'Personal Workspace';
    const workspaceRole = getRoleLabel(currentUserRole || 'owner');

    return (
        <div className="settings-page">
            {/* Header */}
            <div className="settings-header">
                <div>
                    <p className="page-subtitle">Account & preferences</p>
                </div>
                <div className="workspace-pill" title={`You are viewing ${workspaceName}`}>
                    <Building2 size={16} />
                    <span>{workspaceName}</span>
                    <span className="workspace-pill-role">{workspaceRole}</span>
                </div>
            </div>

            {/* Tab Navigation */}
            <div className="settings-tabs">
                {TABS.map(tab => (
                    <button
                        key={tab.id}
                        className={clsx('settings-tab', activeTab === tab.id && 'active')}
                        onClick={() => setActiveTab(tab.id)}
                    >
                        {tab.icon}
                        <span>{tab.label}</span>
                    </button>
                ))}
            </div>

            {/* Tab Content */}
            <div className="settings-content">
                {/* ===== PROFILE TAB ===== */}
                {activeTab === 'profile' && (
                    <div className="settings-panel profile-v2">
                        <Card className="settings-card profile-hero-card">
                            <div className="profile-picture-section">
                                <div className="hero-avatar-wrapper" onClick={() => fileInputRef.current?.click()}>
                                    {heroAvatar ? (
                                        <img src={heroAvatar} alt="Profile" className="hero-avatar-image" />
                                    ) : (
                                        <div className="hero-avatar-initials">{getInitials(heroName)}</div>
                                    )}
                                    <div className="avatar-edit-overlay">
                                        <Camera size={20} />
                                    </div>
                                    <input
                                        type="file"
                                        ref={fileInputRef}
                                        className="hidden-file-input"
                                        accept="image/*"
                                        onChange={handleFileChange}
                                        title="Change profile picture"
                                    />
                                </div>
                                <div className="profile-info">
                                    <Input
                                        label="Display Name"
                                        id="name-edit-input"
                                        value={displayName}
                                        onChange={(e) => setDisplayName(e.target.value)}
                                        placeholder="Enter your display name"
                                        className="name-input inline-name-input"
                                    />
                                    <p className="profile-email">{user?.email}</p>

                                    <div className="tier-badge-container">
                                        <div className={`tier-badge ${userTier}`}>
                                            {userTier === 'pro' ? <Crown size={12} /> : userTier === 'premium' ? <Shield size={12} /> : <User size={12} />}
                                            <span>{userTier === 'pro' ? 'PRO MAX' : userTier === 'premium' ? 'SAVVY' : 'FREE'}</span>
                                        </div>
                                        {planExpiresAt && userTier !== 'free' && (
                                            <span className="expiry-text">
                                                Ends on: {new Date(planExpiresAt).toLocaleDateString('en-US', { day: '2-digit', month: 'short', year: 'numeric' })}
                                            </span>
                                        )}
                                    </div>

                                    {memberSinceDisplay && <p className="profile-member-since">Member since {memberSinceDisplay}</p>}
                                </div>
                            </div>

                            <div className="password-section">
                                <Button variant="secondary" onClick={async () => {
                                    if (user?.email) {
                                        try {
                                            await sendPasswordResetEmail(auth, user.email);
                                            showToast('Password reset email sent!', 'success');
                                        } catch (error) {
                                            showToast('Failed to send reset email.', 'error');
                                        }
                                    }
                                }} className="password-btn">
                                    <Lock size={16} />
                                    Update Password
                                </Button>
                            </div>
                        </Card>

                        {/* Danger Zone */}
                        <div className="danger-zone-section" style={{ marginTop: '2rem' }}>
                            <h3 className="section-title text-red-500">Danger Zone</h3>
                            <Card className="settings-card border-red-500/20 bg-red-500/5">
                                <div className="flex items-center justify-between gap-4">
                                    <div>
                                        <h4 className="font-bold text-red-500 mb-1">Delete Account</h4>
                                        <p className="text-sm text-gray-400">
                                            Permanently remove your account and all personal data. Contributions to shared workspaces will be preserved.
                                        </p>
                                    </div>
                                    <Button
                                        variant="secondary"
                                        className="border-red-500/50 text-red-500 hover:bg-red-500/10 whitespace-nowrap"
                                        onClick={handleDeleteAccountRequest}
                                    >
                                        <Trash2 size={16} />
                                        Delete My Account
                                    </Button>
                                </div>
                            </Card>
                        </div>
                    </div>
                )}

                {/* ===== PREFERENCES TAB ===== */}
                {activeTab === 'preferences' && (
                    <div className="settings-panel">
                        <Card className="settings-card">
                            <div className="card-icon-header">
                                <div className="icon-circle"><SettingsIcon size={22} /></div>
                                <div><h2>Regional & AI Preferences</h2></div>
                            </div>
                            <div className="preferences-grid">
                                <div className="preference-item">
                                    <div className="preference-label">
                                        <DollarSign size={18} />
                                        <span>Default Currency</span>
                                    </div>
                                    <div className="preference-control">
                                        <div className="currency-pills">
                                            {CURRENCY_OPTIONS.map(c => (
                                                <button
                                                    key={c.value}
                                                    className={`currency-pill ${currency === c.value ? 'active' : ''}`}
                                                    onClick={() => setCurrency(c.value as typeof currency)}
                                                >
                                                    {c.symbol} {c.label}
                                                </button>
                                            ))}
                                        </div>
                                    </div>
                                </div>

                                <div className="preference-item">
                                    <div className="preference-label">
                                        <Languages size={18} />
                                        <span>Interface Language</span>
                                    </div>
                                    <div className="preference-control">
                                        <select
                                            value={language}
                                            onChange={(e) => setLanguage(e.target.value)}
                                            className="settings-select"
                                            title="Select interface language"
                                        >
                                            <option value="en">English (US)</option>
                                            <option value="hi">हिन्दी (India)</option>
                                        </select>
                                    </div>
                                </div>

                                <div className="preference-item">
                                    <div className="preference-label">
                                        <Volume2 size={18} />
                                        <span>AI Voice Model</span>
                                    </div>
                                    <div className="preference-control voice-control">
                                        <select
                                            value={preferredVoiceURI}
                                            onChange={(e) => setPreferredVoiceURI(e.target.value)}
                                            className="settings-select"
                                            title="Select AI voice model"
                                        >
                                            <option value="">System Optimized</option>
                                            {availableVoices
                                                .filter(v => v.lang.startsWith(language === 'hi' ? 'hi' : 'en'))
                                                .map(voice => (
                                                    <option key={voice.voiceURI} value={voice.voiceURI}>
                                                        {voice.name.length > 25 ? voice.name.substring(0, 25) + '...' : voice.name}
                                                    </option>
                                                ))}
                                        </select>
                                        <button
                                            className={`play-button ${isPlaying ? 'playing' : ''}`}
                                            onClick={handlePreviewVoice}
                                            title={isPlaying ? 'Stop' : 'Preview AI Voice'}
                                        >
                                            <Play size={18} fill={isPlaying ? "white" : "none"} />
                                        </button>
                                    </div>
                                </div>

                                <div className="preference-item">
                                    <div className="preference-label">
                                        <Bell size={18} />
                                        <span>Smart Budget Alerts</span>
                                    </div>
                                    <div className="preference-control">
                                        <button
                                            className={`toggle-button ${budgetAlerts ? 'on' : 'off'}`}
                                            onClick={() => setBudgetAlerts(!budgetAlerts)}
                                            aria-label="Toggle budget alerts"
                                        >
                                            <span className="toggle-knob" />
                                        </button>
                                    </div>
                                </div>
                            </div>
                        </Card>
                    </div>
                )}

                {/* ===== WORKSPACE TAB ===== */}
                {activeTab === 'workspace' && (
                    <div className="settings-panel">
                        <Card className="settings-card">
                            <div className="card-icon-header">
                                <div className="icon-circle"><Building2 size={22} /></div>
                                <div><h2>Current Workspace</h2></div>
                            </div>
                            <div className="workspace-content">
                                <div className="workspace-current">
                                    <div className="workspace-badge">
                                        <Building2 size={18} />
                                        <span>{activeWorkspace?.name || 'Personal Workspace'}</span>
                                    </div>
                                    <div className="role-badge">
                                        {getRoleIcon(currentUserRole || 'owner')}
                                        <span>{getRoleLabel(currentUserRole || 'owner')}</span>
                                    </div>
                                </div>
                                <p className="section-description" style={{ marginBottom: 0 }}>
                                    {getRoleDescription(currentUserRole || 'viewer')}
                                </p>
                            </div>
                        </Card>

                        <Card className="settings-card">
                            <div className="card-icon-header">
                                <div className="icon-circle"><UserPlus size={22} /></div>
                                <div><h2>Team Members</h2></div>
                            </div>
                            <div className="team-members-header">
                                <p className="section-description">
                                    Manage who has access to this workspace and their permission levels.
                                </p>
                                {canInviteMembers && (
                                    <Button
                                        variant="primary"
                                        onClick={() => setShowInviteModal(true)}
                                        className="invite-team-btn"
                                    >
                                        <UserPlus size={18} />
                                        Invite Member
                                    </Button>
                                )}
                            </div>
                            {!canInviteMembers && (
                                <div className="permission-banner">
                                    <Lock size={16} />
                                    <div>
                                        <strong>View-only access</strong>
                                        <div className="permission-subtext">
                                            You don't have permission to invite or manage members in this workspace.
                                        </div>
                                    </div>
                                </div>
                            )}
                            {sentWorkspaceInvites.length > 0 && (
                                <div className="sent-invites-section">
                                    <h3 className="section-subtitle">
                                        <UserPlus size={16} />
                                        Sent Invitations
                                        <span className="invite-count">{sentWorkspaceInvites.length}</span>
                                    </h3>
                                    <div className="sent-invites-list">
                                        {sentWorkspaceInvites.map(invite => (
                                            <div key={invite.id} className="sent-invite-row">
                                                <div className="invite-main">
                                                    <span className="invite-email">{invite.email}</span>
                                                    <div className="invite-meta">
                                                        <span className="role-tag mini">{getRoleLabel(invite.role)}</span>
                                                        <span className={`status-tag mini status-${invite.status || 'pending'}`}>
                                                            {(invite.status || 'pending').charAt(0).toUpperCase() + (invite.status || 'pending').slice(1)}
                                                        </span>
                                                        <span className="time-tag mini">Sent {new Date(invite.createdAt).toLocaleDateString()}</span>
                                                    </div>
                                                </div>
                                                <div className="invite-actions">
                                                    <button
                                                        className="action-icon-btn"
                                                        onClick={() => invite.id && handleResendInvite(invite.id)}
                                                        title={canInviteMembers ? 'Resend Invitation' : 'Only admins can resend'}
                                                        disabled={!canInviteMembers || updatingInviteId === invite.id || invite.status !== 'pending'}
                                                    >
                                                        <RefreshCw size={14} className={updatingInviteId === invite.id ? 'animate-spin' : ''} />
                                                    </button>
                                                    <button
                                                        className="action-icon-btn delete"
                                                        onClick={() => invite.id && handleCancelInvite(invite.id)}
                                                        title={canInviteMembers ? 'Cancel Invitation' : 'Only admins can cancel'}
                                                        aria-label="Cancel Invitation"
                                                        disabled={!canInviteMembers || updatingInviteId === invite.id || invite.status !== 'pending'}
                                                    >
                                                        <XCircle size={14} />
                                                    </button>
                                                </div>
                                            </div>
                                        ))}
                                    </div>
                                </div>
                            )}
                        </Card>

                        {activeWorkspace && Object.keys(activeWorkspace.members || {}).filter(
                            uid => activeWorkspace.members[uid]?.status !== 'pending'
                        ).length > 0 && (
                                <Card className="settings-card">
                                    <div className="card-icon-header">
                                        <div className="icon-circle"><Users size={22} /></div>
                                        <div><h2>Active Members</h2></div>
                                    </div>
                                    <div className="active-members-list">
                                        {Object.entries(activeWorkspace.members)
                                            .filter(([, member]) => member.status !== 'pending')
                                            .map(([uid, member]) => (
                                                <div key={uid} className="active-member-row">
                                                    <div className="member-avatar-wrap">
                                                        <div className="member-initials-avatar">
                                                            {(member.displayName || member.email || '?').charAt(0).toUpperCase()}
                                                        </div>
                                                    </div>
                                                    <div className="member-info">
                                                        <span className="member-display-name">
                                                            {member.displayName || member.email}
                                                        </span>
                                                        <span className="member-email-sub">{member.email}</span>
                                                    </div>
                                                    <div className="member-role-area">
                                                        {canInviteMembers && member.role !== 'owner' && uid !== user?.uid ? (
                                                            <select
                                                                className="role-select-dropdown"
                                                                value={member.role || 'viewer'}
                                                                onChange={async (e) => {
                                                                    const newRole = e.target.value as 'admin' | 'editor' | 'viewer' | 'commenter';
                                                                    if (!activeWorkspace.id) return;
                                                                    try {
                                                                        await updateMemberRole(activeWorkspace.id, uid, newRole);
                                                                        showToast(`Role updated to ${getRoleLabel(newRole)}`, 'success');
                                                                    } catch (error) {
                                                                        const msg = error instanceof Error ? error.message : 'Failed to update role';
                                                                        showToast(msg, 'error');
                                                                    }
                                                                }}
                                                            >
                                                                <option value="admin">Admin</option>
                                                                <option value="editor">Editor</option>
                                                                <option value="viewer">Viewer</option>
                                                            </select>
                                                        ) : (
                                                            <span className={`role-badge-pill role-${member.role}`}>
                                                                {getRoleIcon(member.role)}
                                                                {getRoleLabel(member.role)}
                                                            </span>
                                                        )}
                                                    </div>
                                                    {canInviteMembers && member.role !== 'owner' && uid !== user?.uid && (
                                                        <button
                                                            className="action-icon-btn delete"
                                                            title="Remove Member"
                                                            aria-label="Remove Member"
                                                            disabled={removingMemberId === uid}
                                                            onClick={async () => {
                                                                if (!activeWorkspace.id) return;
                                                                const ok = window.confirm(`Remove ${member.displayName || member.email} from this workspace?`);
                                                                if (!ok) return;
                                                                setRemovingMemberId(uid);
                                                                try {
                                                                    await removeMember(activeWorkspace.id, uid);
                                                                    showToast('Member removed', 'success');
                                                                } catch {
                                                                    showToast('Failed to remove member', 'error');
                                                                } finally {
                                                                    setRemovingMemberId(null);
                                                                }
                                                            }}
                                                        >
                                                            <XCircle size={14} />
                                                        </button>
                                                    )}
                                                </div>
                                            ))
                                        }
                                    </div>
                                </Card>
                            )}

                        {activeWorkspace && activeWorkspace.ownerId !== user?.uid && (
                            <Card className="settings-card" style={{ borderColor: '#EF4444', borderWidth: 1 }}>
                                <div className="card-icon-header">
                                    <div className="icon-circle" style={{ background: '#EF444420' }}><LogOut size={22} color="#EF4444" /></div>
                                    <div><h2 style={{ color: '#EF4444' }}>Leave Workspace</h2></div>
                                </div>
                                <p className="section-description">
                                    You will lose access to all data in this workspace. This cannot be undone.
                                </p>
                                <Button
                                    variant="danger"
                                    className="w-full mt-4"
                                    onClick={async () => {
                                        if (!activeWorkspace.id) return;
                                        const ok = window.confirm('Are you sure you want to leave this workspace? You will lose access to all its data.');
                                        if (!ok) return;
                                        try {
                                            await leaveWorkspace(activeWorkspace.id);
                                            showToast('Left workspace successfully', 'success');
                                        } catch (error: any) {
                                            console.error('[LeaveWorkspace] Error:', error);
                                            showToast(error?.message || error?.toString() || 'Something went wrong', 'error');
                                        }
                                    }}
                                >
                                    <LogOut size={16} /> Leave Workspace
                                </Button>
                            </Card>
                        )}
                    </div>
                )}

                {/* ===== CATEGORIES TAB ===== */}
                {activeTab === 'categories' && (
                    <div className="settings-panel">
                        <Card className="settings-card">
                            <div className="card-icon-header">
                                <div className="icon-circle"><Tag size={22} /></div>
                                <div><h2>Category Management</h2></div>
                            </div>
                            <div className="category-types-list">
                                <div className="category-type-group">
                                    <h4>Expense Categories</h4>
                                    {categoryTypesLoading ? (
                                        <div className="loading-categories"><p>Loading...</p></div>
                                    ) : (
                                        categoryTypes.filter(c => c.transactionType === 'expense').map(catType => (
                                            <div key={catType.id} className="category-type-item">
                                                <div className="category-row">
                                                    <div className="category-type-info">
                                                        <span className="category-type-icon">📌</span>
                                                        {editingCategoryTypeId === catType.id ? (
                                                            <input
                                                                className="category-edit-input"
                                                                value={editName}
                                                                onChange={e => setEditName(e.target.value)}
                                                                onKeyDown={e => { if (e.key === 'Enter' && catType.id) handleUpdateCategoryType(catType.id); }}
                                                                autoFocus
                                                            />
                                                        ) : (
                                                            <span className="category-type-name">{catType.name}</span>
                                                        )}
                                                    </div>
                                                    <div className="category-type-actions">
                                                        {editingCategoryTypeId === catType.id ? (
                                                            <button className="delete-btn" onClick={() => catType.id && handleUpdateCategoryType(catType.id)} title="Save"><Check size={14} /></button>
                                                        ) : (
                                                            <button className="delete-btn" onClick={() => startEditing(catType)} title="Edit"><Edit3 size={14} /></button>
                                                        )}
                                                        <button className="delete-btn" onClick={() => catType.id && handleDeleteCategoryType(catType.id)} title="Delete"><Trash2 size={14} /></button>
                                                    </div>
                                                </div>
                                            </div>
                                        ))
                                    )}
                                </div>
                            </div>
                            {showAddCategoryType && (
                                <div className="add-category-form">
                                    <select
                                        className="role-select-dropdown"
                                        value={newCategoryTypeTransaction}
                                        onChange={e => setNewCategoryTypeTransaction(e.target.value as 'income' | 'expense')}
                                    >
                                        <option value="expense">Expense</option>
                                        <option value="income">Income</option>
                                    </select>
                                    <input
                                        className="category-edit-input"
                                        placeholder="Category name"
                                        value={newCategoryTypeName}
                                        onChange={e => setNewCategoryTypeName(e.target.value)}
                                        onKeyDown={e => { if (e.key === 'Enter') handleAddCategoryType(); }}
                                        autoFocus
                                    />
                                    <input
                                        type="color"
                                        value={newCategoryTypeColor}
                                        onChange={e => setNewCategoryTypeColor(e.target.value)}
                                        style={{ width: 36, height: 36, border: 'none', background: 'none', cursor: 'pointer' }}
                                    />
                                    <div style={{ display: 'flex', gap: 8 }}>
                                        <button className="delete-btn" onClick={handleAddCategoryType} title="Add"><Check size={14} /></button>
                                        <button className="delete-btn" onClick={() => setShowAddCategoryType(false)} title="Cancel"><X size={14} /></button>
                                    </div>
                                </div>
                            )}
                            {!showAddCategoryType && (
                                <Button variant="secondary" onClick={() => setShowAddCategoryType(true)} className="add-category-btn">
                                    <Plus size={16} /> Register New Category
                                </Button>
                            )}
                        </Card>
                    </div>
                )}
            </div>

            {/* LEGAL */}
            <div className="settings-panel" style={{ marginTop: '1rem' }}>
                <Card className="settings-card">
                    <div className="card-icon-header">
                        <div className="icon-circle"><Shield size={22} /></div>
                        <div><h2>Legal & App Info</h2></div>
                    </div>
                    <div className="flex flex-col gap-0">
                        <a href="https://www.advancedmoneytracker.com/privacy/" target="_blank" rel="noopener noreferrer" className="legal-link">
                            <Shield size={16} /> Privacy Policy
                        </a>
                        <a href="https://www.advancedmoneytracker.com/terms/" target="_blank" rel="noopener noreferrer" className="legal-link">
                            <FileText size={16} /> Terms of Service
                        </a>
                        <a href="https://www.advancedmoneytracker.com/data-safety/" target="_blank" rel="noopener noreferrer" className="legal-link">
                            <Shield size={16} /> Data Safety
                        </a>
                    </div>
                </Card>
                <Card className="settings-card" style={{ marginTop: '1rem' }}>
                    <div className="card-icon-header">
                        <div className="icon-circle"><MessageCircle size={22} /></div>
                        <div><h2>Feedback</h2></div>
                    </div>
                    <p className="feedback-desc">Help us improve the app. Share your thoughts or report an issue.</p>
                    <button className="feedback-send-btn" onClick={() => setShowFeedbackModal(true)}>
                        <MessageCircle size={16} /> Send Feedback
                    </button>
                </Card>
            </div>

            {/* MODALS */}
            {showInviteModal && <InviteTeamModal onClose={() => setShowInviteModal(false)} />}

            {/* Account Deletion Modal */}
            {showDeleteModal && (
                <div className="modal-overlay" onClick={() => setShowDeleteModal(false)}>
                    <div className="modal-card mini-modal" onClick={e => e.stopPropagation()}>
                        <div className="modal-header">
                            <h3 className="text-red-500">Confirm Deletion</h3>
                            <button className="modal-close" onClick={() => setShowDeleteModal(false)}><X size={20} /></button>
                        </div>
                        <div className="modal-body p-6">
                            <p className="text-sm text-gray-400 mb-4">
                                This is permanent. All your transactions and goals will be lost.
                                To confirm, please type: <strong className="text-white">"{displayName || user?.displayName || user?.email?.split('@')[0]}"</strong>
                            </p>
                            <Input
                                value={deleteConfirmationName}
                                onChange={e => setDeleteConfirmationName(e.target.value)}
                                placeholder="Type your name here"
                                className="mb-4"
                            />
                            <div className="flex gap-3">
                                <Button variant="secondary" className="flex-1" onClick={() => setShowDeleteModal(false)}>Cancel</Button>
                                <Button
                                    variant="primary"
                                    className="flex-1 danger-btn"
                                    disabled={isDeleting || deleteConfirmationName.trim() !== (displayName || user?.displayName || user?.email?.split('@')[0])}
                                    onClick={handleFinalDelete}
                                >
                                    {isDeleting ? 'Deleting...' : 'Permanently Delete'}
                                </Button>
                            </div>
                        </div>
                    </div>
                </div>
            )}

            {/* Deletion Blocked Modal */}
            {deletionBlockedData && (
                <div className="modal-overlay" onClick={() => setDeletionBlockedData(null)}>
                    <div className="modal-card" onClick={e => e.stopPropagation()}>
                        <div className="modal-header">
                            <h3 className="text-yellow-500">Action Required</h3>
                            <button className="modal-close" onClick={() => setDeletionBlockedData(null)}><X size={20} /></button>
                        </div>
                        <div className="modal-body p-6">
                            <p className="text-sm text-gray-300 mb-4 font-bold">
                                You must remove workspace associations before you can delete your account:
                            </p>
                            {deletionBlockedData.ownedShared.length > 0 && (
                                <div className="mb-4">
                                    <p className="text-xs uppercase text-primary font-bold mb-2">Workspaces you OWN:</p>
                                    <ul className="text-sm text-gray-400 list-disc pl-5">
                                        {deletionBlockedData.ownedShared.map(ws => (
                                            <li key={ws.id}>{ws.name} ({Object.keys(ws.members).length - 1} other members)</li>
                                        ))}
                                    </ul>
                                    <p className="text-xs text-red-400 mt-2 italic">Remove members or delete these workspaces first.</p>
                                </div>
                            )}
                            {deletionBlockedData.memberOfOthers.length > 0 && (
                                <div>
                                    <p className="text-xs uppercase text-primary font-bold mb-2">Workspaces you JOINED:</p>
                                    <ul className="text-sm text-gray-400 list-disc pl-5">
                                        {deletionBlockedData.memberOfOthers.map(ws => (
                                            <li key={ws.id}>{ws.name}</li>
                                        ))}
                                    </ul>
                                    <p className="text-xs text-red-400 mt-2 italic">You must "Leave" these workspaces first.</p>
                                </div>
                            )}
                            <Button variant="primary" className="w-full mt-6" onClick={() => { setDeletionBlockedData(null); setActiveTab('workspace'); }}>
                                Go to Workspaces
                            </Button>
                        </div>
                    </div>
                </div>
            )}

            {/* Security Verification Modal (requires-recent-login) */}
            {showSecurityModal && (
                <div className="modal-overlay">
                    <div className="modal-card mini-modal">
                        <div className="modal-header">
                            <h3>Security Verification</h3>
                        </div>
                        <div className="modal-body p-6 text-center">
                            <p className="text-sm text-gray-300 mb-6">
                                For your security, please sign in again before deleting your account.
                            </p>
                            <Button variant="primary" className="w-full" onClick={handleLogout}>
                                <LogOut size={18} />
                                Sign In Again
                            </Button>
                        </div>
                    </div>
                </div>
            )}

            {hasChanges && (
                <div className="floating-save-container">
                    <Button variant="primary" onClick={handleSave} disabled={loading} className="floating-save-btn">
                        {saved ? <><Check size={18} /> Saved</> : loading ? 'Saving...' : <><Check size={18} /> Save Changes</>}
                    </Button>
                </div>
            )}

            {/* Feedback Modal */}
            {showFeedbackModal && (
                <div className="modal-overlay" onClick={() => { setShowFeedbackModal(false); setFeedbackSent(false); setFeedbackText(''); }}>
                    <div className="modal-card mini-modal" onClick={e => e.stopPropagation()}>
                        <div className="modal-header">
                            <h3>Send Feedback</h3>
                            <button className="modal-close" onClick={() => { setShowFeedbackModal(false); setFeedbackSent(false); setFeedbackText(''); }}>
                                <X size={20} />
                            </button>
                        </div>
                        {feedbackSent ? (
                            <div className="modal-body p-6 text-center">
                                <p className="text-green-400 mb-4">Thank you for your feedback!</p>
                                <Button variant="primary" onClick={() => { setShowFeedbackModal(false); setFeedbackSent(false); setFeedbackText(''); }}>
                                    Close
                                </Button>
                            </div>
                        ) : (
                            <div className="modal-body p-6">
                                <p className="text-sm text-gray-400 mb-4">
                                    Share your thoughts, report a bug, or suggest an improvement.
                                </p>
                                <textarea
                                    value={feedbackText}
                                    onChange={e => setFeedbackText(e.target.value)}
                                    placeholder="Your feedback..."
                                    rows={4}
                                    className="feedback-textarea"
                                />
                                <div className="flex gap-3 mt-4">
                                    <Button variant="secondary" className="flex-1" onClick={() => { setShowFeedbackModal(false); setFeedbackText(''); }}>
                                        Cancel
                                    </Button>
                                    <Button
                                        variant="primary"
                                        className="flex-1"
                                        disabled={!feedbackText.trim()}
                                        onClick={() => {
                                            console.log('Feedback:', feedbackText);
                                            setFeedbackSent(true);
                                        }}
                                    >
                                        Send
                                    </Button>
                                </div>
                            </div>
                        )}
                    </div>
                </div>
            )}
        </div>
    );
}
