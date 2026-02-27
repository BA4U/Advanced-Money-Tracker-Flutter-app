import { useState, useEffect, useRef } from 'react';
import { useTranslation } from 'react-i18next';
import { useLocation } from 'react-router-dom';
import { Card } from '../components/Card';
import { Input } from '../components/Input';
import { Button } from '../components/Button';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import { InviteTeamModal } from '../components/InviteTeamModal';
import { getUserProfile, updateUserProfile, createUserProfile } from '../services/firestore';
import { updateProfile } from 'firebase/auth';
import { useToast } from '../contexts/ToastContext';
import { Bell, Check, Languages, Play, UserPlus, DollarSign, Building2, Crown, Eye, Edit3, Shield } from 'lucide-react';
import './Settings.css';
import type { UserProfile } from '../types';
import type { Workspace } from '../types/workspace';

export function Settings() {
    const { t, i18n } = useTranslation();
    const location = useLocation();
    const { user } = useAuth();
    const {
        activeWorkspace,
        isOwner,
        currentUserRole,
        invitedWorkspaces,
        pendingInvitedWorkspaces,
        acceptWorkspaceInvitation
    } = useWorkspace();
    const [, setProfile] = useState<UserProfile | null>(null);
    const [displayName, setDisplayName] = useState('');
    const [photoURL, setPhotoURL] = useState('');
    const [currency, setCurrency] = useState<'USD' | 'EUR' | 'GBP' | 'INR' | 'JPY' | 'AUD' | 'CAD' | 'CNY'>('INR');
    const [budgetAlerts, setBudgetAlerts] = useState(true);
    const [language, setLanguage] = useState('en');
    const [preferredVoiceURI, setPreferredVoiceURI] = useState('');
    const [availableVoices, setAvailableVoices] = useState<SpeechSynthesisVoice[]>([]);
    const [loading, setLoading] = useState(false);
    const [saved, setSaved] = useState(false);
    const [showInviteModal, setShowInviteModal] = useState(false);
    const [acceptingWorkspaceId, setAcceptingWorkspaceId] = useState<string | null>(null);
    const fileInputRef = useRef<HTMLInputElement>(null);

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
        getUserProfile(user.uid).then(p => {
            if (p) {
                setProfile(p);
                setDisplayName(p.displayName || '');
                setPhotoURL(p.photoURL || '');
                setCurrency(p.currency);
                setBudgetAlerts(p.budgetAlerts);
                setLanguage(p.language || 'en');
                setPreferredVoiceURI(p.preferredVoiceURI || '');
                if (p.language) i18n.changeLanguage(p.language);
            } else {
                createUserProfile(user.uid, user.email || '', user.displayName || '').then(newProfile => {
                    setProfile(newProfile);
                    setDisplayName(newProfile.displayName || '');
                    setPhotoURL(newProfile.photoURL || '');
                    setCurrency(newProfile.currency);
                    setBudgetAlerts(newProfile.budgetAlerts);
                    setLanguage(newProfile.language || 'en');
                    setPreferredVoiceURI(newProfile.preferredVoiceURI || '');
                });
            }
        });
    }, [user, i18n]);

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
            const updatedProfile = await getUserProfile(user.uid);
            if (updatedProfile) setProfile(updatedProfile);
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
        const voice = availableVoices.find(v => v.voiceURI === preferredVoiceURI);
        const utterance = new SpeechSynthesisUtterance(
            language === 'hi'
                ? "नमस्ते, मैं आपका AI कोच हूँ। मैं आपकी वित्तीय लक्ष्यों को प्राप्त करने में मदद करूँगा।"
                : "Hello, I am your AI Coach. I will help you achieve your financial goals."
        );
        if (voice) utterance.voice = voice;
        utterance.lang = language === 'hi' ? 'hi-IN' : 'en-US';
        window.speechSynthesis.speak(utterance);
    };

    const { showToast } = useToast();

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

    const getWorkspaceRole = (workspace: Workspace) => {
        if (!user) return 'viewer';
        return workspace.members?.[user.uid]?.role
            || workspace.members?.[user.email || '']?.role
            || 'viewer';
    };

    const getWorkspaceMember = (workspace: Workspace) => {
        if (!user) return null;
        return workspace.members?.[user.uid] || workspace.members?.[user.email || ''] || null;
    };

    const getInviterName = (workspace: Workspace) => {
        const member = getWorkspaceMember(workspace);
        return member?.invitedByName || 'Workspace owner';
    };

    const handleAcceptInvitation = async (workspaceId: string) => {
        try {
            setAcceptingWorkspaceId(workspaceId);
            await acceptWorkspaceInvitation(workspaceId);
            showToast('Invitation accepted. You can now switch to this workspace.', 'success');
        } catch (error) {
            console.error('Failed to accept invitation:', error);
            showToast('Failed to accept invitation. Please try again.', 'error');
        } finally {
            setAcceptingWorkspaceId(null);
        }
    };

    useEffect(() => {
        const params = new URLSearchParams(location.search);
        const inviteWorkspaceId = params.get('inviteWorkspace');
        if (!inviteWorkspaceId || !pendingInvitedWorkspaces.some(ws => ws.id === inviteWorkspaceId)) return;
        if (acceptingWorkspaceId) return;
        handleAcceptInvitation(inviteWorkspaceId);
    }, [location.search, pendingInvitedWorkspaces]);

    return (
        <div className="settings-page">
            <div className="settings-header">
                <div>
                    <h1>{t('settings.title')}</h1>
                    <p className="page-subtitle">{t('settings.subtitle', { defaultValue: 'Manage your account and preferences' })}</p>
                </div>
                <Button variant="primary" onClick={handleSave} disabled={loading} className="save-btn">
                    {saved ? <><Check size={18} /> Saved</> : loading ? 'Saving...' : 'Save Changes'}
                </Button>
            </div>

            <div className="settings-container">
                <div className="settings-main">
                    <Card className="settings-card profile-card">
                        <div className="profile-header">
                            <div className="profile-avatar-section">
                                <div className="profile-avatar-wrapper" onClick={() => fileInputRef.current?.click()}>
                                    {photoURL ? (
                                        <img src={photoURL} alt="Profile" className="profile-avatar-img" />
                                    ) : (
                                        <div className="profile-avatar-placeholder">
                                            {displayName ? displayName.charAt(0).toUpperCase() : 'U'}
                                        </div>
                                    )}
                                    <div className="avatar-edit-overlay">
                                        <Edit3 size={14} />
                                    </div>
                                </div>
                                <input
                                    type="file"
                                    ref={fileInputRef}
                                    className="hidden-file-input"
                                    accept="image/*"
                                    onChange={handleFileChange}
                                />
                            </div>
                            <div className="profile-info">
                                <div className="profile-name-row">
                                    <Input
                                        value={displayName}
                                        onChange={(e) => setDisplayName(e.target.value)}
                                        placeholder="Your name"
                                        className="name-input"
                                    />
                                </div>
                                <span className="profile-email">{user?.email}</span>
                            </div>
                        </div>
                    </Card>

                    <Card className="settings-card">
                        <div className="settings-section">
                            <div className="section-header">
                                <DollarSign size={20} />
                                <h3>Currency</h3>
                            </div>
                            <p className="section-desc">Select your preferred currency for displaying amounts</p>
                            <div className="currency-dropdown">
                                <select
                                    value={currency}
                                    onChange={(e) => setCurrency(e.target.value as typeof currency)}
                                    className="currency-select"
                                    title="Select Currency"
                                >
                                    <option value="USD">$ USD - US Dollar</option>
                                    <option value="EUR">€ EUR - Euro</option>
                                    <option value="GBP">£ GBP - British Pound</option>
                                    <option value="INR">₹ INR - Indian Rupee</option>
                                    <option value="JPY">¥ JPY - Japanese Yen</option>
                                    <option value="AUD">$ AUD - Australian Dollar</option>
                                    <option value="CAD">$ CAD - Canadian Dollar</option>
                                    <option value="CNY">¥ CNY - Chinese Yuan</option>
                                </select>
                            </div>
                        </div>
                    </Card>

                    <Card className="settings-card">
                        <div className="settings-section">
                            <div className="section-header">
                                <Languages size={20} />
                                <h3>Language & Voice</h3>
                            </div>
                            <div className="input-group">
                                <label>Language</label>
                                <select value={language} onChange={(e) => setLanguage(e.target.value)} title="Select Language">
                                    <option value="en">English</option>
                                    <option value="hi">हिन्दी (Hindi)</option>
                                </select>
                            </div>
                            <div className="input-group">
                                <label>AI Voice</label>
                                <div className="voice-row">
                                    <select value={preferredVoiceURI} onChange={(e) => setPreferredVoiceURI(e.target.value)} title="Select AI Voice">
                                        <option value="">Default System Voice</option>
                                        {availableVoices.filter(v => v.lang.startsWith(language === 'hi' ? 'hi' : 'en')).map(voice => (
                                            <option key={voice.voiceURI} value={voice.voiceURI}>{voice.name}</option>
                                        ))}
                                    </select>
                                    <Button size="sm" variant="ghost" onClick={handlePreviewVoice}>
                                        <Play size={16} />
                                    </Button>
                                </div>
                            </div>
                        </div>
                    </Card>

                    <Card className="settings-card">
                        <div className="settings-section">
                            <div className="section-header">
                                <Bell size={20} />
                                <h3>Notifications</h3>
                            </div>
                            <label className="toggle-label">
                                <input type="checkbox" checked={budgetAlerts} onChange={(e) => setBudgetAlerts(e.target.checked)} />
                                <span className="toggle-switch"></span>
                                <span>Budget Alerts</span>
                            </label>
                        </div>
                    </Card>
                </div>

                <div className="settings-sidebar">
                    <Card className="settings-card workspace-info-card">
                        <div className="settings-section">
                            <div className="section-header">
                                <Building2 size={20} />
                                <h3>Current Workspace</h3>
                            </div>
                            <div className="workspace-info">
                                <div className="workspace-name-row">
                                    <Building2 size={16} />
                                    <span className="workspace-current-name">{activeWorkspace?.name || 'No workspace'}</span>
                                </div>
                                <div className="workspace-role">
                                    {getRoleIcon(currentUserRole || 'viewer')}
                                    <span>Your role: {getRoleLabel(currentUserRole || 'viewer')}</span>
                                </div>
                            </div>
                        </div>
                    </Card>

                    {isOwner && (
                        <Card className="settings-card invite-card">
                            <div className="settings-section">
                                <div className="section-header">
                                    <UserPlus size={20} />
                                    <h3>Invite Team Members</h3>
                                </div>
                                <p className="section-desc">Invite others to collaborate on this workspace</p>
                                <div className="mt-4">
                                    <Button variant="primary" onClick={() => setShowInviteModal(true)}>
                                        Open Invite Form
                                    </Button>
                                </div>
                            </div>
                        </Card>
                    )}

                    {invitedWorkspaces.length > 0 && (
                        <Card className="settings-card">
                            <div className="settings-section">
                                <div className="section-header">
                                    <UserPlus size={20} />
                                    <h3>Invited Workspaces</h3>
                                </div>
                                <div className="invited-list">
                                    {invitedWorkspaces.map(ws => (
                                        <div key={ws.id} className="invited-item">
                                            <Building2 size={14} />
                                            <span>{ws.name}</span>
                                            <span className="workspace-role-chip">{getRoleLabel(getWorkspaceRole(ws))}</span>
                                        </div>
                                    ))}
                                </div>
                            </div>
                        </Card>
                    )}

                    {pendingInvitedWorkspaces.length > 0 && (
                        <Card className="settings-card">
                            <div className="settings-section">
                                <div className="section-header">
                                    <UserPlus size={20} />
                                    <h3>Pending Invitations</h3>
                                </div>
                                <div className="invited-list">
                                    {pendingInvitedWorkspaces.map(ws => (
                                        <div key={ws.id} className="invited-item">
                                            <div className="invited-item-meta">
                                                <div className="invited-item-title">
                                                    <Building2 size={14} />
                                                    <span>{ws.name}</span>
                                                </div>
                                                <span className="invited-by">Invited by {getInviterName(ws)}</span>
                                            </div>
                                            <span className="workspace-role-chip">{getRoleLabel(getWorkspaceRole(ws))}</span>
                                            <Button
                                                size="sm"
                                                variant="primary"
                                                onClick={() => ws.id && handleAcceptInvitation(ws.id)}
                                                disabled={acceptingWorkspaceId === ws.id}
                                            >
                                                {acceptingWorkspaceId === ws.id ? 'Accepting...' : 'Accept'}
                                            </Button>
                                        </div>
                                    ))}
                                </div>
                            </div>
                        </Card>
                    )}
                </div>
            </div>

            {showInviteModal && (
                <InviteTeamModal onClose={() => setShowInviteModal(false)} />
            )}
        </div>
    );
}
