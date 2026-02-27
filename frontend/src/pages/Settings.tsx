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
import { Bell, Check, Languages, Play, UserPlus, DollarSign, Building2, Crown, Eye, Edit3, Shield, Volume2 } from 'lucide-react';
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
    const [isPlaying, setIsPlaying] = useState(false);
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

            <div className="settings-grid">
                {/* Profile Section */}
                <Card className="settings-card profile-section">
                    <div className="card-icon-header">
                        <div className="icon-circle">
                            <UserPlus size={20} />
                        </div>
                        <h2>Profile</h2>
                    </div>
                    
                    <div className="profile-content">
                        <div className="avatar-upload" onClick={() => fileInputRef.current?.click()}>
                            {photoURL ? (
                                <img src={photoURL} alt="Profile" className="avatar-image" />
                            ) : (
                                <div className="avatar-placeholder">
                                    {displayName ? displayName.charAt(0).toUpperCase() : 'U'}
                                </div>
                            )}
                            <div className="avatar-overlay">
                                <Edit3 size={16} />
                            </div>
                            <input
                                type="file"
                                ref={fileInputRef}
                                className="hidden-file-input"
                                accept="image/*"
                                onChange={handleFileChange}
                            />
                        </div>
                        
                        <div className="profile-fields">
                            <div className="field-group">
                                <label>Display Name</label>
                                <Input
                                    value={displayName}
                                    onChange={(e) => setDisplayName(e.target.value)}
                                    placeholder="Enter your name"
                                    className="field-input"
                                />
                            </div>
                            <div className="field-group">
                                <label>Email</label>
                                <div className="field-value">{user?.email}</div>
                            </div>
                        </div>
                    </div>
                </Card>

                {/* Preferences Section */}
                <Card className="settings-card preferences-section">
                    <div className="card-icon-header">
                        <div className="icon-circle">
                            <DollarSign size={20} />
                        </div>
                        <h2>Preferences</h2>
                    </div>
                    
                    <div className="preferences-grid">
                        <div className="preference-item">
                            <div className="preference-label">
                                <DollarSign size={16} />
                                <span>Currency</span>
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
                                <Languages size={16} />
                                <span>Language</span>
                            </div>
                            <div className="preference-control">
                                <select 
                                    value={language} 
                                    onChange={(e) => setLanguage(e.target.value)}
                                    className="settings-select"
                                >
                                    <option value="en">English</option>
                                    <option value="hi">हिन्दी (Hindi)</option>
                                </select>
                            </div>
                        </div>

                        <div className="preference-item">
                            <div className="preference-label">
                                <Volume2 size={16} />
                                <span>AI Voice</span>
                            </div>
                            <div className="preference-control voice-control">
                                <select 
                                    value={preferredVoiceURI} 
                                    onChange={(e) => setPreferredVoiceURI(e.target.value)}
                                    className="settings-select"
                                >
                                    <option value="">System Default</option>
                                    {availableVoices
                                        .filter(v => v.lang.startsWith(language === 'hi' ? 'hi' : 'en'))
                                        .map(voice => (
                                            <option key={voice.voiceURI} value={voice.voiceURI}>
                                                {voice.name.length > 30 ? voice.name.substring(0, 30) + '...' : voice.name}
                                            </option>
                                        ))}
                                </select>
                                <button 
                                    className={`play-button ${isPlaying ? 'playing' : ''}`}
                                    onClick={handlePreviewVoice}
                                    title={isPlaying ? 'Stop' : 'Preview Voice'}
                                >
                                    <Play size={16} />
                                </button>
                            </div>
                        </div>

                        <div className="preference-item">
                            <div className="preference-label">
                                <Bell size={16} />
                                <span>Budget Alerts</span>
                            </div>
                            <div className="preference-control">
                                <button 
                                    className={`toggle-button ${budgetAlerts ? 'on' : 'off'}`}
                                    onClick={() => setBudgetAlerts(!budgetAlerts)}
                                >
                                    <span className="toggle-knob" />
                                </button>
                            </div>
                        </div>
                    </div>
                </Card>

                {/* Workspace Section */}
                <Card className="settings-card workspace-section">
                    <div className="card-icon-header">
                        <div className="icon-circle">
                            <Building2 size={20} />
                        </div>
                        <h2>Workspace</h2>
                    </div>
                    
                    <div className="workspace-content">
                        <div className="workspace-current">
                            <div className="workspace-badge">
                                <Building2 size={16} />
                                <span>{activeWorkspace?.name || 'No workspace'}</span>
                            </div>
                            <div className="role-badge">
                                {getRoleIcon(currentUserRole || 'viewer')}
                                <span>{getRoleLabel(currentUserRole || 'viewer')}</span>
                            </div>
                        </div>

                        {isOwner && (
                            <Button variant="secondary" onClick={() => setShowInviteModal(true)} className="invite-button">
                                <UserPlus size={16} />
                                Invite Members
                            </Button>
                        )}
                    </div>
                </Card>

                {/* Invitations Section */}
                {(invitedWorkspaces.length > 0 || pendingInvitedWorkspaces.length > 0) && (
                    <Card className="settings-card invitations-section">
                        <div className="card-icon-header">
                            <div className="icon-circle">
                                <UserPlus size={20} />
                            </div>
                            <h2>Invitations</h2>
                        </div>
                        
                        <div className="invitations-list">
                            {pendingInvitedWorkspaces.map(ws => (
                                <div key={ws.id} className="invitation-card">
                                    <div className="invitation-info">
                                        <Building2 size={14} />
                                        <div className="invitation-details">
                                            <span className="invitation-name">{ws.name}</span>
                                            <span className="invitation-meta">Invited by {getInviterName(ws)}</span>
                                        </div>
                                    </div>
                                    <div className="invitation-actions">
                                        <span className="role-tag">{getRoleLabel(getWorkspaceRole(ws))}</span>
                                        <Button 
                                            size="sm" 
                                            variant="primary"
                                            onClick={() => ws.id && handleAcceptInvitation(ws.id)}
                                            disabled={acceptingWorkspaceId === ws.id}
                                        >
                                            {acceptingWorkspaceId === ws.id ? 'Accepting...' : 'Accept'}
                                        </Button>
                                    </div>
                                </div>
                            ))}
                            
                            {invitedWorkspaces.map(ws => (
                                <div key={ws.id} className="invitation-card readonly">
                                    <div className="invitation-info">
                                        <Building2 size={14} />
                                        <span className="invitation-name">{ws.name}</span>
                                    </div>
                                    <span className="role-tag">{getRoleLabel(getWorkspaceRole(ws))}</span>
                                </div>
                            ))}
                        </div>
                    </Card>
                )}
            </div>

            {showInviteModal && (
                <InviteTeamModal onClose={() => setShowInviteModal(false)} />
            )}
        </div>
    );
}
