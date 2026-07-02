import { useState, useRef, useEffect, useMemo, useCallback } from 'react';
import { useTranslation } from 'react-i18next';
import { useSearchParams } from 'react-router-dom';
import { Send, Bot, User, Mic, Square, Volume2, VolumeX, ThumbsUp, ThumbsDown, Shield, Crown, Sparkles, Info } from 'lucide-react';
import ReactMarkdown from 'react-markdown';
import './AICoach.css';
import { getFinancialAdvice, getFinancialAdviceStream } from '../services/gemini';
import { subscribeToTransactions, getUserProfile, getCurrencySymbol } from '../services/firestore';
import { db } from '../lib/firebase';
import { getGoals } from '../services/goals';
import { subscribeToRecurringTransactions } from '../services/automation';
import { useAuth } from '../hooks/useAuth';
import { useWorkspace } from '../contexts/WorkspaceContext';
import type { Transaction, UserProfile, Goal, RecurringTransaction } from '../types';
import { getPlanEntitlements } from '../utils/subscription';
import { collection, addDoc, query, where, orderBy, getDocs, Timestamp, doc, updateDoc, deleteDoc } from 'firebase/firestore';

interface Message {
    role: 'user' | 'assistant';
    content: string;
    id?: string;
    feedback?: 'up' | 'down';
}

interface FeedbackState {
    messageIndex: number;
    type: 'up' | 'down';
    comment: string;
    showCommentInput: boolean;
}

const CHAT_CUTOFF_DAYS = 30;

export function AICoach() {
    const { t } = useTranslation();
    const { user } = useAuth();
    const { activeWorkspace } = useWorkspace();
    const [searchParams] = useSearchParams();
    const [messages, setMessages] = useState<Message[]>([
        { role: 'assistant', content: t('aiCoach.welcome', { defaultValue: "Hello! I'm your AI financial coach. I can help analyze your spending, goals, and fixed expenses. Ask me anything!" }) }
    ]);
    const [input, setInput] = useState('');
    const [loading, setLoading] = useState(false);
    const [streamingText, setStreamingText] = useState<string | null>(null);
    const messagesEndRef = useRef<HTMLDivElement>(null);
    const handledUrlParams = useRef(false);

    // Data State
    const [transactions, setTransactions] = useState<Transaction[]>([]);
    const [goals, setGoals] = useState<Goal[]>([]);
    const [recurring, setRecurring] = useState<RecurringTransaction[]>([]);
    const [userProfile, setUserProfile] = useState<UserProfile | null>(null);

    // Feedback State
    const [feedbackState, setFeedbackState] = useState<FeedbackState | null>(null);
    const [feedbackComment, setFeedbackComment] = useState('');

    // Voice State
    const [isListening, setIsListening] = useState(false);
    const [isSpeaking, setIsSpeaking] = useState(false);
    const [isVoiceEnabled, setIsVoiceEnabled] = useState(true);
    const [voiceSupported, setVoiceSupported] = useState(false);

    // Firestore Chat Persistence
    const getChatCollection = useCallback((userId: string) => {
        return collection(db, 'users', userId, 'ai_chats');
    }, []);

    const loadChatHistory = useCallback(async (userId: string) => {
        const cutoff = new Date();
        cutoff.setDate(cutoff.getDate() - CHAT_CUTOFF_DAYS);

        try {
            const q = query(
                getChatCollection(userId),
                where('timestamp', '>', Timestamp.fromDate(cutoff)),
                orderBy('timestamp', 'asc'),
            );
            const snapshot = await getDocs(q);

            if (snapshot.empty) return;

            const loaded: Message[] = [];
            snapshot.forEach(doc => {
                const data = doc.data();
                loaded.push({
                    role: data.role,
                    content: data.text || '',
                    id: doc.id,
                });
            });

            if (loaded.length > 0) {
                setMessages(prev => {
                    const existing = prev.filter(m => m.role === 'assistant' && !m.id);
                    return [...existing, ...loaded];
                });
            }
        } catch (e) {
            console.error('Chat history load error:', e);
        }

        // Cleanup old messages
        try {
            const oldQ = query(
                getChatCollection(userId),
                where('timestamp', '<', Timestamp.fromDate(cutoff)),
            );
            const oldSnap = await getDocs(oldQ);
            if (!oldSnap.empty) {
                const batch = oldSnap.docs.map(d => deleteDoc(d.ref));
                await Promise.all(batch);
            }
        } catch (e) {
            console.error('Chat cleanup error:', e);
        }
    }, [getChatCollection]);

    const saveMessage = useCallback(async (userId: string, role: string, text: string): Promise<string | null> => {
        try {
            const docRef = await addDoc(getChatCollection(userId), {
                role,
                text,
                timestamp: Timestamp.now(),
            });
            return docRef.id;
        } catch (e) {
            console.error('Message save error:', e);
            return null;
        }
    }, [getChatCollection]);

    // Scroll to bottom
    const scrollToBottom = () => {
        messagesEndRef.current?.scrollIntoView({ behavior: "smooth" });
    };

    useEffect(() => {
        scrollToBottom();
    }, [messages, loading, streamingText]);

    // Handle URL params (context + question from goals/loans pages)
    useEffect(() => {
        if (handledUrlParams.current) return;
        const question = searchParams.get('question');
        const context = searchParams.get('context');
        if (question) {
            handledUrlParams.current = true;
            setInput(question);
            // Auto-trigger after a short delay to let state settle
            const timer = setTimeout(() => {
                handleSend(question);
            }, 500);
            return () => clearTimeout(timer);
        }
    }, [searchParams]);

    // Load chat history on mount
    useEffect(() => {
        if (!user) return;
        loadChatHistory(user.uid);
    }, [user, loadChatHistory]);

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

    const handleSend = async (prefilledMessage?: string) => {
        const userMsg = prefilledMessage || input.trim();
        if (!userMsg || loading) return;

        setMessages(prev => [...prev, { role: 'user', content: userMsg }]);
        setInput('');
        setLoading(true);
        setStreamingText('');

        // Stop speaking if user interrupts
        window.speechSynthesis.cancel();
        setIsSpeaking(false);

        // Save user message
        if (user) {
            const msgId = await saveMessage(user.uid, 'user', userMsg);
            if (msgId) {
                setMessages(prev => prev.map((m, i) =>
                    i === prev.length - 1 && m.role === 'user' && !m.id
                        ? { ...m, id: msgId }
                        : m
                ));
            }
        }

        try {
            const balance = {
                income: transactions.filter(t => t.type === 'income').reduce((sum, t) => sum + t.amount, 0),
                expense: transactions.filter(t => t.type === 'expense').reduce((sum, t) => sum + t.amount, 0),
                total: 0
            };
            balance.total = balance.income - balance.expense;

            // Try streaming first, fall back to non-streaming
            let fullResponse = '';
            let usedStreaming = false;

            try {
                const stream = getFinancialAdviceStream(
                    userMsg,
                    transactions,
                    balance,
                    goals,
                    recurring,
                    currencySymbol,
                    userProfile?.language || 'en'
                );

                for await (const chunk of stream) {
                    fullResponse += chunk;
                    setStreamingText(fullResponse);
                    usedStreaming = true;
                }
            } catch {
                // Fallback to non-streaming
                fullResponse = await getFinancialAdvice(
                    userMsg,
                    transactions,
                    balance,
                    goals,
                    recurring,
                    currencySymbol,
                    userProfile?.language || 'en'
                );
            }

            setStreamingText(null);

            if (fullResponse) {
                setMessages(prev => [...prev, { role: 'assistant', content: fullResponse }]);
                // Save assistant message
                if (user) {
                    const assistantId = await saveMessage(user.uid, 'assistant', fullResponse);
                    if (assistantId) {
                        setMessages(prev => prev.map((m, i) =>
                            i === prev.length - 1 && m.role === 'assistant' && !m.id
                                ? { ...m, id: assistantId }
                                : m
                        ));
                    }
                }
            }
        } catch (error) {
            console.error("AI Error:", error);
            setMessages(prev => [...prev, { role: 'assistant', content: "Sorry, I couldn't process your request right now." }]);
        } finally {
            setLoading(false);
            setStreamingText(null);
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

    return (
        <div className="ai-coach-page animate-fade-in">
            <div className="goals-header compact-header">
                <div className="goals-title">
                    <p className="page-subtitle">{t('aiCoach.subtitle', { defaultValue: "Your personal wealth advisor" })}</p>
                </div>
            </div>

            {(() => {
                const entitlements = getPlanEntitlements(userProfile);
                if (!entitlements.canUseAiCoach) {
                    return (
                        <div className="chat-interface" style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', minHeight: 400 }}>
                            <div style={{ textAlign: 'center', padding: 32 }}>
                                <div style={{ fontSize: 48, marginBottom: 16, opacity: 0.3 }}>
                                    <Bot size={64} style={{ color: 'var(--text-muted, #9CA3AF)', margin: '0 auto' }} />
                                </div>
                                <h2 style={{ color: 'var(--text-main, #F9FAFB)', fontSize: 20, marginBottom: 8 }}>
                                    <Shield size={20} style={{ display: 'inline', verticalAlign: 'middle', marginRight: 8 }} />
                                    Unlock AI Coach
                                </h2>
                                <p style={{ color: 'var(--text-muted, #9CA3AF)', fontSize: 14, lineHeight: 1.6, maxWidth: 400, margin: '0 auto 24px' }}>
                                    Get personalized financial advice, spending analysis, and goal tracking with our AI Coach.
                                    Available on <strong>Savvy</strong> and <strong>Pro Max</strong> plans.
                                </p>
                                <button
                                    onClick={() => window.location.href = '/subscription'}
                                    style={{
                                        background: 'linear-gradient(135deg, #3B82F6, #2563EB)',
                                        color: '#fff', border: 'none', borderRadius: 12,
                                        padding: '12px 32px', fontSize: 15, fontWeight: 700, cursor: 'pointer',
                                        display: 'inline-flex', alignItems: 'center', gap: 8,
                                    }}
                                >
                                    <Crown size={18} />
                                    Upgrade to Savvy
                                </button>
                            </div>
                        </div>
                    );
                }

                return (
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
                                            className="feedback-btn up"
                                            onClick={() => {
                                                setMessages(prev => prev.map((m, i) => i === idx ? { ...m, feedback: m.feedback === 'up' ? undefined : 'up' } : m));
                                                if (msg.feedback !== 'up') {
                                                    setFeedbackState({ messageIndex: idx, type: 'up', comment: '', showCommentInput: false });
                                                }
                                            }}
                                            title="Helpful"
                                        >
                                            <ThumbsUp size={14} />
                                        </button>
                                        <button
                                            className="feedback-btn down"
                                            onClick={() => {
                                                setMessages(prev => prev.map((m, i) => i === idx ? { ...m, feedback: m.feedback === 'down' ? undefined : 'down' } : m));
                                                if (msg.feedback !== 'down') {
                                                    setFeedbackState({ messageIndex: idx, type: 'down', comment: '', showCommentInput: true });
                                                    setFeedbackComment('');
                                                }
                                            }}
                                            title="Not helpful"
                                        >
                                            <ThumbsDown size={14} />
                                        </button>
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
                    {loading && !streamingText && (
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
                    {streamingText && (
                        <div className="message assistant">
                            <div className="message-avatar bot">
                                <Bot size={18} />
                            </div>
                            <div className="message-content-wrapper">
                                <div className="message-bubble">
                                    <div className="markdown-content">
                                        <ReactMarkdown>{streamingText}</ReactMarkdown>
                                    </div>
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
                            onClick={() => handleSend()}
                            disabled={!input.trim() || loading}
                            className="send-btn"
                            title="Send"
                        >
                            <Send size={20} />
                        </button>
                    </div>
                    <div className="ai-disclaimer">
                        <Info size={12} />
                        <span>AI can make mistakes, so double-check it</span>
                    </div>
                    <div style={{ textAlign: 'center', padding: '0 16px 8px', color: 'var(--text-muted, #9CA3AF)', fontSize: 10, fontWeight: 300, opacity: 0.45 }}>
                        Chats older than 30 days are auto-deleted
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
            </div>); })()}

            {/* Feedback Comment Input */}
            {feedbackState?.showCommentInput && (
                <div className="feedback-comment-overlay" onClick={() => setFeedbackState(null)}>
                    <div className="feedback-comment-modal" onClick={e => e.stopPropagation()}>
                        <h3>Share additional feedback</h3>
                        <textarea
                            value={feedbackComment}
                            onChange={(e) => setFeedbackComment(e.target.value)}
                            placeholder="What could be improved?"
                            rows={3}
                        />
                        <div className="feedback-comment-actions">
                            <button className="feedback-cancel-btn" onClick={() => setFeedbackState(null)}>Cancel</button>
                            <button
                                className="feedback-submit-btn"
                                onClick={() => {
                                    console.log('Feedback submitted:', { ...feedbackState, comment: feedbackComment });
                                    setFeedbackState(null);
                                }}
                            >
                                Submit
                            </button>
                        </div>
                    </div>
                </div>
            )}
        </div>
    );
}
