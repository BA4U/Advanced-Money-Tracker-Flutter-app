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
import { getUserProfile, updateUserProfile, createUserProfile, subscribeToCategoryTypes, initializeCategoryTypes, addCategoryType, updateCategoryType, deleteCategoryType } from '../services/firestore';
import { updateProfile, sendPasswordResetEmail } from 'firebase/auth';
import { auth } from '../lib/firebase';
import { useToast } from '../contexts/ToastContext';
import { Bell, Check, Languages, Play, UserPlus, DollarSign, Building2, Crown, Eye, Edit3, Shield, Volume2, Plus, Trash2, Tag, Edit, Check as CheckIcon, X, RefreshCw, XCircle, AlertTriangle, User, Settings as SettingsIcon, Users, Layers, Lock, Camera } from 'lucide-react';
import './Settings.css';
import type { CategoryTypeConfig } from '../types';
import type { WorkspaceInvite } from '../types/workspace';
import { CATEGORY_TYPE_INFO } from '../utils/categoryTypes';

type SettingsTab = 'profile' | 'preferences' | 'workspace' | 'categories';

export function Settings() {
    const { i18n } = useTranslation();
    const location = useLocation();
    const navigate = useNavigate();
    const { user } = useAuth();
    const {
        activeWorkspace,
        currentUserRole,
        pendingWorkspaceInvites,
        sentWorkspaceInvites,
        acceptWorkspaceInvitation,
        resendInvitation,
        updateInvitation,
        cancelInvitation,
        removeMember,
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
    const [showAddCategoryType, setShowAddCategoryType] = useState(false);
    const [editingCategoryTypeId, setEditingCategoryTypeId] = useState<string | null>(null);
    const [newCategoryTypeName, setNewCategoryTypeName] = useState('');
    const [newCategoryTypeTransaction, setNewCategoryTypeTransaction] = useState<'income' | 'expense'>('expense');
    const [newCategoryTypeColor, setNewCategoryTypeColor] = useState('#EF4444');
    const [editName, setEditName] = useState('');
    const [tempEditRole, setTempEditRole] = useState<string | null>(null);
    const [cancelingInvite, setCancelingInvite] = useState<WorkspaceInvite | null>(null);
    const [removingMemberId, setRemovingMemberId] = useState<string | null>(null);
    const fileInputRef = useRef<HTMLInputElement>(null);
    const processedInviteRef = useRef<string | null>(null);
    const [updatingInviteId, setUpdatingInviteId] = useState<string | null>(null);
    const [editingInvite, setEditingInvite] = useState<any | null>(null);
    const [activeTab, setActiveTab] = useState<SettingsTab>('profile');
    const [memberSince, setMemberSince] = useState<string>('');
    const [hasChanges, setHasChanges] = useState(false);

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
        console.log('[Settings] Initializing categories for:', workspaceId);

        const setupCategories = async () => {
            try {
                // First, initialize default categories if they don't exist
                await initializeCategoryTypes(workspaceId);
                
                if (cancelled) return;
                
                // Then set up real-time subscription
                unsubscribe = subscribeToCategoryTypes(workspaceId, (types) => {
                    if (cancelled) return;
                    console.log('[Settings] Received category types:', types.length, types);

                    // Force a minimum set if somehow they are still empty
                    if (types.length === 0) {
                        console.warn('[Settings] No categories found even after init');
                    }

                    setCategoryTypes(types);
                    setCategoryTypesLoading(false);
                });
            } catch (error) {
                console.error('[Settings] Failed to setup categories:', error);
                if (!cancelled) {
                    setCategoryTypesLoading(false);
                }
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
        const hasChanges =
            displayName !== initialValues.displayName ||
            photoURL !== initialValues.photoURL ||
            currency !== initialValues.currency ||
            budgetAlerts !== initialValues.budgetAlerts ||
            language !== initialValues.language ||
            preferredVoiceURI !== initialValues.preferredVoiceURI;
        setHasChanges(hasChanges);
    }, [displayName, photoURL, currency, budgetAlerts, language, preferredVoiceURI, initialValues]);

    // Set initial values when profile loads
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
            let currentProfile = await getUserProfile(user.uid);
            if (!currentProfile) {
                currentProfile = await createUserProfile(user.uid, user.email || '', displayName);
            }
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
            setCancelingInvite(null);
        } catch (error) {
            console.error('Error cancelling invite:', error);
            showToast('Failed to cancel invitation', 'error');
        } finally {
            setUpdatingInviteId(null);
        }
    };

    const handleUpdateInviteRole = async (inviteId: string, role: string) => {
        setUpdatingInviteId(inviteId);
        try {
            await updateInvitation(inviteId, { role: role as any });
            showToast('Invitation role updated', 'success');
            setEditingInvite(null);
        } catch (error) {
            console.error('Error updating invite role:', error);
            showToast('Failed to update role', 'error');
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
            case 'editor': return 'Create and edit transactions, goals, budgets, and loans.';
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
                    <h1>Settings</h1>
                    <p className="page-subtitle">Manage your account and preferences.</p>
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
                        {/* Profile Hero Card */}
                        <Card className="settings-card profile-hero-card">
                            {/* Profile Picture Row */}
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
                                    {memberSinceDisplay && <p className="profile-member-since">Member since {memberSinceDisplay}</p>}
                                </div>
                            </div>

                            {/* Password Update */}
                            <div className="password-section">
                                <Button variant="secondary" onClick={async () => {
                                    const email = user?.email;
                                    if (email) {
                                        try {
                                            await sendPasswordResetEmail(auth, email);
                                            showToast('Password reset email sent!', 'success');
                                        } catch (error) {
                                            console.error('Password reset error:', error);
                                            showToast('Failed to send reset email. Please contact support.', 'error');
                                        }
                                    }
                                }} className="password-btn">
                                    <Lock size={16} />
                                    Update Password
                                </Button>
                            </div>
                        </Card>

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
                        {/* Current workspace info */}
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

                        {/* Team Members - Invite section */}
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

                            {/* Sent Invitations */}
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
                                                        className="action-icon-btn"
                                                        onClick={() => canInviteMembers && setEditingInvite(invite)}
                                                        title={canInviteMembers ? 'Edit Role' : 'Only admins can edit'}
                                                        disabled={!canInviteMembers || invite.status !== 'pending'}
                                                    >
                                                        <Edit3 size={14} />
                                                    </button>
                                                    <button
                                                        className="action-icon-btn delete"
                                                        onClick={() => canInviteMembers && setCancelingInvite(invite)}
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

                        {/* Active Members List */}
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
                                                                <option value="commenter">Commenter</option>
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

                        {/* Pending Invitations for the current user */}
                        {pendingWorkspaceInvites.length > 0 && (
                            <Card className="settings-card">
                                <div className="card-icon-header">
                                    <div className="icon-circle"><UserPlus size={22} /></div>
                                    <div><h2>Pending Collaborations</h2></div>
                                </div>
                                <div className="invitations-list">
                                    {pendingWorkspaceInvites.map(invite => (
                                        <div key={invite.id} className="invitation-card">
                                            <div className="invitation-info">
                                                <Building2 size={18} />
                                                <div className="invitation-details">
                                                    <span className="invitation-name">{invite.workspaceName}</span>
                                                    <span className="invitation-meta">Invited by {invite.invitedByName}</span>
                                                </div>
                                            </div>
                                            <div className="invitation-actions">
                                                <span className="role-tag">{getRoleLabel(invite.role)}</span>
                                                <Button
                                                    size="sm"
                                                    variant="primary"
                                                    onClick={() => invite.id && handleAcceptInvitation(invite.id)}
                                                    disabled={acceptingInviteId === invite.id}
                                                >
                                                    {acceptingInviteId === invite.id ? 'Accepting...' : 'Join Workspace'}
                                                </Button>
                                            </div>
                                        </div>
                                    ))}
                                </div>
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
                            <p className="section-description">
                                Customize your income and expense categories. Edit names, delete unused ones, or add new categories.
                            </p>

                            <div className="category-types-list">
                                <div className="category-type-group">
                                    <h4>Expense Categories</h4>
                                    {categoryTypesLoading ? (
                                        <div className="loading-categories">
                                            <div className="skeleton-line" />
                                            <div className="skeleton-line" />
                                            <p>Loading expense categories...</p>
                                        </div>
                                    ) : categoryTypes.filter(c => c.transactionType === 'expense').length === 0 ? (
                                        <div className="empty-categories">
                                            <p className="text-muted">No expense categories found.</p>
                                            <Button variant="ghost" size="sm" onClick={() => user && initializeCategoryTypes(activeWorkspace?.id || user.uid)}>
                                                Initialize Defaults
                                            </Button>
                                        </div>
                                    ) : (
                                        categoryTypes.filter(c => c.transactionType === 'expense').map(catType => {
                                            const catInfo = CATEGORY_TYPE_INFO[catType.name.toLowerCase() as keyof typeof CATEGORY_TYPE_INFO] || {
                                                icon: '📌',
                                                label: catType.name
                                            };
                                            return (
                                                <div key={catType.id} className="category-type-item">
                                                    {editingCategoryTypeId === catType.id ? (
                                                        <div className="category-type-edit">
                                                            <Input
                                                                value={editName}
                                                                onChange={(e) => setEditName(e.target.value)}
                                                                className="field-input"
                                                                autoFocus
                                                            />
                                                            <div className="edit-actions">
                                                                <button className="edit-btn save" onClick={() => catType.id && handleUpdateCategoryType(catType.id)} title="Save" aria-label="Save category name">
                                                                    <CheckIcon size={14} />
                                                                </button>
                                                                <button className="edit-btn cancel" onClick={() => setEditingCategoryTypeId(null)} title="Cancel" aria-label="Cancel editing">
                                                                    <X size={14} />
                                                                </button>
                                                            </div>
                                                        </div>
                                                    ) : (
                                                            <div className="category-row">
                                                                <div className="category-type-info">
                                                                    <span className="category-type-icon">{catInfo.icon}</span>
                                                                    <div className="category-type-details">
                                                                        <span className="category-type-name">{catType.name}</span>
                                                                        <span className="category-type-tag">Custom</span>
                                                                    </div>
                                                                </div>
                                                                <div className="category-type-color-pill" style={{ backgroundColor: catType.color }} />
                                                                <div className="category-type-actions">
                                                                <button className="edit-btn" onClick={() => startEditing(catType)} title="Edit" aria-label="Edit category">
                                                                    <Edit size={14} />
                                                                </button>
                                                                <button className="delete-btn" onClick={() => catType.id && handleDeleteCategoryType(catType.id)} title="Delete" aria-label="Delete category">
                                                                    <Trash2 size={14} />
                                                                </button>
                                                            </div>
                                                        </div>
                                                    )}
                                                </div>
                                            );
                                        })
                                    )}
                                </div>
                                <div className="category-type-group">
                                    <h4>Income Categories</h4>
                                    {categoryTypesLoading ? (
                                        <div className="loading-categories">
                                            <div className="skeleton-line" />
                                            <p>Loading income categories...</p>
                                        </div>
                                    ) : categoryTypes.filter(c => c.transactionType === 'income').length === 0 ? (
                                        <div className="empty-categories">
                                            <p className="text-muted">No income categories found.</p>
                                        </div>
                                    ) : (
                                        categoryTypes.filter(c => c.transactionType === 'income').map(catType => {
                                            const catInfo = CATEGORY_TYPE_INFO[catType.name.toLowerCase() as keyof typeof CATEGORY_TYPE_INFO] || {
                                                icon: '💰',
                                                label: catType.name
                                            };
                                            return (
                                                <div key={catType.id} className="category-type-item">
                                                    {editingCategoryTypeId === catType.id ? (
                                                        <div className="category-type-edit">
                                                            <Input
                                                                value={editName}
                                                                onChange={(e) => setEditName(e.target.value)}
                                                                className="field-input"
                                                                autoFocus
                                                            />
                                                            <div className="edit-actions">
                                                                <button className="edit-btn save" onClick={() => catType.id && handleUpdateCategoryType(catType.id)} title="Save" aria-label="Save category name">
                                                                    <CheckIcon size={14} />
                                                                </button>
                                                                <button className="edit-btn cancel" onClick={() => setEditingCategoryTypeId(null)} title="Cancel" aria-label="Cancel editing">
                                                                    <X size={14} />
                                                                </button>
                                                            </div>
                                                        </div>
                                                    ) : (
                                                            <div className="category-row">
                                                                <div className="category-type-info">
                                                                    <span className="category-type-icon">{catInfo.icon}</span>
                                                                    <div className="category-type-details">
                                                                        <span className="category-type-name">{catType.name}</span>
                                                                        <span className="category-type-tag">Custom</span>
                                                                    </div>
                                                                </div>
                                                                <div className="category-type-color-pill" style={{ backgroundColor: catType.color }} />
                                                                <div className="category-type-actions">
                                                                <button className="edit-btn" onClick={() => startEditing(catType)} title="Edit" aria-label="Edit category">
                                                                    <Edit size={14} />
                                                                </button>
                                                                <button className="delete-btn" onClick={() => catType.id && handleDeleteCategoryType(catType.id)} title="Delete" aria-label="Delete category">
                                                                    <Trash2 size={14} />
                                                                </button>
                                                            </div>
                                                        </div>
                                                    )}
                                                </div>
                                            );
                                        })
                                    )}
                                </div>
                            </div>

                            {showAddCategoryType ? (
                                <div className="add-category-type-form">
                                    <div className="form-row">
                                        <div className="form-group">
                                            <label>Type</label>
                                            <select
                                                value={newCategoryTypeTransaction}
                                                onChange={(e) => setNewCategoryTypeTransaction(e.target.value as 'income' | 'expense')}
                                                className="settings-select"
                                                title="Transaction type"
                                                aria-label="Transaction type"
                                            >
                                                <option value="expense">Expense</option>
                                                <option value="income">Income</option>
                                            </select>
                                        </div>
                                        <div className="form-group flex-2">
                                            <label>Category Name</label>
                                            <Input
                                                value={newCategoryTypeName}
                                                onChange={(e) => setNewCategoryTypeName(e.target.value)}
                                                placeholder="e.g., Marketing, Sales"
                                                className="field-input"
                                                title="New category name"
                                            />
                                        </div>
                                    </div>
                                    <div className="form-group">
                                        <label>Selection Color</label>
                                        <div className="color-picker-wrapper">
                                            <input
                                                type="color"
                                                value={newCategoryTypeColor}
                                                onChange={(e) => setNewCategoryTypeColor(e.target.value)}
                                                className="native-color-input"
                                                title="Pick a color"
                                            />
                                            <input
                                                type="text"
                                                value={newCategoryTypeColor}
                                                onChange={(e) => {
                                                    const val = e.target.value;
                                                    if (/^#[0-9A-Fa-f]{0,6}$/.test(val)) {
                                                        setNewCategoryTypeColor(val);
                                                    }
                                                }}
                                                placeholder="#000000"
                                                className="hex-input"
                                                title="Enter hex color code"
                                            />
                                            <div className="color-preview" style={{ backgroundColor: newCategoryTypeColor }} />
                                        </div>
                                    </div>
                                    <div className="form-actions">
                                        <Button variant="secondary" size="sm" onClick={() => setShowAddCategoryType(false)}>
                                            Cancel
                                        </Button>
                                        <Button variant="primary" size="sm" onClick={handleAddCategoryType}>
                                            <Plus size={14} />
                                            Create Category
                                        </Button>
                                    </div>
                                </div>
                            ) : (
                                <Button variant="secondary" onClick={() => setShowAddCategoryType(true)} className="add-category-btn">
                                    <Plus size={16} />
                                    Register New Category
                                </Button>
                            )}
                        </Card>
                    </div>
                )}
            </div>

            {/* Modals */}
            {showInviteModal && canInviteMembers && (
                <InviteTeamModal onClose={() => setShowInviteModal(false)} />
            )}

            {editingInvite && (
                <div className="modal-overlay" onClick={() => { setEditingInvite(null); setTempEditRole(null); }}>
                    <div className="modal-card mini-modal" onClick={e => e.stopPropagation()}>
                        <div className="modal-header">
                            <h3>Edit Invitation Role</h3>
                            <button className="modal-close" onClick={() => { setEditingInvite(null); setTempEditRole(null); }} title="Close modal" aria-label="Close modal">
                                <X size={20} />
                            </button>
                        </div>
                        <div className="modal-body p-4">
                            <p className="text-sm text-center mb-6 text-gray-400 font-mono">{editingInvite.email}</p>
                            <div className="role-grid mb-8">
                                {['viewer', 'editor', 'admin'].map(r => (
                                    <button
                                        key={r}
                                        className={clsx('role-btn', (tempEditRole || editingInvite.role) === r && 'active')}
                                        onClick={() => setTempEditRole(r)}
                                        disabled={updatingInviteId === editingInvite.id}
                                    >
                                        {getRoleIcon(r)}
                                        <span>{getRoleLabel(r)}</span>
                                    </button>
                                ))}
                            </div>
                            <div className="modal-footer flex gap-3">
                                <Button variant="secondary" className="flex-1" onClick={() => { setEditingInvite(null); setTempEditRole(null); }}>
                                    Cancel
                                </Button>
                                <Button
                                    variant="primary"
                                    className="flex-1"
                                    onClick={() => tempEditRole && handleUpdateInviteRole(editingInvite.id, tempEditRole)}
                                    disabled={updatingInviteId === editingInvite.id || !tempEditRole || tempEditRole === editingInvite.role}
                                >
                                    {updatingInviteId === editingInvite.id ? 'Saving...' : 'Update Role'}
                                </Button>
                            </div>
                        </div>
                    </div>
                </div>
            )}

            {cancelingInvite && (
                <div className="modal-overlay" onClick={() => { setCancelingInvite(null); }}>
                    <div className="modal-card mini-modal" onClick={e => e.stopPropagation()}>
                        <div className="modal-header">
                            <h3>Cancel Invitation</h3>
                            <button className="modal-close" onClick={() => { setCancelingInvite(null); }} title="Close modal" aria-label="Close modal">
                                <X size={20} />
                            </button>
                        </div>
                        <div className="modal-body p-6 text-center">
                            <div className="warning-icon-circle mx-auto mb-4">
                                <AlertTriangle size={32} className="text-red-500" />
                            </div>
                            <p className="text-lg font-medium mb-2">Are you sure?</p>
                            <p className="text-gray-400 text-sm mb-6">
                                This will revoke the invitation for <br />
                                <span className="font-mono text-white">{cancelingInvite.email}</span>
                            </p>
                            <div className="modal-footer flex gap-3">
                                <Button variant="secondary" className="flex-1" onClick={() => { setCancelingInvite(null); }}>
                                    No, Keep
                                </Button>
                                <Button
                                    variant="primary"
                                    className="flex-1 danger-btn"
                                    onClick={() => cancelingInvite.id && handleCancelInvite(cancelingInvite.id)}
                                    disabled={updatingInviteId === cancelingInvite.id}
                                >
                                    {updatingInviteId === cancelingInvite.id ? 'Revoking...' : 'Yes, Revoke'}
                                </Button>
                            </div>
                        </div>
                    </div>
                </div>
            )}

            {/* Floating Save Button - Shows when changes detected */}
            {hasChanges && (
                <div className="floating-save-container">
                    <Button
                        variant="primary"
                        onClick={handleSave}
                        disabled={loading}
                        className="floating-save-btn"
                    >
                        {saved ? <><Check size={18} /> Saved</> : loading ? 'Saving...' : <><Check size={18} /> Save Changes</>}
                    </Button>
                </div>
            )}
        </div>
    );
}
