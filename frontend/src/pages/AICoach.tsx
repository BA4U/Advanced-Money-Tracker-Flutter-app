import { useState, useRef, useEffect, useMemo, useCallback } from 'react';
import { useTranslation } from 'react-i18next';
import { Send, Bot, User, Mic, Square, Volume2, VolumeX, Sparkles } from 'lucide-react';
import ReactMarkdown from 'react-markdown';
import './AICoach.css';
import { getFinancialAdvice } from '../services/gemini';
import { subscribeToTransactions, getUserProfile, getCurrencySymbol, saveChatMessage, getChatHistory } from '../services/firestore';
import { getGoals } from '../services/goals';
import { subscribeToRecurringTransactions } from '../services/automation';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import type { Transaction, UserProfile, Goal, RecurringTransaction } from '../types';

interface Message {
    role: 'user' | 'assistant';
    content: string;
}

export function AICoach() {
    const { t } = useTranslation();
    const { user } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const [messages, setMessages] = useState<Message[]>([]);
    const [input, setInput] = useState('');
    const [loading, setLoading] = useState(false);
    const [historyLoaded, setHistoryLoaded] = useState(false);
    const messagesEndRef = useRef<HTMLDivElement>(null);

    // Data State
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [goals, setGoals] = useState<Goal[]>([]);
    const [recurring, setRecurring] = useState<RecurringTransaction[]>([]);
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);

    // Voice State
    const [isListening, setIsListening] = useState(false);
    const [isSpeaking, setIsSpeaking] = useState(false);
    const [isVoiceEnabled, setIsVoiceEnabled] = useState(false); // Default DISABLED as requested
    const [voiceSupported, setVoiceSupported] = useState(false);

    // Scroll to bottom
    const scrollToBottom = (behavior: ScrollBehavior = "smooth") => {
        messagesEndRef.current?.scrollIntoView({ behavior });
    };

    useEffect(() => {
        if (historyLoaded) {
            scrollToBottom();
        }
    }, [messages, loading, historyLoaded]);

    // Check Voice Support
    useEffect(() => {
        if ('webkitSpeechRecognition' in window || 'SpeechRecognition' in window) {
            setVoiceSupported(true);
        }
    }, []);

    // Fetch Data & History
    useEffect(() => {
        if (!user) return;

        const workspaceId = activeWorkspace?.id || user.uid;

        // 1. Load History (30 Days)
        getChatHistory(user.uid).then(history => {
            if (history.length > 0) {
                setMessages(history.map(m => ({ role: m.role, content: m.text })));
            } else {
                setMessages([{
                    role: 'assistant',
                    content: t('aiCoach.welcome', { defaultValue: "Hello! I'm your AI financial coach. I can help analyze your spending, goals, and fixed expenses. Ask me anything!" })
                }]);
            }
            setHistoryLoaded(true);
        });

        // 2. Data Subscriptions
        const unsubTxns = subscribeToTransactions(workspaceId, setTransactions);
        const unsubRecurring = subscribeToRecurringTransactions(workspaceId, setRecurring);
        getUserProfile(user.uid).then(setUserProfile);
        getGoals(workspaceId).then(setGoals);

        return () => {
            unsubTxns();
            unsubRecurring();
            window.speechSynthesis.cancel();
        };
    }, [user, activeWorkspace?.id]);

    const currencySymbol = useMemo(() => {
        return getCurrencySymbol(userProfile?.currency || 'INR');
    }, [userProfile?.currency]);

    // Voice Input Helper
    const startListening = () => {
        if (!voiceSupported) return;
        const SpeechRecognition = (window as any).SpeechRecognition || (window as any).webkitSpeechRecognition;
        if (!SpeechRecognition) return;

        const recognition = new SpeechRecognition();
        recognition.continuous = false;
        recognition.interimResults = false;
        recognition.lang = userProfile?.language === 'hi' ? 'hi-IN' : 'en-US';

        recognition.onstart = () => setIsListening(true);
        recognition.onend = () => setIsListening(false);
        recognition.onresult = (event: any) => {
            const transcript = event.results[0][0].transcript;
            setInput(prev => prev + (prev ? ' ' : '') + transcript);
        };
        recognition.onerror = () => setIsListening(false);
        recognition.start();
    };

    // Text-to-Speech Helper
    const speakText = useCallback((text: string, force: boolean = false) => {
        if (!('speechSynthesis' in window)) return;
        if (!isVoiceEnabled && !force) return;

        window.speechSynthesis.cancel();
        if (isSpeaking && !force) {
            setIsSpeaking(false);
            return;
        }

        const cleanText = text.replace(/[*#_`]/g, '').replace(/[^\x20-\x7F\u0900-\u097F\s,.?!]/gu, '');
        const utterance = new SpeechSynthesisUtterance(cleanText);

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
        if (!input.trim() || loading || !user) return;

        const userMsg = input.trim();
        setMessages(prev => [...prev, { role: 'user', content: userMsg }]);
        setInput('');
        setLoading(true);

        window.speechSynthesis.cancel();
        setIsSpeaking(false);

        // Persist User Message
        await saveChatMessage(user.uid, 'user', userMsg);

        try {
            const balance = {
                income: transactions.filter(t => t.type === 'income').reduce((sum, t) => sum + t.amount, 0),
                expense: transactions.filter(t => t.type === 'expense').reduce((sum, t) => sum + t.amount, 0),
                total: 0
            };
            balance.total = balance.income - balance.expense;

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
            await saveChatMessage(user.uid, 'assistant', aiResponse);

        } catch (error) {
            setMessages(prev => [...prev, { role: 'assistant', content: "Sorry, I couldn't process your request right now." }]);
        } finally {
            setLoading(false);
        }
    };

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
                                            title={isSpeaking ? "Mute" : "Listen"}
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

                {messages.length <= 1 && !loading && (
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
                        {voiceSupported && (
                            <button
                                type="button"
                                className={`mic-btn ${isListening ? 'listening' : ''}`}
                                onClick={startListening}
                                title="Voice Input"
                            >
                                {isListening ? <Square size={20} fill="currentColor" /> : <Mic size={20} />}
                            </button>
                        )}

                        <textarea
                            value={input}
                            onChange={(e) => setInput(e.target.value)}
                            onKeyDown={handleKeyPress}
                            placeholder={isListening ? "Listening..." : "Ask your coach..."}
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

                <div className="voice-floating-toggle">
                    <button
                        className={`voice-toggle-btn ${isVoiceEnabled ? 'enabled' : 'disabled'}`}
                        onClick={() => {
                            setIsVoiceEnabled(!isVoiceEnabled);
                            if (isSpeaking) window.speechSynthesis.cancel();
                        }}
                        title={isVoiceEnabled ? "Mute auto-speak" : "Enable auto-speak"}
                    >
                        {isVoiceEnabled ? <Volume2 size={18} /> : <VolumeX size={18} />}
                    </button>
                </div>
            </div>
        </div>
    );
}
