import { useState, useEffect, useRef, useCallback } from 'react';
import { Mic, Send, Sparkles, Loader2, Camera, CheckCircle } from 'lucide-react';
import { Card } from './Card';
import { parseTransactionNaturalLanguage, scanReceipt } from '../services/gemini';
import type { Transaction } from '../types';
import { useToast } from '../contexts/ToastContext';
import './SmartAiInput.css';

interface SmartAiInputProps {
    onComplete: (data: Partial<Transaction>) => void;
    currencySymbol: string;
}

// Basic types for Web Speech API
interface SpeechRecognitionEvent {
    results: {
        [index: number]: {
            [index: number]: {
                transcript: string;
            };
        };
    };
}

interface SpeechRecognitionErrorEvent {
    error: string;
    message?: string;
}

interface SpeechRecognition extends EventTarget {
    continuous: boolean;
    interimResults: boolean;
    lang: string;
    start: () => void;
    stop: () => void;
    abort: () => void;
    onstart: ((this: SpeechRecognition, ev: Event) => void) | null;
    onend: ((this: SpeechRecognition, ev: Event) => void) | null;
    onerror: ((this: SpeechRecognition, ev: SpeechRecognitionErrorEvent) => void) | null;
    onresult: ((this: SpeechRecognition, ev: SpeechRecognitionEvent) => void) | null;
}

declare global {
    interface Window {
        webkitSpeechRecognition: {
            new(): SpeechRecognition;
        };
    }
}

const PLACEHOLDERS = [
    "Speak or type: 'Spent 200 on groceries'",
    "Try saying: 'Income salary 5000'",
    "Try: '15 for coffee'",
    "Try: 'Paid electricity bill 120'"
];

export function SmartAiInput({ onComplete, currencySymbol }: SmartAiInputProps) {
    const { showToast } = useToast();
    const [inputValue, setInputValue] = useState('');
    const [isListening, setIsListening] = useState(false);
    const [isProcessing, setIsProcessing] = useState(false);
    const [isScanning, setIsScanning] = useState(false);
    const [placeholderIndex, setPlaceholderIndex] = useState(0);
    const [showConfirmation, setShowConfirmation] = useState(false);
    const [lastTransaction, setLastTransaction] = useState<Partial<Transaction> | null>(null);
    const recognitionRef = useRef<SpeechRecognition | null>(null);
    const fileInputRef = useRef<HTMLInputElement>(null);

    // Move handleProcess up
    const handleProcess = useCallback(async (text: string) => {
        if (!text.trim()) return;
        setIsProcessing(true);
        try {
            const data = await parseTransactionNaturalLanguage(text, currencySymbol);
            if (Object.keys(data).length > 0) {
                const transactionData = {
                    ...data,
                    date: data.date ? new Date(data.date).getTime() : Date.now()
                } as Partial<Transaction>;

                setLastTransaction(transactionData);
                setShowConfirmation(true);
                onComplete(transactionData);

                // Auto-hide confirmation after 4 seconds
                setTimeout(() => {
                    setShowConfirmation(false);
                    setInputValue('');
                }, 4000);
            } else {
                showToast('Could not understand transaction. Please try editing the text.', 'warning');
                setInputValue(text); // Keep text for editing
            }
        } catch (err) {
            console.error(err);
        } finally {
            setIsProcessing(false);
        }
    }, [currencySymbol, onComplete]);

    // Rotate placeholders
    useEffect(() => {
        const interval = setInterval(() => {
            setPlaceholderIndex(prev => (prev + 1) % PLACEHOLDERS.length);
        }, 3000);
        return () => clearInterval(interval);
    }, []);

    // Keep a stable ref to the latest handleProcess so speech recognition
    // callbacks never use stale closures.
    const handleProcessRef = useRef(handleProcess);
    handleProcessRef.current = handleProcess;

    // Setup Speech Recognition — runs once.
    useEffect(() => {
        if (!('webkitSpeechRecognition' in window)) return;

        const recognition = new window.webkitSpeechRecognition();
        recognition.continuous = false;
        recognition.interimResults = false;
        recognition.lang = 'en-US';

        recognition.onstart = () => setIsListening(true);
        recognition.onend = () => {
            setIsListening(false);
        };
        recognition.onerror = (e: SpeechRecognitionErrorEvent) => {
            console.error('Speech error:', e);
            setIsListening(false);
        };
        recognition.onresult = (e: SpeechRecognitionEvent) => {
            const text = e.results[0][0].transcript;
            setInputValue(text);
            setTimeout(() => {
                handleProcessRef.current(text);
            }, 2000);
        };

        recognitionRef.current = recognition;

        return () => {
            try { recognition.abort(); } catch (_) {}
            if (recognitionRef.current === recognition) {
                recognitionRef.current = null;
            }
        };
    }, []); // empty deps — stable, runs once

    const toggleListening = () => {
        if (!recognitionRef.current) {
            showToast('Voice input not supported in this browser.', 'error');
            return;
        }
        if (isListening) {
            recognitionRef.current.stop();
        } else {
            recognitionRef.current.start();
        }
    };



    const handleKeyDown = (e: React.KeyboardEvent) => {
        if (e.key === 'Enter') handleProcess(inputValue);
    };

    const handleScanReceipt = async (e: React.ChangeEvent<HTMLInputElement>) => {
        const file = e.target.files?.[0];
        if (!file) return;

        setIsScanning(true);
        setIsProcessing(true);
        try {
            const result = await scanReceipt(file);
            if (result) {
                const formattedResult = {
                    ...result,
                    date: result.date ? new Date(result.date).getTime() : undefined
                };
                onComplete(formattedResult);
                setInputValue(''); // Clear on success
            } else {
                showToast('Could not scan receipt. Please try again or enter manually.', 'warning');
            }
        } catch (err) {
            console.error('Scanner error:', err);
            showToast('Failed to scan receipt. Please try manual entry.', 'error');
        } finally {
            setIsScanning(false);
            setIsProcessing(false);
            if (fileInputRef.current) {
                fileInputRef.current.value = '';
            }
        }
    };

    // Format currency for display
    const formatAmount = (amount: number) => {
        return `${currencySymbol}${amount.toLocaleString('en-IN', { maximumFractionDigits: 2 })}`;
    };

    return (
        <Card className={`smart-ai-input-card ${isListening ? 'listening-active' : ''}`}>
            <div className="smart-input-container">
                <div className="ai-icon-wrapper">
                    {isProcessing ? (
                        <Loader2 size={20} className="text-secondary spin" />
                    ) : (
                        <Sparkles size={20} className="text-secondary" />
                    )}
                </div>
                <label htmlFor="smart-input" className="smart-ai-sr-only">Transaction description</label>
                <input
                    id="smart-input"
                    type="text"
                    autoComplete="off"
                    aria-label="Transaction description"
                    title="Transaction description"
                    className="smart-text-input"
                    placeholder={isListening ? "Listening..." : isScanning ? "Scanning receipt..." : isProcessing ? "Analyzing..." : PLACEHOLDERS[placeholderIndex]}
                    value={inputValue}
                    onChange={(e) => setInputValue(e.target.value)}
                    onKeyDown={handleKeyDown}
                    disabled={isProcessing}
                />
                <input
                    ref={fileInputRef}
                    type="file"
                    accept="image/*"
                    onChange={handleScanReceipt}
                    className="smart-ai-hide"
                    title="Upload receipt"
                    aria-label="Upload receipt image"
                />
                <div className="action-buttons">
                    <button
                        className="icon-btn camera-btn"
                        onClick={() => fileInputRef.current?.click()}
                        disabled={isProcessing}
                        aria-label="Scan Receipt"
                    >
                        {isScanning ? (
                            <Loader2 size={20} className="spin" />
                        ) : (
                            <Camera size={20} />
                        )}
                    </button>
                    <button
                        className={`icon-btn mic-btn ${isListening ? 'listening' : ''}`}
                        onClick={toggleListening}
                        disabled={isProcessing}
                        aria-label="Use Voice Input"
                    >
                        {isListening ? (
                            <div className="pulse-dot"></div>
                        ) : (
                            <Mic size={20} />
                        )}
                    </button>
                    {inputValue && (
                        <button
                            className="icon-btn send-btn"
                            onClick={() => handleProcess(inputValue)}
                            disabled={isProcessing}
                            aria-label="Process Transaction"
                        >
                            <Send size={18} />
                        </button>
                    )}
                </div>
            </div>
            {isListening && <div className="listening-indicator-text">Listening...</div>}

            {/* Confirmation Message */}
            {showConfirmation && lastTransaction && (
                <div className="confirmation-message">
                    <div className="confirmation-header">
                        <CheckCircle size={16} className="confirmation-icon" />
                        <span>Transaction Saved!</span>
                    </div>
                    <div className="confirmation-details">
                        <span className={`amount ${lastTransaction.type}`}>
                            {lastTransaction.type === 'income' ? '+' : '-'}{formatAmount(lastTransaction.amount || 0)}
                        </span>
                        <span className="category-badge">{lastTransaction.category}</span>
                    </div>
                    {lastTransaction.note && (
                        <div className="confirmation-note">{lastTransaction.note}</div>
                    )}
                </div>
            )}
        </Card>
    );
}
