import { useState, useRef, useEffect, useMemo, useCallback } from 'react';
import { useTranslation } from 'react-i18next';
import { Send, Bot, User, Mic, Square, Volume2, VolumeX, Sparkles } from 'lucide-react';
import ReactMarkdown from 'react-markdown';
import { useNavigate } from 'react-router-dom';
import './AICoach.css';
import { getFinancialAdvice } from '../services/gemini';
import { subscribeToTransactions, getUserProfile, getCurrencySymbol } from '../services/firestore';
import { getGoals } from '../services/goals';
import { subscribeToRecurringTransactions } from '../services/automation';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import type { Transaction, UserProfile, Goal, RecurringTransaction } from '../types';
import { getPlanEntitlements } from '../utils/subscription';

interface Message {
    role: 'user' | 'assistant';
    content: string;
}

export function AICoach() {
    const { t } = useTranslation();
    const navigate = useNavigate();
    const { user } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const [messages, setMessages] = useState<Message[]>([
        { role: 'assistant', content: t('aiCoach.welcome', { defaultValue: "Hello! I'm your AI financial coach. I can help analyze your spending, goals, and fixed expenses. Ask me anything!" }) }
    ]);
    const [input, setInput] = useState('');
    const [loading, setLoading] = useState(false);
    const messagesEndRef = useRef<HTMLDivElement>(null);

    // Data State
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [goals, setGoals] = useState<Goal[]>([]);
    const [recurring, setRecurring] = useState<RecurringTransaction[]>([]);
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
    const [billingProfile, setBillingProfile] = useState<UserProfile | null>(null);
    const [billingLoading, setBillingLoading] = useState(true);

    // Voice State
    const [isListening, setIsListening] = useState(false);
    const [isSpeaking, setIsSpeaking] = useState(false);
    const [isVoiceEnabled, setIsVoiceEnabled] = useState(true);
    const [voiceSupported, setVoiceSupported] = useState(false);

    // Scroll to bottom
    const scrollToBottom = () => {
        messagesEndRef.current?.scrollIntoView({ behavior: "smooth" });
    };

    useEffect(() => {
        scrollToBottom();
    }, [messages, loading]);

    // Check Voice Support
    useEffect(() => {
        if ('webkitSpeechRecognition' in window || 'SpeechRecognition' in window) {
            setVoiceSupported(true);
        }
    }, []);

    // Fetch Data
    useEffect(() => {
        if (!user) return;

        const workspaceId = activeWorkspace?.id || user.uid;
        const billingOwnerId = activeWorkspace?.ownerId || activeWorkspace?.id || user.uid;

        // 1. Transactions Subscription
        const unsubTxns = subscribeToTransactions(workspaceId, (data) => {
            setTransactions(data);
        });

        // 2. Fixed Expenses Subscription
        const unsubRecurring = subscribeToRecurringTransactions(workspaceId, (data) => {
            setRecurring(data);
        });

        // 3. One-time fetches
        getUserProfile(user.uid).then(setUserProfile);
        setBillingLoading(true);
        getUserProfile(billingOwnerId)
            .then(setBillingProfile)
            .finally(() => setBillingLoading(false));
        getGoals(workspaceId).then(setGoals);

        return () => {
            unsubTxns();
            unsubRecurring();
            window.speechSynthesis.cancel(); // Stop speaking on unmount
        };
    }, [user, activeWorkspace?.id, activeWorkspace?.ownerId]);

    const currencySymbol = useMemo(() => {
        return getCurrencySymbol(userProfile?.currency || 'INR');
    }, [userProfile?.currency]);

    const entitlements = useMemo(() => getPlanEntitlements(billingProfile), [billingProfile]);
    const aiCoachEnabled = entitlements.canUseAiCoach;

    // Voice Input Helper
    const startListening = () => {
        if (!voiceSupported) return;

        interface CustomSpeechRecognition extends EventTarget {
            continuous: boolean;
            interimResults: boolean;
            lang: string;
            start: () => void;
            onstart: () => void;
            onend: () => void;
            onresult: (event: {
                results: {
                    [key: number]: {
                        [key: number]: { transcript: string }
                    }
                }
            }) => void;
            onerror: (event: { error: string }) => void;
        }

        const SpeechRecognition = ((window as unknown) as {
            SpeechRecognition?: new () => CustomSpeechRecognition;
            webkitSpeechRecognition?: new () => CustomSpeechRecognition;
        }).SpeechRecognition ||
            ((window as unknown) as {
                SpeechRecognition?: new () => CustomSpeechRecognition;
                webkitSpeechRecognition?: new () => CustomSpeechRecognition;
            }).webkitSpeechRecognition;

        if (!SpeechRecognition) return;
        const recognition = new SpeechRecognition();

        recognition.continuous = false;
        recognition.interimResults = false;
        recognition.lang = userProfile?.language === 'hi' ? 'hi-IN' : 'en-US';

        recognition.onstart = () => setIsListening(true);
        recognition.onend = () => setIsListening(false);

        recognition.onresult = (event: {
            results: {
                [key: number]: {
                    [key: number]: { transcript: string }
                }
            }
        }) => {
            const transcript = event.results[0][0].transcript;
            setInput(prev => prev + (prev ? ' ' : '') + transcript);
        };

        recognition.onerror = (event: { error: string }) => {
            console.error('Speech recognition error', event.error);
            setIsListening(false);
        };

        recognition.start();
    };

    // Text-to-Speech Helper
    const speakText = useCallback((text: string, force: boolean = false) => {
        if (!('speechSynthesis' in window)) return;
        if (!isVoiceEnabled && !force) return;

        window.speechSynthesis.cancel(); // Stop any current speech

        if (isSpeaking) {
            setIsSpeaking(false);
            return;
        }

        const cleanText = text
            .replace(/[*#_`]/g, '')
            .replace(/[\u{1F600}-\u{1F64F}\u{1F300}-\u{1F5FF}\u{1F680}-\u{1F6FF}\u{2600}-\u{26FF}\u{2700}-\u{27BF}]/gu, '') // Basic emoji range
            // eslint-disable-next-line no-misleading-character-class
            .replace(/[^\x20-\x7F\u0900-\u097F\s,.?!]/gu, ''); // Keep English, Devanagari (Hindi), punctuation, and whitespace

        const utterance = new SpeechSynthesisUtterance(cleanText);

        // Use preferred voice if available
        if (userProfile?.preferredVoiceURI) {
            const voices = window.speechSynthesis.getVoices();
            const preferredVoice = voices.find(v => v.voiceURI === userProfile.preferredVoiceURI);
            if (preferredVoice) utterance.voice = preferredVoice;
        }

        utterance.lang = userProfile?.language === 'hi' ? 'hi-IN' : 'en-US';
        utterance.onend = () => setIsSpeaking(false);
        utterance.onerror = () => setIsSpeaking(false);

        setIsSpeaking(true);
        window.speechSynthesis.speak(utterance);
    }, [isVoiceEnabled, isSpeaking, userProfile]);

    const handleSend = async () => {
        if (!input.trim() || loading) return;

        const userMsg = input.trim();
        setMessages(prev => [...prev, { role: 'user', content: userMsg }]);
        setInput('');
        setLoading(true);

        // Stop speaking if user interrupts
        window.speechSynthesis.cancel();
        setIsSpeaking(false);

        try {
            const balance = {
                income: transactions.filter(t => t.type === 'income').reduce((sum, t) => sum + t.amount, 0),
                expense: transactions.filter(t => t.type === 'expense').reduce((sum, t) => sum + t.amount, 0),
                total: 0
            };
            balance.total = balance.income - balance.expense;

            // Pass FULL context: Transactions, Goals, Fixed Expenses
            const aiResponse = await getFinancialAdvice(
                userMsg,
                transactions,
                balance,
                goals,
                recurring,
                currencySymbol,
                userProfile?.language || 'en'
            );

            setMessages(prev => [...prev, { role: 'assistant', content: aiResponse }]);

            // Auto-speak short responses if desired (optional, maybe just button for now)
        } catch (error) {
            console.error("AI Error:", error);
            setMessages(prev => [...prev, { role: 'assistant', content: "Sorry, I couldn't process your request right now." }]);
        } finally {
            setLoading(false);
        }
    };

    // Auto-speak new assistant messages
    useEffect(() => {
        if (messages.length > 1) {
            const lastMessage = messages[messages.length - 1];
            if (lastMessage.role === 'assistant' && !loading) {
                speakText(lastMessage.content);
            }
        }
    }, [messages, loading, speakText]);

    const handleKeyPress = (e: React.KeyboardEvent<HTMLTextAreaElement>) => {
        if (e.key === 'Enter' && !e.shiftKey) {
            e.preventDefault();
            handleSend();
        }
    };

    const suggestions = [
        "Analyze my spending this month",
        "How can I save more for my goals?",
        "Review my fixed expenses",
        "Am I overspending on Food?"
    ];

    if (billingLoading) {
        return (
            <div className="ai-coach-page animate-fade-in">
                <div className="goals-header compact-header">
                    <div className="goals-title">
                        <h1>
                            <Sparkles className="title-icon" size={24} />
                            {t('aiCoach.title')}
                        </h1>
                        <p>{t('aiCoach.subtitle', { defaultValue: "Your personal wealth advisor" })}</p>
                    </div>
                </div>
                <div className="ai-lock-card">
                    <h3>Checking subscription access...</h3>
                </div>
            </div>
        );
    }

    if (!aiCoachEnabled) {
        return (
            <div className="ai-coach-page animate-fade-in">
                <div className="goals-header compact-header">
                    <div className="goals-title">
                        <h1>
                            <Sparkles className="title-icon" size={24} />
                            {t('aiCoach.title')}
                        </h1>
                        <p>{t('aiCoach.subtitle', { defaultValue: "Your personal wealth advisor" })}</p>
                    </div>
                </div>

                <div className="ai-lock-card">
                    <h3>AI Coach is a Premium feature</h3>
                    <p>
                        Upgrade to Premium to unlock personalized action plans, deeper spend analysis,
                        and proactive money recommendations.
                    </p>
                    <button className="ai-lock-cta" onClick={() => navigate('/settings')}>
                        View Subscription Plans
                    </button>
                </div>
            </div>
        );
    }

    return (
        <div className="ai-coach-page animate-fade-in">
            <div className="goals-header compact-header">
                <div className="goals-title">
                    <h1>
                        <Sparkles className="title-icon" size={24} />
                        {t('aiCoach.title')}
                    </h1>
                    <p>{t('aiCoach.subtitle', { defaultValue: "Your personal wealth advisor" })}</p>
                </div>
            </div>

            <div className="chat-interface">
                <div className="messages-area">
                    {messages.map((msg, idx) => (
                        <div key={idx} className={`message ${msg.role}`}>
                            {msg.role === 'assistant' && (
                                <div className="message-avatar bot">
                                    <Bot size={18} />
                                </div>
                            )}
                            <div className="message-content-wrapper">
                                <div className="message-bubble">
                                    {msg.role === 'assistant' ? (
                                        <div className="markdown-content">
                                            <ReactMarkdown>{msg.content}</ReactMarkdown>
                                        </div>
                                    ) : (
                                        msg.content
                                    )}
                                </div>
                                {msg.role === 'assistant' && (
                                    <div className="message-actions">
                                        <button
                                            className={`speak-btn ${isSpeaking ? 'active' : ''}`}
                                            onClick={() => speakText(msg.content, true)}
                                            title={isSpeaking ? t('aiCoach.mute') : t('aiCoach.unmute')}
                                        >
                                            {isSpeaking ? <VolumeX size={14} /> : <Volume2 size={14} />}
                                        </button>
                                    </div>
                                )}
                            </div>
                            {msg.role === 'user' && (
                                <div className="message-avatar user">
                                    <User size={18} />
                                </div>
                            )}
                        </div>
                    ))}
                    {loading && (
                        <div className="message assistant">
                            <div className="message-avatar bot">
                                <Bot size={18} />
                            </div>
                            <div className="message-bubble typing-bubble">
                                <div className="typing">
                                    <span></span><span></span><span></span>
                                </div>
                            </div>
                        </div>
                    )}
                    <div ref={messagesEndRef} />
                </div>

                {messages.length === 1 && (
                    <div className="ai-suggestions">
                        {suggestions.map(s => (
                            <button key={s} className="chip" onClick={() => setInput(s)}>
                                {s}
                            </button>
                        ))}
                    </div>
                )}

                <div className="input-area-wrapper">
                    <div className="input-area">
                        {voiceSupported && ( /* Only show mic if supported */
                            <button
                                type="button"
                                className={`mic-btn ${isListening ? 'listening' : ''}`}
                                onClick={startListening}
                                title={voiceSupported ? "Voice Input" : "Voice not supported in this browser"}
                                disabled={!voiceSupported}
                            >
                                {isListening ? <Square size={20} fill="currentColor" /> : <Mic size={20} />}
                            </button>
                        )}

                        <textarea
                            value={input}
                            onChange={(e) => setInput(e.target.value)}
                            onKeyDown={handleKeyPress}
                            placeholder={isListening ? t('aiCoach.listening') : t('aiCoach.placeholder')}
                            className="chat-textarea"
                            disabled={loading}
                            rows={1}
                            onInput={(e) => {
                                const target = e.target as HTMLTextAreaElement;
                                target.style.height = 'auto';
                                target.style.height = `${Math.min(target.scrollHeight, 150)}px`;
                            }}
                        />

                        <button
                            onClick={handleSend}
                            disabled={!input.trim() || loading}
                            className="send-btn"
                            title="Send"
                        >
                            <Send size={20} />
                        </button>
                    </div>
                </div>

                {/* Voice Control Toggle */}
                <div className="voice-floating-toggle">
                    <button
                        className={`voice-toggle-btn ${isVoiceEnabled ? 'enabled' : 'disabled'}`}
                        onClick={() => {
                            setIsVoiceEnabled(!isVoiceEnabled);
                            if (isSpeaking) window.speechSynthesis.cancel();
                        }}
                        title={isVoiceEnabled ? t('aiCoach.mute') : t('aiCoach.unmute')}
                    >
                        {isVoiceEnabled ? <Volume2 size={18} /> : <VolumeX size={18} />}
                    </button>
                </div>
            </div>
        </div>
    );
}
