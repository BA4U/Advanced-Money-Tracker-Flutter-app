import { useState, useEffect, useRef } from 'react';
import { Mic, Send, Sparkles, Loader2, Camera, CheckCircle } from 'lucide-react';
import { Card } from './Card';
import { parseTransactionNaturalLanguage, scanReceipt } from '../services/gemini';
import './SmartAiInput.css';

interface SmartAiInputProps {
    onComplete: (data: any) => void;
    currencySymbol: string;
}

const PLACEHOLDERS = [
    "Speak or type: 'Spent 200 on groceries'",
    "Try saying: 'Income salary 5000'",
    "Try: '15 for coffee'",
    "Try: 'Paid electricity bill 120'"
];

export function SmartAiInput({ onComplete, currencySymbol }: SmartAiInputProps) {
    const [inputValue, setInputValue] = useState('');
    const [isListening, setIsListening] = useState(false);
    const [isProcessing, setIsProcessing] = useState(false);
    const [isScanning, setIsScanning] = useState(false);
    const [placeholderIndex, setPlaceholderIndex] = useState(0);
    const [showConfirmation, setShowConfirmation] = useState(false);
    const [lastTransaction, setLastTransaction] = useState<any>(null);
    const recognitionRef = useRef<any>(null);
    const fileInputRef = useRef<HTMLInputElement>(null);

    // Rotate placeholders
    useEffect(() => {
        const interval = setInterval(() => {
            setPlaceholderIndex(prev => (prev + 1) % PLACEHOLDERS.length);
        }, 3000);
        return () => clearInterval(interval);
    }, []);

    // Setup Speech Recognition
    useEffect(() => {
        if ('webkitSpeechRecognition' in window) {
            // @ts-ignore
            const recognition = new window.webkitSpeechRecognition();
            recognition.continuous = false;
            recognition.interimResults = false;
            recognition.lang = 'en-US';

            recognition.onstart = () => setIsListening(true);
            recognition.onend = () => setIsListening(false);
            recognition.onerror = (e: any) => {
                console.error('Speech error:', e);
                setIsListening(false);
            };
            recognition.onresult = (e: any) => {
                const text = e.results[0][0].transcript;
                setInputValue(text);
                // Show transcribed text for 2 seconds before processing
                setTimeout(() => {
                    handleProcess(text);
                }, 2000);
            };

            recognitionRef.current = recognition;
        }
    }, []);

    const toggleListening = () => {
        if (!recognitionRef.current) {
            alert('Voice input not supported in this browser.');
            return;
        }
        if (isListening) {
            recognitionRef.current.stop();
        } else {
            recognitionRef.current.start();
        }
    };

    const handleProcess = async (text: string) => {
        if (!text.trim()) return;
        setIsProcessing(true);
        try {
            const data = await parseTransactionNaturalLanguage(text, currencySymbol);
            if (Object.keys(data).length > 0) {
                setLastTransaction(data);
                setShowConfirmation(true);
                onComplete(data);

                // Auto-hide confirmation after 4 seconds
                setTimeout(() => {
                    setShowConfirmation(false);
                    setInputValue('');
                }, 4000);
            } else {
                alert('Could not understand transaction. Please try editing the text.');
                setInputValue(text); // Keep text for editing
            }
        } catch (err) {
            console.error(err);
        } finally {
            setIsProcessing(false);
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
                onComplete(result);
                setInputValue(''); // Clear on success
            } else {
                alert('Could not scan receipt. Please try again or enter manually.');
            }
        } catch (err) {
            console.error('Scanner error:', err);
            alert('Failed to scan receipt. Please try manual entry.');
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
                <input
                    type="text"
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
                    style={{ display: 'none' }}
                />
                <div className="action-buttons">
                    <button
                        className="icon-btn camera-btn"
                        onClick={() => fileInputRef.current?.click()}
                        disabled={isProcessing}
                        title="Scan Receipt"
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
                        title="Use Voice"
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
                            {lastTransaction.type === 'income' ? '+' : '-'}{formatAmount(lastTransaction.amount)}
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
