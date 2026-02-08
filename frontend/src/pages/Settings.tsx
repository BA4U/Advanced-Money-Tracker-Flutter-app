import { useState, useEffect, useRef } from 'react';
import { useTranslation } from 'react-i18next';
import { Card } from '../components/Card';
import { Input } from '../components/Input';
import { Button } from '../components/Button';
import { useAuth } from '../contexts/AuthContext';
import { getUserProfile, updateUserProfile, getTransactions, createUserProfile, getCurrencySymbol } from '../services/firestore';
import { updateProfile } from 'firebase/auth';
import { Bell, Download, Check, Languages, Play } from 'lucide-react';
import './Settings.css';
import type { UserProfile } from '../types';

export function Settings() {
    const { t, i18n } = useTranslation();
    const { user } = useAuth();
    // eslint-disable-next-line @typescript-eslint/no-unused-vars
    const [, setProfile] = useState<UserProfile | null>(null);
    const [displayName, setDisplayName] = useState('');
    const [photoURL, setPhotoURL] = useState('');
    const [currency, setCurrency] = useState<'USD' | 'EUR' | 'GBP' | 'INR'>('INR');
    const [budgetAlerts, setBudgetAlerts] = useState(true);
    const [language, setLanguage] = useState('en');
    const [preferredVoiceURI, setPreferredVoiceURI] = useState('');
    const [availableVoices, setAvailableVoices] = useState<SpeechSynthesisVoice[]>([]);
    const [loading, setLoading] = useState(false);
    const [saved, setSaved] = useState(false);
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
                // Sync i18n language
                if (p.language) i18n.changeLanguage(p.language);
            } else {
                // Create profile if it doesn't exist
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
            // Ensure profile exists first
            let currentProfile = await getUserProfile(user.uid);
            if (!currentProfile) {
                currentProfile = await createUserProfile(user.uid, user.email || '', displayName);
            }

            // Update Firestore profile
            await updateUserProfile(user.uid, {
                displayName,
                photoURL,
                currency,
                budgetAlerts,
                language,
                preferredVoiceURI,
            });

            // Update local i18n language
            await i18n.changeLanguage(language);

            // Re-fetch profile to ensure local state is synced
            const updatedProfile = await getUserProfile(user.uid);
            if (updatedProfile) {
                setProfile(updatedProfile);
            }

            // Update Firebase Auth display name
            if (displayName && displayName !== user.displayName) {
                await updateProfile(user, { displayName });
            }

            setSaved(true);
            setTimeout(() => setSaved(false), 3000);
        } catch (error) {
            console.error('Error saving settings:', error);
            alert('Failed to save settings. Please try again.');
        } finally {
            setLoading(false);
        }
    };

    const handleExport = async () => {
        if (!user) return;

        try {
            const transactions = await getTransactions(user.uid);
            const userProfile = await getUserProfile(user.uid);
            const currencySymbol = getCurrencySymbol(userProfile?.currency || 'INR');

            // Dynamic import to avoid bundling issues
            const { generatePDF } = await import('../utils/pdfExport');
            generatePDF(transactions, userProfile, currencySymbol);
        } catch (error) {
            console.error('Error exporting data:', error);
            alert('Failed to export PDF. Please try again.');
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

    return (
        <div className="settings-page">
            <div className="page-header">
                <div>
                    <h1>{t('settings.title')}</h1>
                    <p className="page-subtitle">{t('settings.subtitle')}</p>
                </div>
            </div>

            <div className="settings-grid">
                <Card className="settings-card">
                    <div className="settings-section">
                        <div className="section-header">
                            <div
                                className="member-avatar profile-avatar-clickable"
                                style={{ width: '64px', height: '64px' }}
                                onClick={() => fileInputRef.current?.click()}
                            >
                                {photoURL ? (
                                    <img src={photoURL} alt="Profile" />
                                ) : (
                                    displayName ? displayName.charAt(0).toUpperCase() : 'U'
                                )}
                            </div>
                            <input
                                type="file"
                                ref={fileInputRef}
                                style={{ display: 'none' }}
                                accept="image/*"
                                onChange={handleFileChange}
                            />
                            <div className="member-info">
                                <h3>{t('settings.profile')}</h3>
                                <p className="section-description">{t('settings.profileDescription', { defaultValue: 'Update your personal details and profile picture' })}</p>
                            </div>
                        </div>

                        <Input
                            label={t('settings.displayName')}
                            value={displayName}
                            onChange={(e) => setDisplayName(e.target.value)}
                            placeholder="Enter your name"
                        />

                        <Input
                            label={t('settings.email')}
                            value={user?.email || ''}
                            disabled
                        />

                        <Button
                            variant="primary"
                            onClick={handleSave}
                            disabled={loading}
                        >
                            {saved ? (
                                <>
                                    <Check size={18} /> {t('settings.saved')}
                                </>
                            ) : loading ? 'Saving...' : t('settings.saveChanges')}
                        </Button>
                    </div>
                </Card>

                <Card className="settings-card">
                    <div className="settings-section">
                        <div className="section-header">
                            <Bell size={20} />
                            <h3>{t('settings.preferences')}</h3>
                        </div>

                        <div className="input-row">
                            <div className="input-wrapper">
                                <label className="input-label">{t('settings.currency')}</label>
                                <select
                                    className="input"
                                    value={currency}
                                    onChange={(e) => setCurrency(e.target.value as any)}
                                >
                                    <option value="USD">USD ($)</option>
                                    <option value="EUR">EUR (€)</option>
                                    <option value="GBP">GBP (£)</option>
                                    <option value="INR">INR (₹)</option>
                                </select>
                            </div>
                        </div>

                        <div className="checkbox-wrapper">
                            <label className="checkbox-label">
                                <input
                                    type="checkbox"
                                    checked={budgetAlerts}
                                    onChange={(e) => setBudgetAlerts(e.target.checked)}
                                />
                                {t('settings.budgetAlerts')}
                            </label>
                        </div>
                    </div>
                </Card>

                <Card className="settings-card">
                    <div className="settings-section">
                        <div className="section-header">
                            <Languages size={20} />
                            <h3>{t('settings.voiceLanguage')}</h3>
                        </div>

                        <div className="input-wrapper">
                            <label className="input-label">{t('settings.language')}</label>
                            <select
                                className="input"
                                value={language}
                                onChange={(e) => setLanguage(e.target.value)}
                            >
                                <option value="en">English</option>
                                <option value="hi">हिन्दी (Hindi)</option>
                            </select>
                        </div>

                        <div className="input-wrapper">
                            <label className="input-label">{t('settings.preferredVoice')}</label>
                            <div className="voice-selection-row">
                                <select
                                    className="input"
                                    value={preferredVoiceURI}
                                    onChange={(e) => setPreferredVoiceURI(e.target.value)}
                                >
                                    <option value="">Default System Voice</option>
                                    {availableVoices
                                        .filter(v => v.lang.startsWith(language === 'hi' ? 'hi' : 'en'))
                                        .map(voice => (
                                            <option key={voice.voiceURI} value={voice.voiceURI}>
                                                {voice.name}
                                            </option>
                                        ))
                                    }
                                </select>
                                <Button
                                    size="sm"
                                    variant="ghost"
                                    onClick={handlePreviewVoice}
                                    title={t('settings.previewVoice')}
                                >
                                    <Play size={16} />
                                </Button>
                            </div>
                        </div>
                    </div>
                </Card>

                <Card className="settings-card">
                    <div className="settings-section">
                        <div className="section-header">
                            <Download size={20} />
                            <h3>{t('settings.dataPrivacy')}</h3>
                        </div>

                        <p className="section-description">
                            Export all your financial data in PDF format
                        </p>

                        <Button variant="secondary" onClick={handleExport}>
                            <Download size={18} /> {t('settings.exportData')}
                        </Button>
                    </div>
                </Card>
            </div>
        </div>
    );
}
